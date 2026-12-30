extends Node
## Keeps the date and gives every season its own weather and temperature.
## Off by default: the weather then works exactly as it does without seasons.

## The next season has begun. "season" is its place in the list, starting at 0.
signal SeasonChanged(season: int, season_name: String)
## It is past midnight. "day" is the day of the season, starting at 1.
signal DayPassed(day: int)

## Turn seasons on or off, in the Inspector or while playing.
@export var enabled : bool = false:
	set(value):
		if value == enabled:
			return
		enabled = value
		if is_node_ready():
			_apply(true)
## The seasons of a year, in order. Click one to change its weather.
## Left empty, it uses the four from the "Seasons" folder.
@export var seasons : Array[DynamicWeatherSeason] = []
## Length of one season, in in-game days. The Sun node sets how long a day is.
@export_range(1, 365) var days_per_season : int = 7
## The last days of a season slowly turn into the next one.
@export_range(0.0, 60.0) var transition_days : float = 2.0
## The season the game starts in: 0 is the first one in the list.
@export var start_season : int = 0
## How far the world is from the equator, in degrees. It decides how high the sun
## climbs: 10 = tropical, high all year, 40 = mild, 60 = far north, always low.
## Close to the equator the days stay about 12 hours long, as they do on Earth.
## Below 0 is the southern half, where the sun crosses the other side of the sky.
@export_range(-66.0, 66.0) var latitude : float = 40.0

## Which season it is now: its place in the list.
var current_season : int = 0
## Whole days since this season began: 0 on the first day.
var day_of_season : int = 0
## Years that have passed.
var year : int = 0
## Temperature right now in °C: season, time of day and clouds together.
var temperature : float = 15.0

# A season shorter than this many seconds gets faster weather, or a short winter
# could be over before it had a chance to snow
const SHORTEST_SEASON := 600.0

var _sun : Node
var _weather : Node
var _clouds : Node
var _noise := FastNoiseLite.new()
var _last_time : float = 0.5


func _ready() -> void:
	_weather = get_parent()
	_sun = get_node_or_null("../Sun")
	_clouds = get_node_or_null("../CloudOrchestrator")
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.seed = _clouds.current_seed if _clouds and "current_seed" in _clouds else 7
	_noise.frequency = 0.45      # warm and cold spells last a day or two
	if seasons.is_empty():
		var folder : String = get_script().resource_path.get_base_dir()
		for file in ["spring", "summer", "autumn", "winter"]:
			seasons.append(load(folder.path_join("Seasons/%s.tres" % file)))
	if not seasons.is_empty():
		current_season = posmod(start_season, seasons.size())
	_last_time = get_time_of_day()
	# Wait until the DynamicWeather has set its own starting weather
	_apply.call_deferred(true)


func _process(_delta: float) -> void:
	if not enabled or seasons.is_empty():
		return
	var time := get_time_of_day()
	if time < _last_time - 0.5:       # the clock went from 24:00 to 0:00
		_next_day()
	_last_time = time
	_apply(false)


## Jump to a season. It starts on its first day, with its own weather right away.
func set_season(season: int) -> void:
	if seasons.is_empty():
		return
	var before := current_season
	current_season = posmod(season, seasons.size())
	day_of_season = 0
	if enabled:
		_apply(true)
	if current_season != before:
		SeasonChanged.emit(current_season, get_season_name())


## Jump to a season by its name, for example "Winter".
func set_season_by_name(season_name: String) -> void:
	for i in seasons.size():
		if seasons[i] and seasons[i].season_name.nocasecmp_to(season_name) == 0:
			set_season(i)
			return
	push_warning("SeasonManager: there is no season called " + season_name)


func get_season_name() -> String:
	if seasons.is_empty() or seasons[current_season] == null:
		return ""
	return seasons[current_season].season_name


## The time on the clock: 0 = midnight, 0.5 = noon.
func get_time_of_day() -> float:
	return _sun.time_of_day if _sun and "time_of_day" in _sun else 0.5


## Change the clock without changing the date.
func set_time_of_day(time: float) -> void:
	if _sun and "time_of_day" in _sun:
		_sun.time_of_day = fposmod(time, 1.0)
		_last_time = _sun.time_of_day


## The weather of today, including the slow change into the next season.
func get_today() -> DynamicWeatherSeason:
	var now := seasons[current_season]
	var next := seasons[(current_season + 1) % seasons.size()]
	var blend_days := minf(transition_days, days_per_season)
	var days_left := days_per_season - (day_of_season + get_time_of_day())
	if now == null or next == null or blend_days <= 0.0 or days_left >= blend_days:
		return now
	return now.blend(next, smoothstep(0.0, 1.0, 1.0 - days_left / blend_days))


func get_save_data() -> Dictionary:
	return {"enabled": enabled, "season": current_season, "day": day_of_season, "year": year}


## Used by DynamicWeather.load_save_data(). The clock is part of the Sun.
func load_save_data(data: Dictionary) -> void:
	var before := current_season
	if not seasons.is_empty():
		current_season = posmod(int(data.get("season", 0)), seasons.size())
	day_of_season = clampi(int(data.get("day", 0)), 0, days_per_season - 1)
	year = int(data.get("year", 0))
	_noise.seed = _clouds.current_seed if _clouds and "current_seed" in _clouds else 7
	# The clock may have jumped back, but that is not a new day
	_last_time = get_time_of_day()
	enabled = data.get("enabled", enabled)
	_apply(true)
	if current_season != before:
		SeasonChanged.emit(current_season, get_season_name())


func _next_day() -> void:
	day_of_season += 1
	var changed := day_of_season >= days_per_season
	if changed:
		day_of_season = 0
		current_season += 1
		if current_season >= seasons.size():
			current_season = 0
			year += 1
	DayPassed.emit(day_of_season + 1)
	if changed:
		SeasonChanged.emit(current_season, get_season_name())


func _apply(right_now: bool) -> void:
	if _clouds == null or not _clouds.has_method("set_season"):
		return
	var today : DynamicWeatherSeason = get_today() if enabled and not seasons.is_empty() else null
	if today:
		temperature = _find_temperature(today)
	if _sun and _sun.has_method("set_path"):
		if today:
			_sun.set_path(latitude, today.daylight_hours)
		else:
			_sun.set_path(0.0, 12.0)
	if today and "calendar_speed" in _clouds and _sun and "day_length" in _sun:
		_clouds.calendar_speed = clampf(SHORTEST_SEASON / maxf(days_per_season * _sun.day_length, 1.0), 1.0, 30.0)
	elif "calendar_speed" in _clouds:
		_clouds.calendar_speed = 1.0
	_clouds.set_season(today, temperature, right_now)


func _find_temperature(today: DynamicWeatherSeason) -> float:
	var time := get_time_of_day()
	# Where it is always day, it also stays as warm as by day
	var sky_time : float = _sun.get_temperature_time() if _sun and _sun.has_method("get_temperature_time") else time
	var middle := (today.day_temperature + today.night_temperature) * 0.5
	var swing := (today.day_temperature - today.night_temperature) * 0.5
	# Clouds keep the sun out by day and the warmth in at night
	if _weather and "CurrentState" in _weather and _weather.CurrentState:
		swing *= 1.0 - 0.6 * _weather.CurrentState.get_cloud_shade()
	# Warmest in the early afternoon, coldest before sunrise
	var result := middle + swing * cos((sky_time - 0.6) * TAU)
	var date : float = (year * seasons.size() + current_season) * days_per_season + day_of_season + time
	return result + _noise.get_noise_1d(date) * today.temperature_variation
