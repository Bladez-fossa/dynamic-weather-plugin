extends DynamicWeatherCloudBase

## Colour of the mist in rain and snow by day.
@export var day_fog_color: Color = Color(0.78, 0.80, 0.84, 1.0)
## The same at night.
@export var night_fog_color: Color = Color(0.10, 0.12, 0.18, 1.0)

var _mesh_instance: MeshInstance3D = null
var _current_alpha: float = 0.0
var _target_alpha: float  = 0.0

func _ready() -> void:
	super._ready()   # finds sun_node and weather_manager automatically

	process_priority = 10      # after the camera has moved
	_mesh_instance = _find_mesh_instance()
	if _mesh_instance:
		var mat := ShaderMaterial.new()
		mat.shader = preload("Shaders/fog_volumee.gdshader")
		_mesh_instance.material_override = mat
	else:
		push_error("FogVolume: No MeshInstance3D child found!")

	# Connect to DynamicWeather using inherited weather_manager
	if weather_manager and weather_manager.has_signal("WeatherUpdated"):
		weather_manager.connect("WeatherUpdated", _on_weather_updated)
	else:
		push_warning("FogVolume: DynamicWeather not found – fog won't react to weather.")

func _find_mesh_instance() -> MeshInstance3D:
	for child in get_children():
		if child is MeshInstance3D:
			return child
	return null

func _on_weather_updated(state: Object) -> void:
	if state == null: return
	var nimbo: float = state.get("NimboWeight") if state.get("NimboWeight") != null else 0.0
	_target_alpha = clampf(nimbo * 0.5, 0.0, 0.5)

## Used by DynamicWeather when the weather has to be there right away.
func settle() -> void:
	_current_alpha = _target_alpha

func _process(delta: float) -> void:
	if not _mesh_instance:
		return

	_current_alpha = lerpf(_current_alpha, _target_alpha, delta * 0.8)
	# Stay around whichever camera is active, also one that was added later
	var camera := get_viewport().get_camera_3d()
	if camera:
		global_position = camera.global_position
	# Invisible fog still costs a full screen of work, so don't draw it
	_mesh_instance.visible = _current_alpha > 0.003 and camera != null

	# Use inherited sun_node instead of the old 'sun' export
	var sun_up := smoothstep(-0.12, 0.25, sun_node.basis.z.y) if sun_node else 1.0

	var fog_colour = lerp(night_fog_color, day_fog_color, sun_up)

	# Lightning lights up the fog as well
	var bolt := get_node_or_null("../Lightning") as Node3D
	if bolt and bolt.visible:
		fog_colour = fog_colour.lerp(Color(0.75, 0.82, 0.95), 0.6)

	var mat := _mesh_instance.material_override as ShaderMaterial
	if mat:
		mat.set_shader_parameter("storm_weight", _current_alpha)
		mat.set_shader_parameter("fog_color", fog_colour)
