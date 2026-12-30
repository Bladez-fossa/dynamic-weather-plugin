extends DirectionalLight3D

## The time when the game starts: 0 = midnight, 0.25 = sunrise, 0.5 = noon, 0.75 = sunset. Read or change it while playing.
@export_range(0.0, 1.0) var time_of_day: float = 0.5
## Length of a whole day and night, in seconds.
@export var day_length: float = 120.0
## Cycle: day and night follow each other. Always Day and Always Night: time goes on, but
## the sun circles around the sky without setting, or without rising, as it does near the poles.
@export_enum("Cycle", "Always Day", "Always Night") var day_night : int = 0:
	set(value):
		if value != day_night:
			_old_path = _get_path_angles()
			day_night = value
			_glide = GLIDE_TIME       # move there instead of jumping
@export_group("Sun")
## Colour of the sun in the sky, of its light on the ground and on the clouds.
@export var sun_color : Color = Color(1.0, 0.96, 0.86)
## How bright the sun and the glow around it look in the sky. This doesn't light the ground.
@export_range(0.0, 10.0, 0.1) var sun_brightness : float = 3.0
## How strongly the sun lights the ground and everything on it.
@export_range(0.0, 5.0, 0.05) var sunlight_energy : float = 1.3
@export_group("")
## Turn off other DirectionalLights in your scene, or there would be two suns and light
## all night. Lights in the group "keep_light" stay on.
@export var turn_off_other_suns : bool = true

# ── Weather integration ──────────────────────────────────────
var _cloud_dim_t : float = 0.0
var _cloud_mult  : float = 1.0

# NEW: stores the pure sun brightness (before cloud dimming)
var _base_energy: float = 1.0

# The path across the sky. Both 0 = straight overhead with 12 hours of daylight.
# The SeasonManager changes them with the season.
var _latitude : float = 0.0      # how far the path leans over, in radians
var _declination : float = 0.0   # how far the sun is towards summer, in radians
var _compass : float = 0.0       # which way the path runs, from the scene
const GLIDE_TIME := 3.0
var _glide : float = 0.0           # seconds left of the move to another path
var _old_path : Vector2 = Vector2.ZERO

var _turned_off : Array[DirectionalLight3D] = []

func _ready() -> void:
	_compass = rotation.y
	if turn_off_other_suns:
		for light in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
			_turn_off(light)
		get_tree().node_added.connect(_on_node_added)

func _exit_tree() -> void:
	for light in _turned_off:
		if is_instance_valid(light):
			light.visible = true
	_turned_off.clear()

func _on_node_added(node: Node) -> void:
	if node is DirectionalLight3D:
		_turn_off.call_deferred(node)     # wait until its groups are in place

func _turn_off(light: DirectionalLight3D) -> void:
	if not is_instance_valid(light) or not light.is_inside_tree() or not light.visible:
		return
	if light.is_in_group(&"keep_light") or light.get_world_3d() != get_world_3d():
		return
	# Leave the lights of this weather alone, and those of any other weather
	var node : Node = light
	while node:
		if node is DynamicWeather:
			return
		node = node.get_parent()
	light.visible = false
	_turned_off.append(light)
	print("Dynamic Weather: turned off the light '%s', because the weather has its own sun. Add it to the group \"keep_light\" to keep it on." % light.name)

func _process(delta: float) -> void:
	time_of_day = fmod(time_of_day + delta / maxf(day_length, 0.1), 1.0)
	_glide = maxf(_glide - delta, 0.0)

	global_basis = get_sky_basis(0.0, _get_path_angles().y)

	# sun_dir is the light's FORWARD vector (direction it shines)
	var sun_dir = global_transform.basis.z
	# sun_height = altitude of the sun: +1 at noon, -1 at midnight
	var sun_height = sun_dir.y
	_base_energy = smoothstep(-0.1, 0.15, sun_height)   # 1.0 during day, 0.0 at night

	# Dim the actual light energy with clouds (keep the base energy separate)
	var nimbo_factor = lerp(1.0, 0.0, _cloud_dim_t)
	light_energy = _base_energy * nimbo_factor * _cloud_mult * sunlight_energy
	light_color = sun_color * _find_light_color(rad_to_deg(asin(clampf(sun_height, -1.0, 1.0))))
	# Below the horizon it must not shine up through the ground
	light_energy *= smoothstep(-0.03, 0.05, sun_height)
	shadow_opacity = smoothstep(0.0, 0.2, sun_height)
	visible = true

# How far the path leans over (x) and how far the sun is to the side of it (y), in radians.
# Far north or south with the sun far to one side, it circles without crossing the horizon.
func _get_path_angles() -> Vector2:
	var path := Vector2(_latitude, _declination)
	var side := -1.0 if _latitude < 0.0 else 1.0
	if day_night == 1:
		path = Vector2(deg_to_rad(61.0), deg_to_rad(47.0)) * side      # 18 to 76 degrees up
	elif day_night == 2:
		path = Vector2(deg_to_rad(67.0), deg_to_rad(-43.0)) * side     # 20 to 66 degrees down
	return path.lerp(_old_path, smoothstep(0.0, GLIDE_TIME, _glide))

## The hour that decides how warm it is: 0 = midnight, 0.5 = noon. Where it is always
## day it also stays as warm as by day, and where it is always night as cold as by night.
func get_temperature_time() -> float:
	var daylight := get_daylight_hours() / 24.0
	if day_night == 1:
		return 0.5 + daylight * 0.36 * sin((time_of_day - 0.5) * TAU)
	if day_night == 2:
		return fposmod((1.0 - daylight) * 0.30 * sin(time_of_day * TAU), 1.0)
	return time_of_day

# White by day, gold and then orange when the sun is low, like the clouds and the sky
func _find_light_color(height: float) -> Color:
	var color := Color(1.0, 0.76, 0.48).lerp(Color.WHITE, smoothstep(7.0, 22.0, height))
	return Color(1.0, 0.50, 0.24).lerp(color, smoothstep(0.0, 8.0, height))

## Choose the sun's path. Latitude is the distance from the equator in degrees:
## 0 = straight overhead, 60 = low in the sky. The sun is as high at noon as it has
## to be to shine for that many hours. Near the equator every day has about 12.
func set_path(latitude: float, daylight_hours: float) -> void:
	_latitude = deg_to_rad(clampf(latitude, -66.0, 66.0))
	_declination = 0.0
	if absf(_latitude) > 0.01:
		var half_day := clampf(daylight_hours, 1.0, 23.0) / 24.0 * PI
		_declination = clampf(atan(-cos(half_day) / tan(_latitude)), -0.41, 0.41)   # Earth leans 23.4 degrees

## How long the sun is up today, in hours.
func get_daylight_hours() -> float:
	return acos(clampf(-tan(_latitude) * tan(_declination), -1.0, 1.0)) / PI * 24.0

## How far the sun is towards summer right now, in radians.
func get_declination() -> float:
	return _declination

## The direction (+Z) of something that crosses the sky on the sun's path, but
## "behind" radians later and "offset" radians to the side. The moon uses this too.
func get_sky_basis(behind: float, offset: float) -> Basis:
	return Basis(Vector3.UP, _compass) * Basis(Vector3.BACK, _get_path_angles().x) \
			* Basis(Vector3.RIGHT, time_of_day * TAU + PI * 0.5 - behind) * Basis(Vector3.UP, offset)

## Returns the undimmed sun energy (for cloud shaders to use directly)
func get_base_energy() -> float:
	return _base_energy

## How strongly the sun would shine without clouds: 0 = night, 1 = straight above.
func get_sun_strength() -> float:
	return clampf(global_transform.basis.z.y, 0.0, 1.0)

func get_save_data() -> Dictionary:
	return {"time_of_day": time_of_day, "day_night": day_night}

## Used by DynamicWeather.load_save_data().
func load_save_data(data: Dictionary) -> void:
	time_of_day = fposmod(data.get("time_of_day", time_of_day), 1.0)
	day_night = int(data.get("day_night", day_night))
	_glide = 0.0      # be there at once

func apply_cloud_dimming(dim_t: float, light_mult: float) -> void:
	_cloud_dim_t = dim_t
	_cloud_mult  = light_mult
