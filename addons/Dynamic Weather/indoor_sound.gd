class_name DynamicWeatherIndoorSound
extends RefCounted
## Makes a sound softer and duller indoors. It gives the sound an audio bus of its own
## with a filter on it, which passes everything on to the bus you chose.

const OPEN_CUTOFF := 20000.0     # nothing is filtered out

var _name : StringName
var _filter : AudioEffectLowPassFilter
var _indoors : float = 0.0       # slowly follows the real value


func _init(bus_name: StringName, send_to: StringName) -> void:
	_name = bus_name
	_find_bus(send_to)


## Call this every frame. indoors: 0 = outside, 1 = inside. muffle: how strong it is, 0 to 1.
func update(send_to: StringName, indoors: float, muffle: float, cutoff: float, quieter_db: float, delta: float) -> void:
	_indoors = lerpf(_indoors, indoors, 1.0 - exp(-delta * 4.0))
	var amount := _indoors * muffle
	var index := _find_bus(send_to)
	# We hear pitch in octaves, so go down in equal steps of those
	_filter.cutoff_hz = OPEN_CUTOFF * pow(cutoff / OPEN_CUTOFF, amount)
	AudioServer.set_bus_effect_enabled(index, 0, amount > 0.01)
	AudioServer.set_bus_volume_db(index, -quieter_db * amount)


# Your game may load another bus layout at any time. Then make the bus again.
func _find_bus(send_to: StringName) -> int:
	var index := AudioServer.get_bus_index(_name)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, _name)
	if AudioServer.get_bus_effect_count(index) == 0:
		AudioServer.add_bus_effect(index, AudioEffectLowPassFilter.new())
	_filter = AudioServer.get_bus_effect(index, 0) as AudioEffectLowPassFilter
	if AudioServer.get_bus_index(send_to) > index:
		# A bus can only pass its sound on to one before it
		AudioServer.move_bus(index, AudioServer.bus_count)
		index = AudioServer.get_bus_index(_name)
	if AudioServer.get_bus_send(index) != send_to:
		AudioServer.set_bus_send(index, send_to)
	return index
