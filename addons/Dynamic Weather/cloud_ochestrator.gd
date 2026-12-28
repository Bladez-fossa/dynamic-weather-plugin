class_name CloudOrchestrator
extends Node

# ── Noise settings ────────────────────────────────────────────────────────────
## Lower = slower, lazier weather changes. Higher = faster, more erratic.
@export var noise_speed: float = 0.015
## Seed — change this to get a completely different weather history
@export var noise_seed: int = 42
## How low precipitation can go (0.0 = allows full clear sky)
@export var min_precipitation: float = 0.0
## Share of the time with a sunny, almost cloudless sky: 0.25 = about a quarter.
## Only works fully when Min Precipitation is 0. Storms stay as common as before.
@export_range(0.0, 0.8) var clear_sky_chance: float = 0.25
## How high precipitation can go (1.0 = allows full storm)
@export var max_precipitation: float = 1.0

# ── Temperature ───────────────────────────────────────────────────────────────
## Coldest possible temperature in °C. Raise it above 2 for a world without snow.
@export var min_temperature: float = -12.0
## Warmest possible temperature in °C. Lower it below -1 for a world with only snow.
@export var max_temperature: float = 24.0
## How fast temperature drifts. Slower than the clouds, so cold spells last.
@export var temperature_speed: float = 0.006

# ── Throttle ──────────────────────────────────────────────────────────────────
## Only push to WeatherManager when precipitation shifts by at least this much
@export var update_threshold: float = 0.02
## Minimum time (seconds) between two weather pushes – prevents rapid jitter
@export var min_push_interval: float = 0.5

# ── Internal ──────────────────────────────────────────────────────────────────
var _noise: FastNoiseLite
var _noise_time: float = 0.0
var _temperature_time: float = 0.0
var _temperature: float = 15.0
var _last_pushed_temp: float = 15.0
var _last_pushed: float = 0.0
var _last_pushed_cirrus: float = 0.0
var _clear_below: float = 0.0       # noise values under this mean a clear sky
var _samples := PackedFloat32Array()   # sorted noise values, to find the one above
var _season: WeatherSeason          # set by the SeasonManager, null = no seasons
var _season_temperature: float = 15.0
var _hold: float = -1.0             # fixed precipitation, -1 = changes by itself
var _held_clouds: Dictionary = {}   # fixed cloud weights, empty = the weather decides
var _push_now: bool = false
var _reusable_state: WeatherState
var _weather_manager: Node         # cached reference to WeatherManager
var _time_since_push: float = 99.0  # start large so first push goes through

func _ready() -> void:
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.seed = noise_seed
	_noise.frequency = 1.0

	_reusable_state = WeatherState.new()
	_measure_noise()
	_clear_below = _find_clear_threshold(clear_sky_chance)
	_temperature = _sample_temperature()
	_last_pushed = _sample_precipitation()

	# Try to find the WeatherManager – look for a sibling node with the signal
	_weather_manager = _find_weather_manager()
	if _weather_manager:
		_push_state()   # initial state push
	else:
		push_error("CloudOrchestrator: WeatherManager not found – weather will not update.")
		# fallback to old behaviour
		_push_state()
		get_parent().SetWeather(_reusable_state)

func _process(delta: float) -> void:
	_noise_time += delta * noise_speed * (_season.weather_speed if _season else 1.0)
	_temperature_time += delta * temperature_speed
	_temperature = _sample_temperature()
	_time_since_push += delta

	var new_precip: float = _sample_precipitation()

	# Only push if the change is big enough AND enough time has passed
	var changed: bool = absf(new_precip - _last_pushed) >= update_threshold \
			or absf(_temperature - _last_pushed_temp) >= 1.0 \
			or absf(_sample_cirrus(new_precip) - _last_pushed_cirrus) >= 0.1
	# The temperature follows the time of day with seasons, so it needs more updates.
	# But let each change finish first, or old clouds would never fade out completely.
	var interval: float = min_push_interval
	if _season:
		var fade: float = _weather_manager.TransitionDuration if _weather_manager else 3.0
		interval = minf(interval, fade + 0.2)
	if _push_now or (changed and _time_since_push >= interval):
		_push_now = false
		_last_pushed = new_precip
		_push_state()
		_time_since_push = 0.0

## Used by the SeasonManager. Without a season, the settings of this node count again.
func set_season(season: WeatherSeason, temperature: float, right_now: bool = false) -> void:
	_season = season
	_season_temperature = temperature
	_clear_below = _find_clear_threshold(season.clear_sky_chance if season else clear_sky_chance)
	_push_now = _push_now or right_now

## Keep one kind of weather: 0 = clear, 0.3 = fair, 0.5 = grey, 1 = storm.
## The temperature decides between rain and snow. -1 lets it change by itself again.
func hold_weather(precipitation: float) -> void:
	_held_clouds = {}
	_hold = clampf(precipitation, 0.0, 1.0) if precipitation >= 0.0 else -1.0
	_push_now = true

## Show only the clouds you name, from 0 to 1, for example {"Cumulus": 0.7, "Cirrus": 0.5}.
## Names: Cirrus, Altocumulus, Cumulus, Stratus, Nimbo. {} goes back to normal weather.
## Nimbo brings rain or snow, but no thunder: use hold_weather(1.0) for a storm.
func hold_clouds(weights: Dictionary) -> void:
	_held_clouds = weights.duplicate()
	_hold = -1.0
	if not weights.is_empty():
		# How dark the day gets. Storms start at 0.6, so stay under that.
		_hold = maxf(0.55 * weights.get("Nimbo", 0.0), 0.4 * weights.get("Stratus", 0.0))
	_push_now = true

func _sample_precipitation() -> float:
	if _hold >= 0.0:
		return _hold
	var raw: float = (_noise.get_noise_1d(_noise_time) + 1.0) * 0.5
	# Everything under the threshold is a clear day. The values above it are spread
	# out again from 0, and from 0.6 (where storms begin) nothing changes.
	if raw <= _clear_below:
		raw = 0.0
	elif raw < 0.6:
		raw = remap(raw, _clear_below, 0.6, 0.0, 0.6)
	if _season:
		return raw * _season.max_precipitation
	return lerpf(min_precipitation, max_precipitation, raw)

# Noise values are not spread evenly, so measure which value gives the wanted share
func _find_clear_threshold(share: float) -> float:
	if share <= 0.0 or _samples.is_empty():
		return 0.0
	return minf(_samples[int(share * (_samples.size() - 1))], 0.59)

func _measure_noise() -> void:
	for i in 4000:
		_samples.append((_noise.get_noise_1d(i * 0.37) + 1.0) * 0.5)
	_samples.sort()

# Cirrus comes and goes by itself: some clear days are pure blue, others have streaks
func _sample_cirrus(p: float) -> float:
	var raw: float = _noise.get_noise_1d(_noise_time * 1.7 + 9000.0) * 0.5 + 0.5
	return smoothstep(0.30, 0.72, raw) * clampf(1.0 - p * 1.8, 0.0, 1.0)

func _sample_temperature() -> float:
	if _season:
		return _season_temperature
	# Same noise, sampled far away so it doesn't follow the precipitation curve
	var raw: float = (_noise.get_noise_1d(_temperature_time + 5000.0) + 1.0) * 0.5
	return lerpf(min_temperature, max_temperature, raw)

func _push_state() -> void:
	var p := _last_pushed   # use the actual value we're pushing

	# Compute cloud weights directly from precipitation
	_reusable_state.CirrusWeight      = _sample_cirrus(p)
	_last_pushed_cirrus = _reusable_state.CirrusWeight
	_reusable_state.CumulusWeight     = clampf(1.0 - absf(p - 0.3) * 3.0, 0.0, 0.7) * smoothstep(0.0, 0.1, p)
	_reusable_state.AltocumulusWeight = clampf(1.0 - absf(p - 0.6) * 4.0, 0.0, 0.6)
	_reusable_state.StratusWeight     = clampf(1.0 - absf(p - 0.42) * 5.5, 0.0, 0.75)
	_reusable_state.NimboWeight       = clampf((p - 0.45) * 5.0, 0.0, 0.9)

	if not _held_clouds.is_empty():
		for cloud in ["Cirrus", "Altocumulus", "Cumulus", "Stratus", "Nimbo"]:
			_reusable_state.set(cloud + "Weight", clampf(_held_clouds.get(cloud, 0.0), 0.0, 1.0))

	_reusable_state.Precipitation   = p
	_reusable_state.Temperature     = _temperature
	_last_pushed_temp = _temperature
	_reusable_state.LightMultiplier = lerpf(1.0, 0.3, p)
	_reusable_state.FogDensity      = lerpf(0.0, 0.5, p)
	_reusable_state.WindSpeed       = lerpf(1.0, 6.0, p)
	_reusable_state.Humidity        = p
	_reusable_state.CloudCoverage   = maxf(
		_reusable_state.CirrusWeight,
		maxf(_reusable_state.CumulusWeight,
		maxf(_reusable_state.AltocumulusWeight,
		maxf(_reusable_state.StratusWeight, _reusable_state.NimboWeight)))
	)

	if _weather_manager:
		_weather_manager.SetWeather(_reusable_state)
	else:
		# fallback – only if WeatherManager was not auto‑found
		get_parent().SetWeather(_reusable_state)

# ── Auto‑find WeatherManager (same method as ThunderController) ────────────────
func _find_weather_manager() -> Node:
	for child in get_tree().root.get_children():
		var found = _search_node(child)
		if found:
			return found
	return null

func _search_node(node: Node) -> Node:
	if node.has_signal("WeatherUpdated"):
		return node
	for child in node.get_children():
		var found = _search_node(child)
		if found:
			return found
	return null
