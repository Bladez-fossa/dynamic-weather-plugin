class_name DynamicWeatherSeason
extends Resource
## The weather of one season. The four in the "Seasons" folder are ready to use.
## Edit them, or make your own: New Resource > DynamicWeatherSeason, then add it to the
## list on the SeasonManager node. A year can have any number of seasons.

## The name you use in set_season_by_name().
@export var season_name : String = "Season"

## How long the sun is up, in hours. Longer days also bring a higher sun.
## See Latitude on the SeasonManager node.
@export_range(7.0, 17.0, 0.5) var daylight_hours : float = 12.0

@export_group("Temperature")
## Coldest moment of a normal night, in °C.
@export var night_temperature : float = 5.0
## Warmest moment of a normal sunny day, in °C.
@export var day_temperature : float = 15.0
## How much warmer or colder some days are than normal, in °C.
@export_range(0.0, 15.0) var temperature_variation : float = 3.0

@export_group("Weather")
## Share of the time with a sunny, almost cloudless sky.
@export_range(0.0, 0.8) var clear_sky_chance : float = 0.25
## How often grey days have stratocumulus, lumpy rolls with gaps between them,
## instead of a flat grey sky.
@export_range(0.0, 1.0) var stratocumulus_chance : float = 0.35
## Heaviest weather that can happen: about 0.45 = clouds only, 0.6 = steady rain, 1 = storms.
@export_range(0.0, 1.0) var max_precipitation : float = 1.0
## How quickly the weather changes: 2 = twice as fast as normal.
@export_range(0.1, 5.0) var weather_speed : float = 1.0


## A mix of this season and another one: 0 = this one, 1 = the other.
func blend(other: DynamicWeatherSeason, amount: float) -> DynamicWeatherSeason:
	var mix := DynamicWeatherSeason.new()
	mix.season_name = season_name if amount < 0.5 else other.season_name
	mix.daylight_hours = lerpf(daylight_hours, other.daylight_hours, amount)
	mix.night_temperature = lerpf(night_temperature, other.night_temperature, amount)
	mix.day_temperature = lerpf(day_temperature, other.day_temperature, amount)
	mix.temperature_variation = lerpf(temperature_variation, other.temperature_variation, amount)
	mix.clear_sky_chance = lerpf(clear_sky_chance, other.clear_sky_chance, amount)
	mix.stratocumulus_chance = lerpf(stratocumulus_chance, other.stratocumulus_chance, amount)
	mix.max_precipitation = lerpf(max_precipitation, other.max_precipitation, amount)
	mix.weather_speed = lerpf(weather_speed, other.weather_speed, amount)
	return mix
