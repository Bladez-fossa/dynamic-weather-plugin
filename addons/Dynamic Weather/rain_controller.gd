extends Node
## The sound of rain. Thunder is separate: see the ThunderController.

# ── Audio resources ──────────────────────────────────────────
## The sound of drizzle and light rain.
@export var light_rain_sound: AudioStream
## The sound of heavy rain.
@export var heavy_rain_sound: AudioStream
## How fast one fades into the other. Higher = faster.
@export var crossfade_speed: float = 2.0

## Overall loudness of the rain.
@export_range(-40.0, 12.0) var volume_db: float = 0.0
## How much softer and duller it sounds indoors: 0 = no difference. Walls and roofs need
## colliders. Which layers count is set on the SnowAccumulator node: Roof Mask.
@export_range(0.0, 1.0) var indoor_muffle : float = 1.0
## The audio bus to play on, for example one with its own volume setting in your game.
@export var bus: StringName = &"Master"

# ── Internals ────────────────────────────────────────────────
var _player_light: AudioStreamPlayer
var _player_heavy: AudioStreamPlayer
var _shelter: DynamicWeatherShelter
var _indoor_sound: DynamicWeatherIndoorSound
var _rain_intensity: float = 0.0
var _drizzle_blend: float = 0.0

func _ready() -> void:
	_shelter = DynamicWeatherShelter.find_for(self)
	_indoor_sound = DynamicWeatherIndoorSound.new(&"Weather Rain", bus)
	# Two players for seamless cross‑fading
	_player_light = AudioStreamPlayer.new()
	_player_light.bus = &"Weather Rain"
	_player_light.stream = light_rain_sound
	_player_light.volume_db = -80.0   # silent
	add_child(_player_light)

	_player_heavy = AudioStreamPlayer.new()
	_player_heavy.bus = &"Weather Rain"
	_player_heavy.stream = heavy_rain_sound
	_player_heavy.volume_db = -80.0
	add_child(_player_heavy)

	# They only play while it rains, see _process
	_make_loop(light_rain_sound)
	_make_loop(heavy_rain_sound)

	# Automatically find DynamicWeather and connect to its WeatherUpdated signal
	var weather = _find_weather_manager()
	if weather and weather.has_signal("WeatherUpdated"):
		weather.WeatherUpdated.connect(_on_weather_updated)
	else:
		push_warning("RainAudioController: WeatherUpdated signal not found. Rain sounds won't update.")

# ── Recursive search (same as ThunderController) ──────────────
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

# ── Weather callback ─────────────────────────────────────────
func _on_weather_updated(state) -> void:
	_rain_intensity = state.RainIntensity
	_drizzle_blend = state.DrizzleBlend

func _process(delta: float) -> void:
	# The same mix as the drops you see: fine drops in any rain, big ones on top
	var light_amp := clampf(_rain_intensity * 3.0, 0.0, 1.0) * maxf(_drizzle_blend, 0.3)
	var heavy_amp := _rain_intensity * (1.0 - _drizzle_blend)
	if _player_light.playing or _player_heavy.playing:
		_indoor_sound.update(bus, _shelter.get_indoors(), indoor_muffle, 700.0, 6.0, delta)
	_update_player(_player_light, light_amp, delta)
	_update_player(_player_heavy, heavy_amp, delta)

func _update_player(player: AudioStreamPlayer, loudness: float, delta: float) -> void:
	if player.stream == null:
		return
	if loudness > 0.01 and not player.playing:
		# Start somewhere random, so it isn't the same rain every time
		player.play(randf() * player.stream.get_length() * 0.9)
	var target := linear_to_db(maxf(loudness, 0.001)) + volume_db
	player.volume_db = lerpf(player.volume_db, target, minf(crossfade_speed * delta, 1.0))
	if loudness <= 0.01 and player.playing and player.volume_db < volume_db - 50.0:
		player.stop()

# Make a sound repeat for as long as it rains, whatever its import settings say
func _make_loop(sound: AudioStream) -> void:
	if sound is AudioStreamOggVorbis or sound is AudioStreamMP3:
		sound.loop = true
	elif sound is AudioStreamWAV and sound.loop_mode == AudioStreamWAV.LOOP_DISABLED:
		sound.loop_end = int(sound.get_length() * sound.mix_rate)
		sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
