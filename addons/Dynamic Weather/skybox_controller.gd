@tool
class_name WorldEnv
extends WorldEnvironment
@export var weather_manager : Node
@export var nimbostratus_system : Node 

@export_group("Volumetric Clouds")
## Raymarched 3D clouds in the sky. Turn off to go back to the old mesh clouds.
## Needs Forward+. The Mobile and Compatibility renderers always use the mesh clouds.
@export var volumetric_clouds : bool = true:
	set(value):
		volumetric_clouds = value
		if is_node_ready():
			_apply_cloud_mode()
## Medium and High draw the clouds at half the screen resolution, Low at a quarter.
## High adds small lumps, wisps and finer shadows, and shows the clouds in reflections.
## Low is blocky, but useful for integrated graphics on big screens.
@export_enum("Low", "Medium", "High") var cloud_quality : int = 1:
	set(value):
		cloud_quality = value
		if is_node_ready():
			_apply_cloud_mode()
## How fast the wind carries the volumetric clouds, in metres per second.
@export var cloud_wind_speed : float = 15.0
## Direction the wind blows towards, in degrees.
@export_range(0.0, 360.0) var cloud_wind_angle : float = 45.0

## How fast the big storm cloud boils upwards, in metres per second. 0 = frozen.
@export_range(0.0, 200.0) var storm_cloud_boil : float = 45.0

@export_group("Night")
## How much darker the sky gets at night: 0 = brightest, 1 = black.
## For moonlight on the ground, see the moon node.
@export_range(0.0, 1.0) var night_darkness : float = 0.65:
	set(value):
		night_darkness = value
		if is_node_ready():
			environment.sky.sky_material.set_shader_parameter("night_darkness", value)

# For Low, Medium and High: steps through the clouds, and steps towards the sun
const QUALITY_STEPS = [24, 32, 56]
const QUALITY_LIGHT_STEPS = [2, 3, 4]
# Godot also draws the sky into a small picture around the scene, for soft light and
# reflections. That happens all the time, so its size matters a lot for the speed.
const QUALITY_REFLECTIONS = [Sky.RADIANCE_SIZE_64, Sky.RADIANCE_SIZE_128, Sky.RADIANCE_SIZE_128]

const SKY_SHADER = preload("Shaders/sky_box.gdshader")
const SKY_SHADER_FAST = preload("Shaders/sky_box_fast.gdshader")
const CLOUD_SHAPE = preload("Noise/cloud_shape.res")
const CLOUD_DETAIL = preload("Noise/cloud_detail.res")
const CIRRUS_NOISE = preload("Noise/cirrus.res")
const CLOUD_COVERAGE = preload("Noise/cloud_coverage.res")

var _cloud_offset : Vector2 = Vector2.ZERO
var _sky_time : float = 0.0


var _storm_spot : Vector3 = Vector3.ZERO
var _last_sun_dir : Vector3 = Vector3.ZERO
var _last_moon_dir : Vector3 = Vector3.ZERO

func _ready() -> void:
	# Run after the sun and moon have moved, so the sky is never a frame behind them
	process_priority = 2
	
	# Force initial shader state
	environment.sky.sky_material.set_shader_parameter('light_multiplier', 1.0)
	environment.sky.sky_material.set_shader_parameter('cloud_coverage', 0.0)
	environment.sky.sky_material.set_shader_parameter('night_darkness', night_darkness)
	_apply_cloud_mode()
	if weather_manager and not Engine.is_editor_hint():
		call_deferred("_connect_weather")

func _uses_volumetric_clouds() -> bool:
	return volumetric_clouds and RenderingServer.get_current_rendering_method() == "forward_plus"

## False on renderers that can only show the mesh clouds, or when they are turned off.
func has_volumetric_clouds() -> bool:
	return _uses_volumetric_clouds()

func _apply_cloud_mode() -> void:
	var enabled := _uses_volumetric_clouds()
	var mat = environment.sky.sky_material
	mat.set_shader_parameter("cloud_shape_noise", CLOUD_SHAPE)
	mat.set_shader_parameter("cloud_detail_noise", CLOUD_DETAIL)
	mat.set_shader_parameter("cloud_coverage_noise", CLOUD_COVERAGE)
	mat.set_shader_parameter("cirrus_noise", CIRRUS_NOISE)
	mat.set_shader_parameter("volumetric_clouds_enabled", enabled)

	mat.set_shader_parameter("cloud_steps", QUALITY_STEPS[cloud_quality])
	mat.set_shader_parameter("cloud_light_steps", QUALITY_LIGHT_STEPS[cloud_quality])
	mat.set_shader_parameter("clouds_in_reflections", cloud_quality == 2)
	mat.set_shader_parameter("cloud_fine_detail", cloud_quality == 2)
	if Engine.is_editor_hint():
		return

	# The sky also lights the scene. Spread that work over several frames.
	environment.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky.radiance_size = QUALITY_REFLECTIONS[cloud_quality]
	mat.shader = SKY_SHADER_FAST if cloud_quality == 0 else SKY_SHADER

	# Use either the volumetric clouds or the mesh clouds, never both
	for cloud_name in ["CumulusSystem", "StratusSystem", "AltoCumulusSystem"]:
		var old_clouds = get_node_or_null("../" + cloud_name)
		if old_clouds:
			old_clouds.visible = not enabled
			old_clouds.set_process(not enabled)
	# Nimbostratus is only hidden: its script also dims the sun during storms
	var old_nimbo = get_node_or_null("../NimboStratusSystem")
	if old_nimbo:
		old_nimbo.visible = not enabled

func _connect_weather() -> void:
	if weather_manager.has_signal("WeatherUpdated"):
		weather_manager.connect("WeatherUpdated", _on_weather_updated)
		print("Sky controller connected to weather manager")
		print("Cloud quality: ", ["Low", "Medium", "High"][cloud_quality])
	else:
		print("WeatherUpdated signal not found in WeatherManager")

func _process(delta: float) -> void:

	var sun_dir = $"../Sun".get_global_transform().basis.z; # This is our forward direction pointing towards the sun
	var moon_basis = $"../moon".get_global_transform().basis;
	var moon_dir = moon_basis.z; # This is our forward direction pointing towards the moon
	# In the editor nothing moves by itself. Skipping the updates stops the editor
	# from redrawing the sky over and over behind your running game.
	if Engine.is_editor_hint() and sun_dir.is_equal_approx(_last_sun_dir) and moon_dir.is_equal_approx(_last_moon_dir):
		return
	var mat = environment.sky.sky_material
	mat.set_shader_parameter("sun_dir_previous", _last_sun_dir if _last_sun_dir != Vector3.ZERO else sun_dir)
	_last_sun_dir = sun_dir
	_last_moon_dir = moon_dir
	mat.set_shader_parameter('sun_dir', sun_dir); # Update sky material with sun direction
	mat.set_shader_parameter('moon_dir', moon_dir); # Update sky material with moon direction
	if $"../moon".has_method("get_phase_light") and not Engine.is_editor_hint():
		mat.set_shader_parameter("moon_brightness", $"../moon".get_phase_light())
	mat.set_shader_parameter('moon_world_to_object', moon_basis.inverse()); # The world to object matrix is the inverse of the basis (which is object to world)

	if not Engine.is_editor_hint():
		_sky_time += delta
		mat.set_shader_parameter("sky_time", _sky_time)

	if volumetric_clouds and not Engine.is_editor_hint():
		# Moving the sample point against the wind makes the clouds drift with it
		mat.set_shader_parameter("cloud_wind_direction", Vector2.from_angle(deg_to_rad(cloud_wind_angle)))
		_cloud_offset -= Vector2.from_angle(deg_to_rad(cloud_wind_angle)) * cloud_wind_speed * delta
		mat.set_shader_parameter("cloud_wind_offset", _cloud_offset)
		_place_storm_cloud(mat)
		# Light the clouds up from inside when lightning strikes
		var thunder = get_node_or_null("../ThunderController")
		if thunder and thunder.has_method("get_flash"):
			mat.set_shader_parameter("lightning_flash", thunder.get_flash())
			mat.set_shader_parameter("lightning_dir", thunder.get_flash_direction())
			mat.set_shader_parameter("storm_cloud_flash", thunder.get_storm_cloud_flash())

	
## Where the big storm cloud touches the ground. Vector3.INF if there is none to see.
func get_storm_position() -> Vector3:
	return _storm_spot if _uses_volumetric_clouds() else Vector3.INF

func _place_storm_cloud(mat: ShaderMaterial) -> void:
	_storm_spot = Vector3.INF
	var clouds = get_node_or_null("../CloudOchestrator")
	var camera := get_viewport().get_camera_3d()
	if clouds == null or camera == null or not "storm_cloud_strength" in clouds:
		return
	mat.set_shader_parameter("storm_cloud_strength", clouds.storm_cloud_strength)
	if clouds.storm_cloud_strength <= 0.0:
		return
	# It comes with the wind and passes a little to the side
	var wind := Vector2.from_angle(deg_to_rad(cloud_wind_angle))
	var spot : Vector2 = Vector2(camera.global_position.x, camera.global_position.z) \
			+ wind * clouds.storm_cloud_distance + wind.orthogonal() * 1500.0
	mat.set_shader_parameter("storm_cloud_position", spot)
	mat.set_shader_parameter("storm_cloud_wind", wind)
	mat.set_shader_parameter("storm_cloud_seed", clouds.storm_cloud_seed)
	mat.set_shader_parameter("storm_cloud_rise", _sky_time * storm_cloud_boil)
	if clouds.storm_cloud_strength > 0.6:
		_storm_spot = Vector3(spot.x, 0.0, spot.y)

func _on_weather_updated(state) -> void:
	
	var mat = environment.sky.sky_material
	mat.set_shader_parameter('cloud_coverage', state.CloudCoverage)
	mat.set_shader_parameter("cirrus_weight", state.CirrusWeight)
	mat.set_shader_parameter("cumulus_weight", state.CumulusWeight)
	mat.set_shader_parameter("stratus_weight", state.StratusWeight)
	mat.set_shader_parameter("stratocumulus_weight", state.StratocumulusWeight)
	mat.set_shader_parameter("nimbo_weight", state.NimboWeight)
	mat.set_shader_parameter("altocumulus_weight", state.AltocumulusWeight)
	mat.set_shader_parameter('fog_density',      state.FogDensity)
	mat.set_shader_parameter('precipitation',    state.Precipitation)
	mat.set_shader_parameter('light_multiplier', state.LightMultiplier)
	mat.set_shader_parameter("nimbo_lod", get_lod_tier())
	mat.set_shader_parameter("nimbo_turbulence", state.Precipitation)
	

	# Pull sun_direction from the actual Sun node, same as _process does
	var sun_dir = $"../Sun".get_global_transform().basis.z
	#if nimbostratus_system:
		#nimbostratus_system.set_weather(state.CloudCoverage, state.Precipitation)
		#nimbostratus_system.sun_direction = sun_dir


# LOD tier function — matches your proposal's algorithm exactly
func get_lod_tier() -> int:
	var fps = Engine.get_frames_per_second()
	if RenderingServer.get_rendering_device() == null: # Compatibility mode
		return 2
	elif fps < 40:
		return 1
	else:
		return 0
		


# Lightning: call this from your storm WeatherStatex	
##func trigger_lightning():
	#var tween = create_tween()
	## spike to 2.5, hold 2 frames, fade back to state value
	#tween.tween_method(func(v): 
		#environment.sky.sky_material.set_shader_parameter("light_multiplier", v),
		#2.5, state.LightMultiplier, 0.12)
