extends DynamicWeatherCloudBase

## How fast these clouds appear and disappear. Higher = faster.
@export var coverage_speed: float = 1.2
## How fast they darken when the weather gets worse. Higher = faster.
@export var precip_speed: float = 2.0

@export_group("Mesh Setup")
## Width of the cloud layer around the camera, in metres. Only read when the game starts.
@export var plane_size: float = 3000.0
## Height of each layer, in metres. More layers look thicker and cost more. Only read when the game starts.
@export var shell_heights: Array[float] = [180.0, 210.0]

@export_group("Wind")
## Which way they drift, as x and z.
@export var wind_dir: Vector2 = Vector2(1.0, 0.3)
## How fast they drift.
@export_range(0.0, 10.0) var wind_speed: float = 1.0

@export_group("Sky Coverage")
## How many gaps there are when only a few clouds are wanted. Higher = emptier sky.
@export_range(0.0, 1.0) var min_coverage_threshold: float = 0.72
## How many gaps there are when the most clouds are wanted. Lower = fuller sky.
@export_range(-0.5, 1.0) var max_coverage_threshold: float = 0.20
## How soft the edges of the puffs are.
@export_range(0.05, 0.5) var coverage_smoothness: float = 0.12

@export_group("")
## How fast the puffs change shape with the weather.
@export_range(0.1, 3.0) var shape_speed: float = 0.5

# The shape of the puffs. The weather decides these, see _on_weather_updated().
var puff_scale: float = 0.75
var puff_contrast: float = 1.8
var gap_sharpness: float = 0.80
var clump_strength: float = 0.5
var warp_strength: float = 0.9
var target_puff_scale: float = 0.75
var target_puff_contrast: float = 1.8
var target_gap_sharpness: float = 0.80
var target_clump_strength: float = 0.5
var target_warp_strength: float = 0.9

var _coverage: float = 0.0
var _precipitation: float = 0.0
var _light_multiplier: float = 1.0
var target_coverage: float = 0.0
var target_precipitation: float = 0.0
var target_light_multiplier: float = 1.0
var _first_update: bool = true

var _shells: Array[MeshInstance3D] = []
var _camera: Camera3D

func _ready() -> void:
	super._ready()
	_camera = get_viewport().get_camera_3d()
	_coverage = target_coverage
	_precipitation = target_precipitation
	_light_multiplier = target_light_multiplier
	_generate_shells()
	_set_shells_visible(false)

	if weather_manager:
		weather_manager.connect("WeatherUpdated", _on_weather_updated)
	else:
		push_error("Altocumulus: DynamicWeather not found.")

func _generate_shells() -> void:
	for shell in _shells:
		shell.queue_free()
	_shells.clear()

	for i in shell_heights.size():
		var plane = PlaneMesh.new()
		plane.size = Vector2(plane_size, plane_size)
		# Fix: dropped from 60×60 to 12×12 — domain warp displacement is
		# low-frequency so extra verts bought nothing but vertex shader cost
		plane.subdivide_width  = 12
		plane.subdivide_depth  = 12

		var mesh_instance = MeshInstance3D.new()
		mesh_instance.mesh = plane
		mesh_instance.position.y = shell_heights[i]
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh_instance.name = "AltoShell_%d" % i

		var mat = ShaderMaterial.new()
		mat.shader = preload("Shaders/altocumulus.gdshader")
		mat.set_shader_parameter("shell_layer", float(i))
		mesh_instance.set_surface_override_material(0, mat)

		add_child(mesh_instance)
		_shells.append(mesh_instance)

func _process(delta: float) -> void:
	if _camera == null:
		_camera = get_viewport().get_camera_3d()
		return

	var cam_pos = _camera.global_position
	global_position = Vector3(cam_pos.x, global_position.y, cam_pos.z)

	_coverage         = lerp(_coverage,         target_coverage,         coverage_speed * delta)
	_precipitation    = lerp(_precipitation,    target_precipitation,    precip_speed * delta)
	_light_multiplier = lerp(_light_multiplier, target_light_multiplier, 0.02 * delta)

	puff_scale     = lerp(puff_scale,     target_puff_scale,     shape_speed * delta)
	puff_contrast  = lerp(puff_contrast,  target_puff_contrast,  shape_speed * delta)
	gap_sharpness  = lerp(gap_sharpness,  target_gap_sharpness,  shape_speed * delta)
	clump_strength = lerp(clump_strength, target_clump_strength, shape_speed * delta)
	warp_strength  = lerp(warp_strength,  target_warp_strength,  shape_speed * delta)

	_update_materials()

func _update_materials() -> void:
	var sun_direction = Vector3(0.0, 1.0, 0.0)
	var sun_energy    = 1.0
	if sun_node:
		sun_direction = sun_node.get_global_transform().basis.z.normalized()
		sun_energy    = sun_node.get_base_energy() if sun_node.has_method("get_base_energy") \
						else sun_node.light_energy

	var moon_direction = Vector3(0.0, -1.0, 0.0)
	if moon_node:
		moon_direction = -moon_node.get_global_transform().basis.z.normalized()

	for shell in _shells:
		# Skip invisible shells entirely
		if not shell.visible:
			continue

		var mat := shell.get_active_material(0) as ShaderMaterial
		if mat == null:
			continue

		# Dynamic uniforms — change every frame
		mat.set_shader_parameter("sun_dir",        sun_direction)
		mat.set_shader_parameter("sun_energy",     sun_energy)
		mat.set_shader_parameter("moon_dir",       moon_direction)
		mat.set_shader_parameter("cloud_coverage", _coverage)
		mat.set_shader_parameter("precipitation",  _precipitation)
		mat.set_shader_parameter("light_multiplier", _light_multiplier)
		mat.set_shader_parameter("wind_dir",       wind_dir)
		mat.set_shader_parameter("wind_speed",     wind_speed)

		mat.set_shader_parameter("puff_scale",             puff_scale)
		mat.set_shader_parameter("puff_contrast",          puff_contrast)
		mat.set_shader_parameter("gap_sharpness",          gap_sharpness)
		mat.set_shader_parameter("clump_strength",         clump_strength)
		mat.set_shader_parameter("warp_strength",          warp_strength)
		mat.set_shader_parameter("min_coverage_threshold", min_coverage_threshold)
		mat.set_shader_parameter("max_coverage_threshold", max_coverage_threshold)
		mat.set_shader_parameter("coverage_smoothness",    coverage_smoothness)


func _set_shells_visible(state: bool) -> void:
	for shell in _shells:
		shell.visible = state

## Used by DynamicWeather when the weather has to be there right away.
func settle() -> void:
	_coverage = target_coverage
	_precipitation = target_precipitation
	_light_multiplier = target_light_multiplier

func _on_weather_updated(state) -> void:
	target_coverage         = state.AltocumulusWeight
	target_precipitation    = state.Precipitation
	target_light_multiplier = state.LightMultiplier

	target_puff_contrast  = lerp(1.8, 0.8,  state.Precipitation)
	target_gap_sharpness  = lerp(0.80, 0.20, state.Precipitation)
	target_puff_scale     = lerp(0.75, 1.6,  state.Precipitation)
	target_warp_strength  = lerp(0.9,  1.5,  state.Precipitation)
	target_clump_strength = lerp(0.3,  0.8,  state.AltocumulusWeight)

	if _first_update:
		_coverage         = target_coverage
		_precipitation    = target_precipitation
		_light_multiplier = target_light_multiplier
		puff_scale        = target_puff_scale
		puff_contrast     = target_puff_contrast
		gap_sharpness     = target_gap_sharpness
		clump_strength    = target_clump_strength
		warp_strength     = target_warp_strength
		_first_update     = false
		_set_shells_visible(true)
