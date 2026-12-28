class_name WeatherManager
extends Node3D

# Signal, property and method names stay in PascalCase on purpose: the other
# scripts and weather_system.tscn look them up by these exact names.
signal StormStateChanged(active: bool)
signal WeatherTransitionStarted(target_state: WeatherState)
signal WeatherTransitionCompleted(final_state: WeatherState)
signal WeatherUpdated(current_state: WeatherState)

@export var CurrentState: WeatherState
@export var TargetState: WeatherState
@export var TransitionDuration: float = 5.0
@export var _precipitationSystem: Node
@export var _snowSystem: Node

## At or above this temperature (°C) everything falls as rain.
@export var snowStartTemp: float = 2.0
## At or below this temperature (°C) everything falls as snow.
## In between you get a mix of rain and snow.
@export var snowFullTemp: float = -1.0
@export var stormPrecipWeight: float = 0.65
@export var stormNimboWeight: float = 0.70

# Throttle WeatherUpdated — cloud controllers lerp internally, so they don't
# need 60 updates/sec. 10 Hz is plenty.
const SIGNAL_INTERVAL: float = 0.1

var _signal_timer: float = 0.0
var _transition_timer: float = 0.0
var _start_state: WeatherState
var _transitioning: bool = false
var _storm_active: bool = false

# Last-pushed precipitation values, so rain/snow are only updated when
# something actually changed.
var _last_rain_intensity: float = -1.0
var _last_drizzle_blend: float = -1.0
var _last_snow_intensity: float = -1.0
var _last_wind_speed: float = -1.0


func _ready() -> void:
	print("WeatherManager Ready")
	if TargetState == null or CurrentState == null:
		print("❌ Weather states are not assigned in the inspector!")
		return
	print("✅ Weather states are assigned in the inspector!")
	print("Snow system: ", _snowSystem)
	SetWeather(TargetState)


func _process(delta: float) -> void:
	if CurrentState == null:
		return

	# ── Transition tick ────────────────────────────────────────
	if _transitioning and TargetState != null:
		_transition_timer += delta
		var t: float = clampf(_transition_timer / TransitionDuration, 0.0, 1.0)
		_interpolate_state(t)
		_derive_rain_from_clouds()

		if t >= 1.0:
			_transitioning = false
			WeatherTransitionCompleted.emit(CurrentState)
			print("Transition complete")

			# Force a signal and precipitation push at transition end
			# so all systems land exactly on the final state
			_signal_timer = SIGNAL_INTERVAL
			_last_rain_intensity = -1.0
			_last_drizzle_blend = -1.0
			_last_snow_intensity = -1.0
			_last_wind_speed = -1.0

	# ── Precipitation push — only when values changed ──────────
	var rain: float = CurrentState.RainIntensity
	var drizzle: float = CurrentState.DrizzleBlend
	var snow: float = CurrentState.SnowIntensity
	var wind: float = CurrentState.WindSpeed

	var rain_changed: bool = absf(rain - _last_rain_intensity) > 0.005 \
			or absf(drizzle - _last_drizzle_blend) > 0.005
	var snow_changed: bool = absf(snow - _last_snow_intensity) > 0.0005 \
			or absf(wind - _last_wind_speed) > 0.0005

	if rain_changed:
		if _precipitationSystem:
			_precipitationSystem.set_precipitation(rain, drizzle)
		_last_rain_intensity = rain
		_last_drizzle_blend = drizzle

	if snow_changed:
		if _snowSystem:
			_snowSystem.set_snow(snow, wind)
		_last_snow_intensity = snow
		_last_wind_speed = wind

	# ── Storm detection — runs every frame, cheap bool compare ─
	# Thunderstorms need rain: heavy precipitation in the cold is just heavy snow.
	var stormy: bool = CurrentState.Precipitation >= stormPrecipWeight \
			and CurrentState.NimboWeight >= stormNimboWeight \
			and CurrentState.RainIntensity > CurrentState.SnowIntensity
	if stormy != _storm_active:
		_storm_active = stormy
		StormStateChanged.emit(_storm_active)
		print("⛈️ STORM ACTIVE" if stormy else "🌤️ STORM ENDED")

	# ── WeatherUpdated, throttled to SIGNAL_INTERVAL ───────────
	_signal_timer += delta
	# (tiny tolerance: six 1/60 s frames add up to a hair under 0.1)
	if _signal_timer >= SIGNAL_INTERVAL - 0.0001:
		WeatherUpdated.emit(CurrentState)
		_signal_timer = 0.0


func SetWeather(new_state: WeatherState) -> void:
	if new_state == null:
		print("❌ Target weather state is null!")
		return
	_transitioning = true
	TargetState = new_state
	WeatherTransitionStarted.emit(TargetState)
	_start_state = CurrentState.duplicate() as WeatherState
	_transition_timer = 0.0


func _derive_rain_from_clouds() -> void:
	var nimbo: float = CurrentState.NimboWeight
	var stratus: float = CurrentState.StratusWeight

	# Clamp wind
	CurrentState.WindSpeed = clampf(CurrentState.WindSpeed, -1.0, 1.0)

	# Drizzle comes from stratus clouds that are not producing heavy precipitation.
	CurrentState.DrizzleBlend = clampf(stratus - nimbo, 0.0, 1.0)

	# ----------------------------------------------------
	# Temperature decides what falls, cloud cover decides how much.
	#
	# Temperature >= snowStartTemp  -> all rain
	# Temperature <= snowFullTemp   -> all snow
	# between them                  -> smooth blend
	# ----------------------------------------------------
	var snow_factor: float = clampf(
			inverse_lerp(snowStartTemp, snowFullTemp, CurrentState.Temperature), 0.0, 1.0)
	var rain_factor: float = 1.0 - snow_factor

	# Apply cloud coverage
	CurrentState.RainIntensity = rain_factor * nimbo
	CurrentState.SnowIntensity = snow_factor * nimbo


func _interpolate_state(t: float) -> void:
	CurrentState.Humidity = lerpf(_start_state.Humidity, TargetState.Humidity, t)
	CurrentState.CloudCoverage = lerpf(_start_state.CloudCoverage, TargetState.CloudCoverage, t)
	CurrentState.Precipitation = lerpf(_start_state.Precipitation, TargetState.Precipitation, t)
	CurrentState.Temperature = lerpf(_start_state.Temperature, TargetState.Temperature, t)
	CurrentState.WindSpeed = lerpf(_start_state.WindSpeed, TargetState.WindSpeed, t)
	CurrentState.FogDensity = lerpf(_start_state.FogDensity, TargetState.FogDensity, t)
	CurrentState.LightMultiplier = lerpf(_start_state.LightMultiplier, TargetState.LightMultiplier, t)

	CurrentState.CirrusWeight = lerpf(_start_state.CirrusWeight, TargetState.CirrusWeight, t)
	CurrentState.AltocumulusWeight = lerpf(_start_state.AltocumulusWeight, TargetState.AltocumulusWeight, t)
	CurrentState.CumulusWeight = lerpf(_start_state.CumulusWeight, TargetState.CumulusWeight, t)
	CurrentState.StratusWeight = lerpf(_start_state.StratusWeight, TargetState.StratusWeight, t)
	CurrentState.StratocumulusWeight = lerpf(_start_state.StratocumulusWeight, TargetState.StratocumulusWeight, t)
	CurrentState.NimboWeight = lerpf(_start_state.NimboWeight, TargetState.NimboWeight, t)

	# Rain, drizzle and snow are not lerped here: _derive_rain_from_clouds()
	# always recalculates them from the cloud weights right after this.
