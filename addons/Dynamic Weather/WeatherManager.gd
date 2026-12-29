@tool
class_name DynamicWeather
extends Node3D

# Signal, property and method names stay in PascalCase on purpose: the other
# scripts and weather_system.tscn look them up by these exact names.
signal StormStateChanged(active: bool)
signal WeatherTransitionStarted(target_state: DynamicWeatherState)
signal WeatherTransitionCompleted(final_state: DynamicWeatherState)
signal WeatherUpdated(current_state: DynamicWeatherState)

@export var CurrentState: DynamicWeatherState
@export var TargetState: DynamicWeatherState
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
var _start_state: DynamicWeatherState
var _transitioning: bool = false
var _storm_active: bool = false

# Last-pushed precipitation values, so rain/snow are only updated when
# something actually changed.
var _last_rain_intensity: float = -1.0
var _last_drizzle_blend: float = -1.0
var _last_snow_intensity: float = -1.0
var _last_wind_speed: float = -1.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if TargetState == null or CurrentState == null:
		push_error("Dynamic Weather: Current State and Target State must be set on the weather system.")
		return
	# Work on a copy, or the .tres file itself would change while you play
	CurrentState = CurrentState.duplicate()
	change_weather(TargetState)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or CurrentState == null:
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

	# ── WeatherUpdated, throttled to SIGNAL_INTERVAL ───────────
	_signal_timer += delta
	# (tiny tolerance: six 1/60 s frames add up to a hair under 0.1)
	if _signal_timer >= SIGNAL_INTERVAL - 0.0001:
		WeatherUpdated.emit(CurrentState)
		_signal_timer = 0.0


## Choose the weather yourself. It fades over in TransitionDuration seconds and stays until
## you call ResumeWeather(). NimboWeight brings the rain or snow, Temperature decides which.
func SetWeather(new_state: DynamicWeatherState) -> void:
	if new_state == null:
		push_warning("SetWeather needs a DynamicWeatherState, but got null.")
		return
	# A copy, so you can go on changing yours without surprises
	var state := new_state.duplicate() as DynamicWeatherState
	var clouds := get_node_or_null("CloudOrchestrator")
	if clouds and clouds.has_method("follow_state"):
		clouds.follow_state(state)
	change_weather(state)


## Let the weather change by itself again.
func ResumeWeather() -> void:
	var clouds := get_node_or_null("CloudOrchestrator")
	if clouds and clouds.has_method("hold_weather"):
		clouds.hold_weather(-1.0)


## Used by the CloudOrchestrator for its own weather. Use SetWeather() in your game.
func change_weather(new_state: DynamicWeatherState) -> void:
	if new_state == null:
		return
	_transitioning = true
	TargetState = new_state
	WeatherTransitionStarted.emit(TargetState)
	_start_state = CurrentState.duplicate() as DynamicWeatherState
	_transition_timer = 0.0


func _derive_rain_from_clouds() -> void:
	var nimbo: float = CurrentState.NimboWeight
	var stratus: float = CurrentState.StratusWeight

	# Clamp wind
	CurrentState.WindSpeed = clampf(CurrentState.WindSpeed, 0.0, 1.0)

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
	CurrentState.CirrostratusWeight = lerpf(_start_state.CirrostratusWeight, TargetState.CirrostratusWeight, t)
	CurrentState.AltocumulusWeight = lerpf(_start_state.AltocumulusWeight, TargetState.AltocumulusWeight, t)
	CurrentState.CumulusWeight = lerpf(_start_state.CumulusWeight, TargetState.CumulusWeight, t)
	CurrentState.StratusWeight = lerpf(_start_state.StratusWeight, TargetState.StratusWeight, t)
	CurrentState.StratocumulusWeight = lerpf(_start_state.StratocumulusWeight, TargetState.StratocumulusWeight, t)
	CurrentState.NimboWeight = lerpf(_start_state.NimboWeight, TargetState.NimboWeight, t)

	# Rain, drizzle and snow are not lerped here: _derive_rain_from_clouds()
	# always recalculates them from the cloud weights right after this.


# ── Warnings in the editor ──────────────────────────────────
# What you miss without these nodes. The others can be deleted without harm.
const PARTS := {
	"WorldEnvironment": "there is no sky and there are no clouds.",
	"CloudOrchestrator": "the weather doesn't change by itself.",
	"Sun": "time stands still in the early afternoon and nothing lights the scene.",
	"Moon": "nights have no moon and no moonlight.",
}

var _check_waiting: bool = false

func _enter_tree() -> void:
	if Engine.is_editor_hint():
		# Look again when nodes come and go, for the yellow warning signs
		get_tree().node_added.connect(_check_later)
		get_tree().node_removed.connect(_check_later)


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		get_tree().node_added.disconnect(_check_later)
		get_tree().node_removed.disconnect(_check_later)


func _check_later(_node: Node) -> void:
	if _check_waiting or not is_inside_tree():
		return
	_check_waiting = true
	await get_tree().create_timer(0.5).timeout
	_check_waiting = false
	update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not is_inside_tree() or get_tree().edited_scene_root == null:
		return warnings
	if CurrentState == null or TargetState == null:
		warnings.append("Current State and Target State are empty, so there will be no weather.\nDrag ClearWeather.tres into both.")
	for part in PARTS:
		if not has_node(part):
			warnings.append("The node '%s' is missing: %s" % [part, PARTS[part]])
	var sun := get_node_or_null("Sun")
	if sun and "day_length" in sun and sun.day_length <= 0.0:
		warnings.append("Day Length on the Sun must be more than 0 seconds.")
	for node in get_tree().edited_scene_root.find_children("*", "Node", true, false):
		if node == self or is_ancestor_of(node):
			continue
		if node is WorldEnvironment and node.environment:
			warnings.append("'%s' has a sky of its own, which hides the weather sky here in the editor.\nWhile you play, the weather sky takes its place and your other settings, such as glow, stay. You can also delete it." % node.name)
		elif node is DirectionalLight3D and node.visible and not node.is_in_group(&"keep_light"):
			warnings.append("'%s' is a second sun. The weather has its own, so this one is turned off while you play.\nDelete it, or add it to the group \"keep_light\" to keep it on." % node.name)
		elif node.get_script() == get_script():
			warnings.append("There is another weather system in this scene: '%s'. One is enough." % node.name)
	return warnings
