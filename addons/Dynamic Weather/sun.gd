class_name Sunsystem
extends DirectionalLight3D

@export_range(0.0, 1.0) var time_of_day: float = 0.5   # start at noon (0.5)
@export var day_length: float = 120.0
# Optional: stays null (without an error) if the scene has no time label
@onready var time_label: Label = get_node_or_null("../TimeLabel/TimeLabel")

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

func _ready() -> void:
	_compass = rotation.y

func _process(delta: float) -> void:
	time_of_day = fmod(time_of_day + delta / day_length, 1.0)

	global_basis = get_sky_basis(0.0, _declination)

	# sun_dir is the light's FORWARD vector (direction it shines)
	var sun_dir = global_transform.basis.z
	# sun_height = altitude of the sun: +1 at noon, -1 at midnight
	var sun_height = sun_dir.y
	_base_energy = smoothstep(-0.1, 0.15, sun_height)   # 1.0 during day, 0.0 at night

	# Dim the actual light energy with clouds (keep the base energy separate)
	var nimbo_factor = lerp(1.0, 0.0, _cloud_dim_t)
	light_energy = _base_energy * nimbo_factor * _cloud_mult
	shadow_opacity = smoothstep(0.0, 0.2, sun_height)
	visible = true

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
	return Basis(Vector3.UP, _compass) * Basis(Vector3.BACK, _latitude) \
			* Basis(Vector3.RIGHT, time_of_day * TAU + PI * 0.5 - behind) * Basis(Vector3.UP, offset)

## Returns the undimmed sun energy (for cloud shaders to use directly)
func get_base_energy() -> float:
	return _base_energy

## How strongly the sun would shine without clouds: 0 = night, 1 = straight above.
func get_sun_strength() -> float:
	return clampf(global_transform.basis.z.y, 0.0, 1.0)

func apply_cloud_dimming(dim_t: float, light_mult: float) -> void:
	_cloud_dim_t = dim_t
	_cloud_mult  = light_mult
