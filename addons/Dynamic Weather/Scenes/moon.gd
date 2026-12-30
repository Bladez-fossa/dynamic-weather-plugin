extends Node3D
## Moves the moon along the same path across the sky as the sun: up in the east,
## down in the west. It falls a little further behind the sun every day, which
## gives the moon its phases (the sky shader lights it from the sun's direction).

## Days from one full moon to the next. The real moon takes 29.5.
@export_range(1.0, 60.0) var lunar_cycle_days : float = 29.5
## Where in the cycle the moon starts: 0 = new moon, 0.5 = full moon.
@export_range(0.0, 1.0) var start_phase : float = 0.5
## How far the moon's path is tilted away from the sun's, in degrees. The real tilt is about 5.
@export_range(0.0, 30.0) var orbit_tilt : float = 5.0
## Orbit speed in radians per second, only used if there is no sun to follow.
@export var orbit_speed : float = 0.05

@export_group("Moonlight")
## Let the moon light up the ground at night.
@export var moonlight_enabled : bool = true
## Brightness under a full moon, high in a clear sky.
@export_range(0.0, 1.0) var moonlight_energy : float = 0.17
## Colour of the moonlight on the ground.
@export var moonlight_color : Color = Color(0.74, 0.82, 1.0)
## Shadows look great but cost performance.
@export var moonlight_shadows : bool = false

var _light : DirectionalLight3D
var _sun : Node3D
var _phase : float = 0.5
var _angle : float = 0.0

func _ready() -> void:
	# Run after the sun has moved, so the moon is never a frame behind it
	process_priority = 1
	_sun = get_node_or_null("../Sun")
	_phase = start_phase

	# A light shines along its -Z axis, and this node's +Z points at the moon
	_light = DirectionalLight3D.new()
	_light.name = "Moonlight"
	_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(_light)

func _process(delta: float) -> void:
	_move(delta)
	_update_light()

## How much of the moon is lit up: 0 = new moon, 1 = full moon.
func get_phase_light() -> float:
	return 0.5 - 0.5 * cos(_phase * TAU)

## How bright moonlight is right now, from 0 to 1: phase, height, daylight and clouds.
func get_moonlight() -> float:
	var light := get_phase_light() * smoothstep(0.0, 0.25, global_basis.z.y)
	if _sun and _sun.has_method("get_base_energy"):
		light *= 1.0 - _sun.get_base_energy()
	if _sun and "_cloud_dim_t" in _sun:
		light *= lerpf(1.0, 0.35, _sun._cloud_dim_t)
	return light

func get_save_data() -> Dictionary:
	return {"phase": _phase}

## Used by DynamicWeather.load_save_data().
func load_save_data(data: Dictionary) -> void:
	_phase = data.get("phase", _phase)

func _update_light() -> void:
	_light.visible = moonlight_enabled
	_light.light_energy = moonlight_energy * get_moonlight()
	_light.light_color = moonlight_color
	_light.shadow_enabled = moonlight_shadows
	if _light.light_energy < 0.002:
		_light.visible = false   # a light you can't see still costs time

func _move(delta: float) -> void:
	if _sun == null:
		_angle = fmod(_angle + orbit_speed * delta, TAU)
		basis = Basis(Vector3.RIGHT, _angle)
		return

	if "day_length" in _sun and _sun.day_length > 0.0:
		_phase = fmod(_phase + delta / (_sun.day_length * lunar_cycle_days), 1.0)

	if _sun.has_method("get_sky_basis"):
		# A full moon is opposite the sun, so it is high in winter and low in summer
		var offset : float = _sun.get_declination() * cos(_phase * TAU) + deg_to_rad(orbit_tilt)
		global_basis = _sun.get_sky_basis(_phase * TAU, offset)
		return

	# Some other light is used as the sun. It turns around its own sideways axis. Follow the same circle,
	# but behind it: half a turn behind is a full moon.
	var yaw := Basis(Vector3.UP, _sun.rotation.y)
	var turn := Basis(Vector3.RIGHT, _sun.rotation.x - _phase * TAU)
	var tilt := Basis(Vector3.UP, deg_to_rad(orbit_tilt))
	global_basis = yaw * turn * tilt
