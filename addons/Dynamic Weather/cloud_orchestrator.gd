extends Node

# ── Noise settings ────────────────────────────────────────────────────────────
## How fast the weather changes. Lower = slower and calmer.
@export var noise_speed: float = 0.015
## 0 = different weather in every game. Any other number gives the same weather each time,
## for example so that all players in a multiplayer game see the same.
@export var noise_seed: int = 0
## The best weather that can happen: 0 = a clear sky, 0.5 = always at least grey.
@export var min_precipitation: float = 0.0
## Share of the time with a sunny, almost cloudless sky: 0.25 = about a quarter.
## Only works fully when Min Precipitation is 0. Storms stay as common as before.
@export_range(0.0, 0.8) var clear_sky_chance: float = 0.25:
	set(value):
		clear_sky_chance = value
		if is_node_ready():      # changed while playing
			_clear_below = _find_clear_threshold(_season.clear_sky_chance if _season else value)
## How often grey days have stratocumulus: lumpy rolls with gaps between them,
## instead of a flat grey sky. Needs the volumetric clouds. Seasons have their own value.
@export_range(0.0, 1.0) var stratocumulus_chance: float = 0.35
## The worst weather that can happen: 0.45 = clouds only, 0.6 = steady rain, 1 = storms.
@export var max_precipitation: float = 1.0

# ── Temperature ───────────────────────────────────────────────────────────────
## Coldest possible temperature in °C. Raise it above 2 for a world without snow.
@export var min_temperature: float = -12.0
## Warmest possible temperature in °C. Lower it below -1 for a world with only snow.
@export var max_temperature: float = 24.0
## How fast temperature drifts. Slower than the clouds, so cold spells last.
@export var temperature_speed: float = 0.006

# ── Rain on the way ───────────────────────────────────────────────────────────
## Before rain or snow a thin white veil (cirrostratus) slowly covers the sky, with a
## halo around the sun. This is how many seconds before. 0 = never.
@export_range(0.0, 300.0) var rain_warning: float = 40.0

# ── Storm cloud ───────────────────────────────────────────────────────────────
## Show a cumulonimbus: a huge cloud that comes over the horizon before a storm,
## brings it, and moves away afterwards. Needs the volumetric clouds.
@export var storm_clouds: bool = true
## How long before a storm you can see it coming, in seconds.
@export_range(5.0, 300.0) var storm_warning: float = 35.0
## Share of the storms that come with this cloud. The others grow out of the rain.
@export_range(0.0, 1.0) var storm_cloud_chance: float = 0.4

# ── Throttle ──────────────────────────────────────────────────────────────────
## The weather only changes when it would be at least this different, from 0 to 1. Lower = more small changes.
@export var update_threshold: float = 0.02
## Shortest time between two changes, in seconds.
@export var min_push_interval: float = 0.5

## How visible the storm cloud is, 0 to 1.
var storm_cloud_strength: float = 0.0
## Where it is along the wind, in metres: below 0 = still coming, 0 = overhead, above 0 = leaving.
var storm_cloud_distance: float = 0.0
## Changes with every new storm cloud, so each one gets its own shape.
var storm_cloud_seed: Vector2 = Vector2.ZERO

const STORM_AT := 0.6               # precipitation where storms begin
const STORM_HORIZON := 27000.0      # a storm cloud appears this far away, in metres

# ── Internal ──────────────────────────────────────────────────────────────────
var _noise: FastNoiseLite
## The seed of this game, also when Noise Seed is 0. Save it to get the same weather back.
var current_seed: int = 0

var _given_state: DynamicWeatherState = null   # weather from DynamicWeather.set_weather()
var _noise_time: float = 0.0
var _temperature_time: float = 0.0
var _temperature: float = 15.0
var _last_pushed_temp: float = 15.0
var _last_pushed: float = 0.0
var _last_pushed_cirrus: float = 0.0
var _last_pushed_veil: float = 0.0
var _veil: float = 0.0
var _veil_timer: float = 0.0
var _clear_below: float = 0.0       # noise values under this mean a clear sky
var _samples := PackedFloat32Array()   # sorted noise values, to find the one above
var _season: DynamicWeatherSeason          # set by the SeasonManager, null = no seasons
var _season_temperature: float = 15.0
## How much faster than normal the weather changes. Set by the SeasonManager.
var calendar_speed: float = 1.0
var _hold: float = -1.0             # fixed precipitation, -1 = changes by itself
var _hold_falling: String = ""      # "rain" or "snow", or "" when the temperature decides
var _held_clouds: Dictionary = {}   # fixed cloud weights, empty = the weather decides
var _push_now: bool = false
var _storm_overhead: bool = false
var _storm_known: bool = false       # the coming storm has been seen in the forecast
var _storm_is_big: bool = false      # ...and brings a storm cloud
var _next_storm: float = INF         # seconds until the next storm, as forecast
var _forecast_timer: float = 0.0
var _storm_speed: float = 0.0        # metres per second
var _approach: float = 0.0           # seconds left of approach_storm()
var _approach_time: float = 1.0
var _reusable_state: DynamicWeatherState
var _weather_manager: Node         # cached reference to DynamicWeather
var _time_since_push: float = 99.0  # start large so first push goes through

func _ready() -> void:
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	current_seed = noise_seed
	if noise_seed == 0:
		current_seed = randi_range(1, 1 << 30)
		# Every curve starts at the same height, so don't begin at the beginning
		_noise_time = randf() * 1000.0
		_temperature_time = randf() * 1000.0
	_noise.seed = current_seed
	_noise.frequency = 1.0

	_reusable_state = DynamicWeatherState.new()
	_measure_noise()
	_clear_below = _find_clear_threshold(clear_sky_chance)
	_temperature = _sample_temperature()
	_last_pushed = _sample_precipitation()

	# Try to find the DynamicWeather – look for a sibling node with the signal
	_weather_manager = _find_weather_manager()
	if _weather_manager:
		_push_state()   # initial state push
	else:
		push_error("CloudOrchestrator: DynamicWeather not found – weather will not update.")
		# fallback to old behaviour
		_push_state()
		get_parent().change_weather(_reusable_state)

func _process(delta: float) -> void:
	_noise_time += delta * noise_speed * (_season.weather_speed * calendar_speed if _season else 1.0)
	_temperature_time += delta * temperature_speed
	_temperature = _sample_temperature()
	_time_since_push += delta

	_follow_approach(delta)
	var new_precip: float = _sample_precipitation()
	_move_storm_cloud(delta, new_precip)
	_update_veil(delta, new_precip)

	# Only push if the change is big enough AND enough time has passed
	var changed: bool = absf(new_precip - _last_pushed) >= update_threshold \
			or absf(_temperature - _last_pushed_temp) >= 1.0 \
			or absf(_sample_cirrus(new_precip) - _last_pushed_cirrus) >= 0.1 \
			or absf(_veil - _last_pushed_veil) >= 0.1
	# The temperature follows the time of day with seasons, so it needs more updates.
	# But let each change finish first, or old clouds would never fade out completely.
	var interval: float = min_push_interval
	if _season:
		var fade: float = _weather_manager.TransitionDuration if _weather_manager else 3.0
		interval = minf(interval, fade + 0.2)
	if _given_state:
		return      # someone else decides about the weather now
	if _push_now or (changed and _time_since_push >= interval):
		_push_now = false
		_last_pushed = new_precip
		_push_state()
		_time_since_push = 0.0

## Used by the SeasonManager. Without a season, the settings of this node count again.
func set_season(season: DynamicWeatherSeason, temperature: float, right_now: bool = false) -> void:
	_season = season
	_season_temperature = temperature
	_clear_below = _find_clear_threshold(season.clear_sky_chance if season else clear_sky_chance)
	_push_now = _push_now or right_now

## Keep one kind of weather: 0 = clear, 0.3 = fair, 0.5 = grey, 1 = storm.
## The temperature decides between rain and snow, unless you ask for "rain" or "snow": then it
## gets warm or cold enough for that. -1 lets it change by itself again.
func hold_weather(precipitation: float, falling: String = "") -> void:
	_hold_falling = falling if precipitation >= 0.0 else ""
	_given_state = null
	_held_clouds = {}
	_approach = 0.0
	_hold = clampf(precipitation, 0.0, 1.0) if precipitation >= 0.0 else -1.0
	_push_now = true

## Show only the clouds you name, from 0 to 1, for example {"Cumulus": 0.7, "Cirrus": 0.5}.
## Names: Cirrus, Cirrostratus, Altocumulus, Cumulus, Stratocumulus, Stratus, Nimbo, Cumulonimbus. {} goes back to normal weather.
## Nimbo brings rain or snow, but no thunder: use hold_weather(1.0) for a storm.
## Cumulonimbus puts a storm cloud in the distance.
func hold_clouds(weights: Dictionary) -> void:
	_hold_falling = ""
	_given_state = null
	_held_clouds = weights.duplicate()
	_approach = 0.0
	_hold = -1.0
	if not weights.is_empty():
		# How dark the day gets. Storms start at 0.6, so stay under that.
		_hold = maxf(0.55 * weights.get("Nimbo", 0.0),
				maxf(0.4 * weights.get("Stratus", 0.0), 0.3 * weights.get("Stratocumulus", 0.0)))
	_push_now = true

## Used by DynamicWeather.set_weather(): keep quiet and only follow this weather.
func follow_state(state: DynamicWeatherState) -> void:
	hold_weather(state.Precipitation)
	_given_state = state
	_push_now = false

## Used by DynamicWeather.set_weather(): don't wait for the next update, and skip the fading.
func push_right_now() -> void:
	_temperature = _sample_temperature()
	_last_pushed = _sample_precipitation()
	_veil_timer = 0.0
	_update_veil(0.0, _last_pushed)
	_push_state()
	_push_now = false
	_time_since_push = 0.0
	# The big storm cloud is there already, or gone
	storm_cloud_strength = 0.0
	_storm_overhead = false
	_move_storm_cloud(0.0, _last_pushed)
	storm_cloud_strength = 1.0 if _storm_overhead else 0.0

func get_save_data() -> Dictionary:
	return {
		"seed": current_seed, "time": _noise_time, "temperature_time": _temperature_time,
		"hold": _hold, "hold_falling": _hold_falling, "held_clouds": _held_clouds.duplicate(),
		"follows_state": _given_state != null, "veil": _veil,
		"approach": _approach, "approach_time": _approach_time,
		"storm_known": _storm_known, "storm_is_big": _storm_is_big, "storm_overhead": _storm_overhead,
		"storm_strength": storm_cloud_strength, "storm_distance": storm_cloud_distance, "storm_speed": _storm_speed,
		"storm_seed_x": storm_cloud_seed.x, "storm_seed_y": storm_cloud_seed.y,
	}

## Used by DynamicWeather.load_save_data().
func load_save_data(data: Dictionary) -> void:
	current_seed = int(data.get("seed", current_seed))
	_noise.seed = current_seed
	_measure_noise()
	_clear_below = _find_clear_threshold(_season.clear_sky_chance if _season else clear_sky_chance)
	_noise_time = data.get("time", _noise_time)
	_temperature_time = data.get("temperature_time", _temperature_time)
	_hold = data.get("hold", -1.0)
	_hold_falling = data.get("hold_falling", "")
	_held_clouds = data.get("held_clouds", {}).duplicate()
	_given_state = _weather_manager.TargetState if _weather_manager and data.get("follows_state", false) else null
	_veil = data.get("veil", 0.0)
	_approach = data.get("approach", 0.0)
	_approach_time = data.get("approach_time", 1.0)
	_storm_known = data.get("storm_known", false)
	_storm_is_big = data.get("storm_is_big", false)
	_storm_overhead = data.get("storm_overhead", false)
	storm_cloud_strength = data.get("storm_strength", 0.0)
	storm_cloud_distance = data.get("storm_distance", 0.0)
	_storm_speed = data.get("storm_speed", 0.0)
	storm_cloud_seed = Vector2(data.get("storm_seed_x", 0.0), data.get("storm_seed_y", 0.0))
	_forecast_timer = 0.0
	_push_now = _given_state == null

func _sample_precipitation() -> float:
	return _hold if _hold >= 0.0 else _precipitation_at(_noise_time)

func _precipitation_at(time: float) -> float:
	var raw: float = (_noise.get_noise_1d(time) + 1.0) * 0.5
	# Everything under the threshold is a clear day. The values above it are spread
	# out again from 0, and from 0.6 (where storms begin) nothing changes.
	if raw <= _clear_below:
		raw = 0.0
	elif raw < 0.6:
		raw = remap(raw, _clear_below, 0.6, 0.0, 0.6)
	if _season:
		return raw * _season.max_precipitation
	return lerpf(min_precipitation, max_precipitation, raw)

## Let a storm roll in from the horizon. It breaks loose after this many seconds and
## stays until you call hold_weather(-1.0) or hold_weather() with something else.
func approach_storm(seconds: float = 25.0) -> void:
	hold_weather(0.3)
	_approach_time = maxf(seconds, 1.0)
	_approach = _approach_time
	storm_cloud_strength = 0.0
	_storm_overhead = false

func _follow_approach(delta: float) -> void:
	if _approach <= 0.0:
		return
	_approach -= delta
	# Fair at first, the first rain falls just before the storm arrives
	_hold = lerpf(0.3, 0.57, smoothstep(0.55, 0.95, 1.0 - _approach / _approach_time))
	if _approach <= 0.0:
		_hold = 1.0
		_push_now = true

# The weather follows a noise curve, so its future is already known: look ahead for
# the next storm, and bring its cloud over the horizon in time.
func _find_next_storm(warning: float) -> float:
	return _find_next(STORM_AT, warning)

# Seconds until the precipitation gets this high, INF if not within "warning" seconds.
func _find_next(level: float, warning: float) -> float:
	if _hold >= 0.0:
		return INF
	var speed: float = noise_speed * (_season.weather_speed * calendar_speed if _season else 1.0)
	for i in range(1, 41):
		var late: float = warning * i / 40.0
		if _precipitation_at(_noise_time + late * speed) >= level:
			# It happens somewhere in this last step. Close in on the exact moment, or the
			# answer would hop back and forth and the storm cloud with it.
			var early: float = warning * (i - 1) / 40.0
			for j in 12:
				var middle: float = (early + late) * 0.5
				if _precipitation_at(_noise_time + middle * speed) >= level:
					late = middle
				else:
					early = middle
			return late
	return INF

func _move_storm_cloud(delta: float, precipitation: float) -> void:
	var warning: float = storm_warning / calendar_speed
	var speed: float = STORM_HORIZON / warning
	if _approach > 0.0:
		_next_storm = _approach
		speed = STORM_HORIZON / _approach_time
	else:
		_next_storm -= delta
		_forecast_timer -= delta
		if _forecast_timer <= 0.0:
			_forecast_timer = 0.5
			_next_storm = _find_next_storm(warning)
			if _next_storm == INF or precipitation >= STORM_AT:
				_storm_known = false
			elif not _storm_known:
				_storm_known = true
				_storm_is_big = randf() < storm_cloud_chance

	# In freezing air there are no thunderstorms, just heavy snow
	var possible: bool = storm_clouds and _temperature > 2.0
	var visible: bool = false
	var wanted: float = 0.0       # how fast the cloud should move now, in metres per second
	if _held_clouds.get("Cumulonimbus", 0.0) > 0.0:
		if storm_cloud_strength <= 0.0:
			_new_storm_cloud()
		storm_cloud_distance = -12000.0
		_storm_speed = 0.0
		_storm_overhead = false
		visible = true
	elif possible and precipitation >= STORM_AT:
		if storm_cloud_strength <= 0.0 and _hold >= 0.0:
			_new_storm_cloud()
			storm_cloud_distance = 0.0
			_storm_speed = 0.0
			_storm_overhead = true
		elif storm_cloud_strength > 0.0:
			_storm_overhead = true
		# Slow down gently and stay overhead while it lasts
		wanted = clampf(-storm_cloud_distance * 0.7, 0.0, speed * 1.5)
		visible = _storm_overhead
	elif _storm_overhead:
		# The storm is over: its cloud moves on with the wind
		wanted = speed
		visible = storm_cloud_distance < STORM_HORIZON
		if storm_cloud_strength <= 0.0:
			_storm_overhead = false
	elif possible and _next_storm < warning * 1.05 and (_storm_is_big or _approach > 0.0):
		if storm_cloud_strength <= 0.0:
			_new_storm_cloud()
			storm_cloud_distance = -_next_storm * speed
			_storm_speed = speed
		# Just fast enough to arrive on time, even when the forecast changes. Never backwards.
		wanted = clampf(-storm_cloud_distance / maxf(_next_storm, 0.5), 0.0, speed * 1.5)
		visible = true
	else:
		wanted = _storm_speed         # called off: it drifts on while it dissolves
	# Heavy things don't change speed at once
	_storm_speed = lerpf(_storm_speed, wanted, 1.0 - exp(-delta * 1.2))
	storm_cloud_distance += _storm_speed * delta
	storm_cloud_strength = move_toward(storm_cloud_strength, 1.0 if visible else 0.0, delta * 0.25)

func _new_storm_cloud() -> void:
	storm_cloud_seed = Vector2(randf(), randf()) * 50000.0

# Noise values are not spread evenly, so measure which value gives the wanted share
func _find_clear_threshold(share: float) -> float:
	if share <= 0.0 or _samples.is_empty():
		return 0.0
	return minf(_samples[int(share * (_samples.size() - 1))], 0.59)

func _measure_noise() -> void:
	_samples.clear()
	for i in 4000:
		_samples.append((_noise.get_noise_1d(i * 0.37) + 1.0) * 0.5)
	_samples.sort()

# Cirrus comes and goes by itself: some clear days are pure blue, others have streaks
func _sample_cirrus(p: float) -> float:
	var raw: float = _noise.get_noise_1d(_noise_time * 1.7 + 9000.0) * 0.5 + 0.5
	return smoothstep(0.30, 0.72, raw) * clampf(1.0 - p * 1.8, 0.0, 1.0)

# The veil thickens while rain comes closer, and is gone once low clouds close in.
# A storm that sends its big cloud ahead doesn't need it.
func _update_veil(delta: float, precipitation: float) -> void:
	_veil_timer -= delta
	if _veil_timer > 0.0:
		return
	_veil_timer = 0.5
	_veil = 0.0
	if rain_warning <= 0.0 or (_storm_known and _storm_is_big and storm_clouds and _temperature > 2.0):
		return
	var warning: float = rain_warning / calendar_speed
	var rain_in: float = _find_next(0.5, warning)
	if rain_in < warning:
		_veil = 0.9 * smoothstep(0.0, 0.6, 1.0 - rain_in / warning) * (1.0 - smoothstep(0.38, 0.48, precipitation))

# 0 = flat stratus, 1 = lumpy stratocumulus. Changes slowly, so a grey spell keeps its look.
func _sample_lumpiness() -> float:
	var sky := get_node_or_null("../WorldEnvironment")
	if sky == null or not sky.has_method("has_volumetric_clouds") or not sky.has_volumetric_clouds():
		return 0.0      # the mesh clouds have no stratocumulus
	var chance: float = _season.stratocumulus_chance if _season else stratocumulus_chance
	if chance <= 0.0 or _samples.is_empty():
		return 0.0
	var edge: float = _samples[int((1.0 - chance) * (_samples.size() - 1))]
	var raw: float = (_noise.get_noise_1d(_noise_time * 0.6 + 3000.0) + 1.0) * 0.5
	return smoothstep(edge - 0.06, edge + 0.06, raw)

# Stronger the worse the weather gets, and some days are windier than others.
# 0 = still, 1 = storm.
func _sample_wind(p: float) -> float:
	var day: float = _noise.get_noise_1d(_noise_time * 0.8 + 7000.0)
	return clampf(lerpf(0.20, 0.85, p) + day * 0.35, 0.05, 1.0)

func _sample_temperature() -> float:
	if _given_state:
		return _given_state.Temperature
	# Asked for rain or snow? Then it has to be warm or cold enough for it.
	if _hold_falling == "rain":
		return maxf(_find_temperature(), 5.0)
	if _hold_falling == "snow":
		return minf(_find_temperature(), -3.0)
	return _find_temperature()

func _find_temperature() -> float:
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
	_reusable_state.CirrostratusWeight = _veil
	_last_pushed_veil = _veil
	_reusable_state.CumulusWeight     = clampf(1.0 - absf(p - 0.3) * 3.0, 0.0, 0.7) * smoothstep(0.0, 0.1, p)
	_reusable_state.AltocumulusWeight = clampf(1.0 - absf(p - 0.6) * 4.0, 0.0, 0.6)
	_reusable_state.StratusWeight     = clampf(1.0 - absf(p - 0.42) * 5.5, 0.0, 0.75)
	_reusable_state.NimboWeight       = clampf((p - 0.45) * 5.0, 0.0, 0.9)

	# On lumpy days stratocumulus takes the place of the stratus and most of the cumulus
	var lumpy: float = _sample_lumpiness() * clampf(1.4 - absf(p - 0.38) * 7.0, 0.0, 1.0)
	_reusable_state.StratocumulusWeight = 0.85 * lumpy
	_reusable_state.StratusWeight *= 1.0 - lumpy
	_reusable_state.CumulusWeight *= 1.0 - lumpy * 0.8

	if not _held_clouds.is_empty():
		for cloud in ["Cirrus", "Cirrostratus", "Altocumulus", "Cumulus", "Stratocumulus", "Stratus", "Nimbo"]:
			_reusable_state.set(cloud + "Weight", clampf(_held_clouds.get(cloud, 0.0), 0.0, 1.0))

	_reusable_state.Precipitation   = p
	_reusable_state.Temperature     = _temperature
	_last_pushed_temp = _temperature
	_reusable_state.LightMultiplier = lerpf(1.0, 0.3, p)
	_reusable_state.FogDensity      = lerpf(0.0, 0.5, p)
	_reusable_state.WindSpeed       = _sample_wind(p)
	_reusable_state.Humidity        = p
	_reusable_state.CloudCoverage   = maxf(
		_reusable_state.CirrusWeight,
		maxf(_reusable_state.CumulusWeight,
		maxf(_reusable_state.AltocumulusWeight,
		maxf(maxf(_reusable_state.StratusWeight, _reusable_state.StratocumulusWeight), _reusable_state.NimboWeight)))
	)

	if _weather_manager:
		_weather_manager.change_weather(_reusable_state)
	else:
		# fallback – only if DynamicWeather was not auto‑found
		get_parent().change_weather(_reusable_state)

# ── Auto‑find DynamicWeather (same method as ThunderController) ────────────────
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
