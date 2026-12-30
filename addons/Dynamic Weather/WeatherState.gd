class_name DynamicWeatherState
extends Resource

# Property names stay in PascalCase on purpose: the .tres files, the cloud
# shaders' controllers and the orchestrator all read them by these exact names.

## Not used by the weather itself. Free for your own game.
@export var Humidity: float = 0.0
## How much of the sky is covered, from 0 to 1. For your own game to read: the clouds follow the weights below.
@export var CloudCoverage: float = 0.0
## How bad the weather is: 0 = calm, 1 = storm. Darkens the clouds, and decides together with NimboWeight whether there is thunder.
@export var Precipitation: float = 0.0
## How hard the wind blows: 0 = still, 1 = storm. Moves the clouds, rain and snow.
@export_range(0.0, 1.0) var WindSpeed: float = 0.0
## Air temperature in °C. Decides whether precipitation falls as rain or snow.
@export var Temperature: float = 15.0
## Haze in the sky, from 0 to 1.
@export var FogDensity: float = 0.0
## Brightness of the sky and the light: 1 = normal, 0.3 = a dark storm.
@export var LightMultiplier: float = 1.0

## Thin streaks high up, from 0 to 1.
@export var CirrusWeight: float = 0.0
## A thin white veil with a halo around the sun, from 0 to 1.
@export var CirrostratusWeight: float = 0.0
## Rows of small puffs, from 0 to 1.
@export var AltocumulusWeight: float = 0.0
## Puffy heaps, from 0 to 1.
@export var CumulusWeight: float = 0.0
## A flat grey sheet, from 0 to 1. Without nimbostratus it brings drizzle.
@export var StratusWeight: float = 0.0
## Lumpy grey rolls with gaps, from 0 to 1.
@export var StratocumulusWeight: float = 0.0
## Thick rain clouds, from 0 to 1. They bring the rain or snow.
@export var NimboWeight: float = 0.0

## Worked out from NimboWeight and Temperature. Read it, setting it does nothing.
@export var RainIntensity: float = 0.0
## Worked out from StratusWeight and NimboWeight. Read it, setting it does nothing.
@export var DrizzleBlend: float = 0.0
## Worked out from NimboWeight and Temperature. Read it, setting it does nothing.
@export var SnowIntensity: float = 0.0


## All values as plain numbers, for a saved game.
func to_dictionary() -> Dictionary:
	var values := {}
	for property in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.type == TYPE_FLOAT:
			values[property.name] = get(property.name)
	return values


## The other way around. Values that are missing keep their default.
static func from_dictionary(values: Dictionary) -> DynamicWeatherState:
	var state := DynamicWeatherState.new()
	for key in values:
		if key in state and state.get(key) is float:
			state.set(key, float(values[key]))
	return state


## How much the clouds block the sun: 0 = open sky, 1 = completely grey.
func get_cloud_shade() -> float:
	return clampf(maxf(maxf(NimboWeight, maxf(StratusWeight, StratocumulusWeight * 0.7)), maxf(maxf(AltocumulusWeight * 0.6, CumulusWeight * 0.4), CirrostratusWeight * 0.3)), 0.0, 1.0)
