class_name DynamicWeatherState
extends Resource

# Property names stay in PascalCase on purpose: the .tres files, the cloud
# shaders' controllers and the orchestrator all read them by these exact names.

@export var Humidity: float = 0.0
@export var CloudCoverage: float = 0.0
@export var Precipitation: float = 0.0
## How hard the wind blows: 0 = still, 1 = storm. Moves the clouds, rain and snow.
@export_range(0.0, 1.0) var WindSpeed: float = 0.0
## Air temperature in °C. Decides whether precipitation falls as rain or snow.
@export var Temperature: float = 15.0
@export var FogDensity: float = 0.0
@export var LightMultiplier: float = 1.0

@export var CirrusWeight: float = 0.0
@export var CirrostratusWeight: float = 0.0
@export var AltocumulusWeight: float = 0.0
@export var CumulusWeight: float = 0.0
@export var StratusWeight: float = 0.0
@export var StratocumulusWeight: float = 0.0
@export var NimboWeight: float = 0.0

@export var RainIntensity: float = 0.0
@export var DrizzleBlend: float = 0.0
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
