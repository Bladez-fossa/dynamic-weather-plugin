@tool
class_name DynamicWeatherSky
extends WorldEnvironment
@export var weather_manager : Node
@export var nimbostratus_system : Node 

## If your scene or camera has an environment of its own, put the weather sky in it while
## the game runs. Its other settings, such as glow and tonemapping, stay as they are.
@export var use_scene_environment : bool = true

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
		_lowered = false
		if is_node_ready():
			_apply_cloud_mode()
## If the graphics chip can't reach this many frames per second, the clouds are drawn at a lower
## resolution until it can again. 0 = always keep the chosen quality.
@export_range(0, 120) var keep_fps : int = 40
## How fast the wind carries the volumetric clouds, in metres per second.
@export var cloud_wind_speed : float = 15.0
## Direction the wind blows towards, in degrees.
@export_range(0.0, 360.0) var cloud_wind_angle : float = 45.0

## How fast the big storm cloud boils upwards, in metres per second. 0 = frozen.
@export_range(0.0, 200.0) var storm_cloud_boil : float = 45.0

## Cameras stretch the sun and moon into eggs near the edge of the screen. This keeps them
## round. Turn it off for split screen, where every view would need its own correction.
@export var round_sun_and_moon : bool = true

@export_group("Sunrise and sunset")
## How strong the colours are: 0 = grey, 1 = natural, 2 = like a postcard.
@export_range(0.0, 2.0, 0.05) var dusk_vividness : float = 1.15
## How much every sunrise and sunset differs from the last: golden, orange, red or pink.
@export_range(0.0, 1.0, 0.05) var dusk_variation : float = 0.7
## Extra colour in the morning. 0 = the same strength as the evening.
@export_range(0.0, 1.0, 0.05) var sunrise_boost : float = 0.5
@export_group("")

## How long clouds take to form or dissolve, in seconds. Too fast looks unnatural.
@export_range(1.0, 120.0) var cloud_change_time : float = 15.0

@export_group("Night")
## How fast the stars turn, in degrees per second. 0 = they stand still.
@export_range(0.0, 5.0, 0.01) var star_speed : float = 0.36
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
const MOON_PHOTO = preload("Sky/moon_nasa.jpg")
const STAR_PHOTO = preload("Sky/stars_nasa.png")
const CLOUD_COVERAGE = preload("Noise/cloud_coverage.res")

var _cloud_offset : Vector2 = Vector2.ZERO
var _sky_time : float = 0.0
# The stars turn around a point 40 degrees above the horizon. In the star map that point is up.
const STAR_POLE := Basis(Vector3(0.766, 0.643, 0.0), Vector3(-0.643, 0.766, 0.0), Vector3(0.0, 0.0, 1.0))
const STAR_MAP := Basis(Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0))
var _star_turn : float = 0.0
var _lowered : bool = false          # see keep_fps
var _gpu_time : float = 0.0          # milliseconds per frame, smoothed
var _slow_for : float = 0.0
var _fast_for : float = 0.0
var _patience : float = 15.0         # seconds before trying the full quality again
var _dusk_tint : Color = Color.WHITE
const LOW_CLOUDS := ["cumulus_weight", "stratus_weight", "stratocumulus_weight", "nimbo_weight"]
var _low_cloud : String = "cumulus_weight"
var _low_cloud_age : float = 100.0
var _was_morning : int = -1
var _target_clouds : Dictionary = {}     # what the weather asks for
var _shown_clouds : Dictionary = {}      # what you see, slowly following it
var _hurry : float = 0.0
var _wind : float = 1.0      # how much faster or slower the clouds drift in this weather


var _storm_spot : Vector3 = Vector3.ZERO
var _last_sun_dir : Vector3 = Vector3.ZERO
var _last_moon_dir : Vector3 = Vector3.ZERO

func _ready() -> void:
	# Run after the sun and moon have moved, so the sky is never a frame behind them
	process_priority = 2
	
	if use_scene_environment and not Engine.is_editor_hint():
		_share_sky_with_scene()

	# Force initial shader state
	environment.sky.sky_material.set_shader_parameter('light_multiplier', 1.0)
	environment.sky.sky_material.set_shader_parameter('cloud_coverage', 0.0)
	environment.sky.sky_material.set_shader_parameter('night_darkness', night_darkness)
	_apply_cloud_mode()
	if weather_manager and not Engine.is_editor_hint():
		call_deferred("_connect_weather")

# ── Environments of the game itself ────────────────────────────
# Godot shows only one environment, usually not ours if the scene has its own. So give
# that one our sky. Works on copies: the originals come back when the weather goes.
var _originals : Dictionary = {}     # node -> the environment it had

func _share_sky_with_scene() -> void:
	for type in ["WorldEnvironment", "Camera3D"]:
		for node in get_tree().root.find_children("*", type, true, false):
			_share_sky(node)
	get_tree().node_added.connect(_on_node_added)

func _exit_tree() -> void:
	for node in _originals:
		if is_instance_valid(node):
			node.environment = _originals[node]
	_originals.clear()

func _on_node_added(node: Node) -> void:
	if node is WorldEnvironment or node is Camera3D:
		_share_sky.call_deferred(node)

func _share_sky(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node is DynamicWeatherSky or _originals.has(node):
		return
	if node.environment == null or node.get_viewport().find_world_3d() != get_viewport().find_world_3d():
		return
	_originals[node] = node.environment
	var mixed : Environment = node.environment.duplicate()
	for setting in ["background_mode", "sky", "sky_custom_fov", "sky_rotation", "background_energy_multiplier",
			"ambient_light_source", "ambient_light_color", "ambient_light_energy", "ambient_light_sky_contribution",
			"reflected_light_source", "volumetric_fog_sky_affect"]:
		mixed.set(setting, environment.get(setting))
	mixed.fog_sky_affect = 0.0       # or its fog would paint over the clouds
	if mixed.tonemap_mode == Environment.TONE_MAPPER_LINEAR:
		mixed.tonemap_mode = environment.tonemap_mode
	node.environment = mixed
	print("Dynamic Weather: '%s' now shows the weather sky. Turn off Use Scene Environment on the weather's WorldEnvironment if you don't want that." % node.name)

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
	mat.set_shader_parameter("moon_photo", MOON_PHOTO)
	mat.set_shader_parameter("star_photo", STAR_PHOTO)
	mat.set_shader_parameter("volumetric_clouds_enabled", enabled)

	# When lowered to keep the speed, only the resolution drops. The light stays the same, so
	# you hardly see it happen.
	var level := mini(cloud_quality, 1) if _lowered else cloud_quality
	mat.set_shader_parameter("cloud_steps", QUALITY_STEPS[level])
	mat.set_shader_parameter("cloud_light_steps", QUALITY_LIGHT_STEPS[level])
	mat.set_shader_parameter("clouds_in_reflections", level == 2)
	mat.set_shader_parameter("cloud_fine_detail", level == 2)
	if Engine.is_editor_hint():
		return

	# The sky also lights the scene. Spread that work over several frames.
	environment.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	environment.sky.radiance_size = QUALITY_REFLECTIONS[cloud_quality]
	mat.shader = SKY_SHADER_FAST if cloud_quality == 0 or _lowered else SKY_SHADER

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

func _process(delta: float) -> void:

	# Without a sun it is always early afternoon, and without a moon there simply is none
	var sun := get_node_or_null("../Sun") as Node3D
	var moon := get_node_or_null("../Moon") as Node3D
	var sun_dir := sun.global_basis.z if sun else Vector3(0.45, 0.80, 0.39)
	var moon_basis := moon.global_basis if moon else Basis(Vector3.RIGHT, PI * 0.5)     # below the ground
	var moon_dir := moon_basis.z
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
	if moon and moon.has_method("get_phase_light") and not Engine.is_editor_hint():
		mat.set_shader_parameter("moon_brightness", moon.get_phase_light())
	mat.set_shader_parameter("moon_axes", moon_basis.inverse())
	# The stars turn the same way as the moon, but slowly, so you see the moon travel past them
	if not Engine.is_editor_hint():
		_star_turn = fposmod(_star_turn + deg_to_rad(star_speed) * delta, TAU)
	mat.set_shader_parameter("star_axes", (STAR_POLE * Basis(Vector3.RIGHT, _star_turn) * STAR_MAP).inverse())

	if not Engine.is_editor_hint():
		# Storms dim the soft light, in the game's own environments as well
		for node in _originals:
			if is_instance_valid(node) and node.environment:
				node.environment.ambient_light_energy = environment.ambient_light_energy
		_sky_time += delta
		mat.set_shader_parameter("sky_time", _sky_time)
		_change_clouds(mat, delta)
		_keep_speed(delta)
		_choose_dusk_colors(mat)
		if sun and "sun_brightness" in sun:
			mat.set_shader_parameter("sun_color", sun.sun_color)
			mat.set_shader_parameter("sun_brightness", sun.sun_brightness)
		var camera := get_viewport().get_camera_3d()
		var correct : bool = round_sun_and_moon and camera and not get_viewport().use_xr \
				and camera.projection == Camera3D.PROJECTION_PERSPECTIVE
		mat.set_shader_parameter("camera_forward", -camera.global_basis.z.normalized() if correct else Vector3.ZERO)

	if volumetric_clouds and not Engine.is_editor_hint():
		# Moving the sample point against the wind makes the clouds drift with it
		mat.set_shader_parameter("cloud_wind_direction", Vector2.from_angle(deg_to_rad(cloud_wind_angle)))
		_cloud_offset -= Vector2.from_angle(deg_to_rad(cloud_wind_angle)) * cloud_wind_speed * _wind * delta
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
	var clouds = get_node_or_null("../CloudOrchestrator")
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

## Pick new colours for the current sunrise or sunset.
func new_dusk_colors() -> void:
	# Mornings are rose, gold or pink, evenings have more dust in the air and burn deeper
	var moods := [Color(1.10, 0.86, 1.02), Color(1.12, 0.92, 0.84), Color(1.08, 0.78, 1.14)] if _was_morning == 1 \
			else [Color(1.05, 1.04, 0.72), Color(1.06, 0.92, 0.82), Color(1.12, 0.72, 0.70), Color(1.02, 0.78, 1.20)]
	var mood : Color = moods.pick_random().lerp(moods.pick_random(), randf() * 0.5)
	_dusk_tint = Color.WHITE.lerp(mood, dusk_variation)

func _choose_dusk_colors(mat: ShaderMaterial) -> void:
	# At noon and midnight nobody can see the change
	var sun := get_node_or_null("../Sun")
	var time : float = sun.time_of_day if sun and "time_of_day" in sun else 0.75
	var morning := int(time < 0.5)
	if morning != _was_morning:
		_was_morning = morning
		new_dusk_colors()
	mat.set_shader_parameter("dusk_tint", Vector3(_dusk_tint.r, _dusk_tint.g, _dusk_tint.b))
	var boost := sunrise_boost * morning
	mat.set_shader_parameter("dusk_vividness", dusk_vividness * (1.0 + 0.35 * boost))
	mat.set_shader_parameter("dusk_depth", boost * 7.0)

## True while the clouds are drawn at a lower resolution to keep the speed, see Keep Fps.
func is_quality_lowered() -> bool:
	return _lowered

# Looks at the time the graphics chip needs, not at the frame rate: V-Sync, a frame limit or a
# slow script say nothing about the clouds.
func _keep_speed(delta: float) -> void:
	if keep_fps <= 0 or cloud_quality == 0 or not _uses_volumetric_clouds():
		if _lowered:
			_lowered = false
			_apply_cloud_mode()
		return
	var viewport := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	var now := RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	if now <= 0.0:
		return
	_gpu_time = lerpf(_gpu_time, now, 1.0 - exp(-delta * 4.0))
	var allowed := 1000.0 / keep_fps
	if not _lowered:
		_slow_for = _slow_for + delta if _gpu_time > allowed else 0.0
		_fast_for += delta
		if _slow_for > 1.0:
			# Slow again right after going back up? Then wait longer before the next try.
			_patience = minf(_patience * 2.0, 240.0) if _fast_for < 10.0 else 15.0
			_switch_resolution(true)
	else:
		# The full quality takes about three times as long, so there must be room for that
		_fast_for = _fast_for + delta if _gpu_time * 3.0 < allowed else 0.0
		if _fast_for > _patience:
			_switch_resolution(false)

func _switch_resolution(lower: bool) -> void:
	_lowered = lower
	_slow_for = 0.0
	_fast_for = 0.0
	_apply_cloud_mode()

## Let the clouds catch up quickly for a few seconds, for example after a cut or a time skip.
func hurry_clouds(seconds : float = 6.0) -> void:
	_hurry = seconds

# These all live at the same height. Together they grow through each other: a thin bright
# layer right across the front of a dark heap. So only the strongest one is shown.
func _pick_low_cloud(any: bool) -> void:
	var best := _low_cloud
	# The new one has to be clearly stronger, or they would keep taking turns
	var most : float = _target_clouds.get(best, 0.0) + 0.08 if _target_clouds.get(best, 0.0) > 0.02 else 0.0
	if best == "nimbo_weight" and most > 0.14:
		return      # still raining
	for cloud in LOW_CLOUDS:
		# Rain needs its cloud, so that one goes first
		var strength : float = _target_clouds.get(cloud, 0.0)
		if cloud == "nimbo_weight" and strength > (0.06 if _low_cloud == cloud else 0.12):
			strength += 2.0
		if cloud != _low_cloud and strength > most and (any or cloud == "nimbo_weight"):
			best = cloud
			most = strength
	if best != _low_cloud:
		_low_cloud = best
		_low_cloud_age = 0.0

func _find_cloud_target(cloud: String) -> float:
	if not cloud in LOW_CLOUDS:
		return _target_clouds[cloud]
	if cloud != _low_cloud:
		return 0.0
	# Heaps and layers wait until the other has nearly gone. Rain can't wait.
	if cloud == "cumulus_weight":
		for other in LOW_CLOUDS:
			if other != cloud and _shown_clouds.get(other, 0.0) > 0.10:
				return 0.0
	elif cloud == "nimbo_weight":
		# It takes over from the other layers, so the sky never opens up when rain begins
		return maxf(_target_clouds[cloud], maxf(_target_clouds["cumulus_weight"] * 0.7,
				maxf(_target_clouds["stratus_weight"], _target_clouds["stratocumulus_weight"])))
	elif _shown_clouds.get("cumulus_weight", 0.0) > 0.10:
		return 0.0
	return _target_clouds[cloud]

# The weather can turn within seconds, but clouds need time to grow and dissolve
func _change_clouds(mat: ShaderMaterial, delta: float) -> void:
	var time := cloud_change_time
	var clouds = get_node_or_null("../CloudOrchestrator")
	if clouds and "calendar_speed" in clouds:
		time /= clouds.calendar_speed
	if _hurry > 0.0:
		_hurry -= delta
		time = minf(time, 3.0)
	# Let each kind stay a while. Rain can always come in, and so can clouds you pick yourself.
	_low_cloud_age += delta / time
	_pick_low_cloud(_low_cloud_age > 2.0 or _hurry > 0.0 or _target_clouds.get(_low_cloud, 0.0) < 0.10)
	for cloud in _target_clouds:
		var target : float = _find_cloud_target(cloud)
		if not cloud in _shown_clouds:
			_shown_clouds[cloud] = target      # the very first weather is just there
		# Rain clouds close in faster, so it doesn't rain out of a blue sky
		var speed := 14.0 if cloud == "nimbo_weight" and target > _shown_clouds[cloud] else 3.0
		var share := 1.0 - exp(-delta * speed / time)
		_shown_clouds[cloud] = move_toward(lerpf(_shown_clouds[cloud], target, share), target, delta * 0.005)
		mat.set_shader_parameter(cloud, _shown_clouds[cloud])

## Used by DynamicWeather when the weather has to be there right away.
func settle() -> void:
	if weather_manager and "CurrentState" in weather_manager and weather_manager.CurrentState:
		_on_weather_updated(weather_manager.CurrentState)
	_shown_clouds.clear()      # the next update shows the right ones at once
	_pick_low_cloud(true)

func get_save_data() -> Dictionary:
	return {
		"clouds": _shown_clouds.duplicate(), "low_cloud": _low_cloud, "low_cloud_age": _low_cloud_age,
		"cloud_x": _cloud_offset.x, "cloud_y": _cloud_offset.y, "sky_time": _sky_time, "star_turn": _star_turn,
		"dusk_color": [_dusk_tint.r, _dusk_tint.g, _dusk_tint.b], "morning": _was_morning,
	}

## Used by DynamicWeather.load_save_data(): the same clouds in the same place.
func load_save_data(data: Dictionary) -> void:
	_shown_clouds = data.get("clouds", {}).duplicate()
	if data.get("low_cloud", "") in LOW_CLOUDS:
		_low_cloud = data["low_cloud"]
	_low_cloud_age = data.get("low_cloud_age", 100.0)
	_cloud_offset = Vector2(data.get("cloud_x", 0.0), data.get("cloud_y", 0.0))
	_sky_time = data.get("sky_time", 0.0)
	_star_turn = data.get("star_turn", 0.0)
	var tint : Array = data.get("dusk_color", [1.0, 1.0, 1.0])
	_dusk_tint = Color(tint[0], tint[1], tint[2])
	_was_morning = int(data.get("morning", -1))

func _on_weather_updated(state) -> void:
	
	var mat = environment.sky.sky_material
	_wind = lerpf(0.6, 1.8, state.WindSpeed)
	# Only thick layers make the sky behind them darker, not heaps or thin streaks high up
	var overcast := maxf(state.NimboWeight * 1.3, maxf(state.StratusWeight * 1.1 - 0.1, state.StratocumulusWeight * 0.5 - 0.15))
	mat.set_shader_parameter('cloud_coverage', clampf(overcast, 0.0, 1.0) * 0.7)
	mat.set_shader_parameter("cirrus_weight", state.CirrusWeight)
	mat.set_shader_parameter("cirrostratus_weight", state.CirrostratusWeight)
	_target_clouds = {
		"cumulus_weight": state.CumulusWeight,
		"stratus_weight": state.StratusWeight,
		"stratocumulus_weight": state.StratocumulusWeight,
		"nimbo_weight": state.NimboWeight,
		"altocumulus_weight": state.AltocumulusWeight,
	}
	mat.set_shader_parameter('fog_density',      state.FogDensity)
	mat.set_shader_parameter('precipitation',    state.Precipitation)
	mat.set_shader_parameter('light_multiplier', state.LightMultiplier)
	mat.set_shader_parameter("nimbo_lod", get_lod_tier())
	mat.set_shader_parameter("nimbo_turbulence", state.Precipitation)
	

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
