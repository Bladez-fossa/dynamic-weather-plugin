extends Node

# ── Audio resources ──────────────────────────────────────────
## Every flash plays one of these: rumbles, for lightning far away.
@export var thunder_sounds: Array[AudioStream] = []
## Sharp cracks, for lightning closer than Close Distance. Left empty, the ones above are used.
@export var close_thunder_sounds: Array[AudioStream] = []
## Lightning closer than this uses the close sounds, in metres.
@export var close_distance: float = 1300.0
## The audio bus to play on, for example one with its own volume setting in your game.
@export var bus: StringName = &"Master"

## How much softer and duller it sounds indoors: 0 = no difference. Walls and roofs need
## colliders. Which layers count is set on the SnowAccumulator node: Roof Mask.
@export_range(0.0, 1.0) var indoor_muffle : float = 1.0

# ── Timing & randomness ──────────────────────────────────────
## Shortest time between two flashes in a storm, in seconds.
@export var min_delay: float = 5.0
## Longest time between two flashes in a storm, in seconds.
@export var max_delay: float = 20.0
## Loudness of the quietest thunder, in decibels.
@export var volume_min_db: float = -5.0
## Loudness of the loudest thunder, in decibels.
@export var volume_max_db: float = 0.0
## Lowest pitch. Every clap differs a little, so the same sound does not get boring.
@export var pitch_min: float = 0.9
## Highest pitch.
@export var pitch_max: float = 1.1
@export_category("LIGHTNING")

# ── Lightning flash ──────────────────────────────────────────
## The light that flashes. Set for you.
@export var lightning_light: Light3D
## How bright a close strike lights up the ground.
@export var flash_energy: float = 16.0
## Share of the flashes with a visible bolt. The rest stay hidden in the clouds.
@export_range(0.0, 1.0) var bolt_chance: float = 0.8
## Flicker like real lightning. Turn off for one soft flash, for players who are
## sensitive to flashing light.
@export var flicker: bool = true
## The closest lightning strikes, in metres.
@export var min_distance: float = 600.0
## The furthest lightning strikes, in metres.
@export var max_distance: float = 2800.0
## Chance that it strikes somewhere in front of the camera, so players get to see it.
@export_range(0.0, 1.0) var in_view_chance: float = 0.7
## Height of the storm clouds the bolt comes out of, in metres.
@export var cloud_height: float = 1050.0
## How long the thunder takes to arrive, in seconds for every kilometre. Real sound
## takes 3. Less makes it easier to hear which flash it belongs to. 0 = at once.
@export_range(0.0, 3.0) var thunder_delay: float = 1.0

## A flash has started. "where" is the place it hit.
signal LightningStruck(where: Vector3, distance: float)

# ── Internals ────────────────────────────────────────────────
var _timer: Timer
var _shelter: DynamicWeatherShelter
var _indoor_sound: DynamicWeatherIndoorSound
var _audible_for: float = 0.0     # seconds the last thunder can still be heard
var _storm_active: bool = false
var _bolt: DynamicWeatherBolt
var _far_timer: float = 4.0
var _reach: float = 1.0          # how much of the flash gets here, less when far away
var _in_storm_cloud: bool = false
var _flash_height: float = 1050.0
var _peak_energy: float = 16.0
var _light_before: float = 1.0

func _ready() -> void:
	_shelter = DynamicWeatherShelter.find_for(self)
	_indoor_sound = DynamicWeatherIndoorSound.new(&"Weather Thunder", bus)
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_thunder_timeout)
	add_child(_timer)

	_bolt = DynamicWeatherBolt.new()
	_bolt.name = "DynamicWeatherBolt"
	_bolt.add_to_group("no_snow")
	add_child(_bolt)
	if lightning_light:
		_light_before = lightning_light.light_energy

	# Automatically find the DynamicWeather anywhere in the scene
	var weather = _find_weather_manager()
	if weather:
		weather.StormStateChanged.connect(_on_storm_state_changed)
	else:
		push_warning("ThunderController: No node with 'StormStateChanged' signal found. " +
					 "Make sure a DynamicWeather is present in the scene.")
	


# ── Recursive search for the storm signal ────────────────────
func _find_weather_manager() -> Node:
	for child in get_tree().root.get_children():
		var found = _search_node(child)
		if found:
			return found
			
	return null

func _search_node(node: Node) -> Node:
	if node.has_signal("StormStateChanged"):
		return node
	for child in node.get_children():
		var found = _search_node(child)
		if found:
			return found
	return null

# ── Signal from DynamicWeather ───────────────────────────────
func _on_storm_state_changed(active: bool) -> void:
	_storm_active = active
	if active:
		# The first one comes quickly, because a short storm could end before it
		_timer.start(randf_range(0.5, 3.0))
	else:
		# The last thunder may roll on, but no new lightning strikes
		_timer.stop()

# ── Thunder loop ─────────────────────────────────────────────
func _schedule_next_thunder() -> void:
	var delay = randf_range(min_delay, max_delay)
	_timer.start(delay)

func _on_thunder_timeout() -> void:
	if not _storm_active:
		return
	strike()
	_schedule_next_thunder()


## Make lightning strike right now, in any weather. Leave "where" out for a random place.
func strike(where: Vector3 = Vector3.INF) -> void:
	_in_storm_cloud = false
	_flash_height = cloud_height
	_flash(where)


# Lightning in a storm that is still far away, or already leaving
func _strike_in_storm_cloud(spot: Vector3) -> void:
	_in_storm_cloud = true
	_flash_height = 3500.0
	var offset := Vector2.from_angle(randf() * TAU) * randf_range(0.0, 2200.0)
	_flash(Vector3(spot.x + offset.x, spot.y, spot.z + offset.y))


func _flash(where: Vector3) -> void:
	var camera := get_viewport().get_camera_3d()
	var eye := camera.global_position if camera else Vector3.ZERO
	if where == Vector3.INF:
		where = _pick_place(camera, eye)
	var distance := Vector2(where.x - eye.x, where.z - eye.z).length()

	var lean := Vector2.from_angle(randf() * TAU) * randf_range(0.0, 350.0)
	var top := Vector3(where.x + lean.x, where.y + cloud_height, where.z + lean.y)
	_reach = remap(minf(distance, 3000.0), 500.0, 3000.0, 1.0, 0.4)
	if distance > 3000.0:
		_reach = 0.4 * exp((3000.0 - distance) / 3500.0)
	_reach = clampf(_reach, 0.0, 1.0)
	_bolt.strike(top, where, randf() < bolt_chance, flicker)

	if lightning_light:
		# Light the ground from the side the bolt is on. Far ones are weaker.
		_peak_energy = flash_energy
		var source := where.lerp(top, 0.6)
		if source.distance_to(eye) > 1.0:
			var direction := (eye - source).normalized()
			lightning_light.look_at_from_position(lightning_light.global_position,
					lightning_light.global_position + direction,
					Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT)
	_audible_for = 40.0
	LightningStruck.emit(where, distance)
	_play_thunder(distance)


## How bright the flash is right now, 0 to 1. The sky uses this to light the clouds.
func get_flash() -> float:
	return clampf(_bolt.brightness, 0.0, 1.0) * _reach if _bolt else 0.0


## The same for a flash inside the big storm cloud, which you see from any distance.
func get_storm_cloud_flash() -> float:
	return clampf(_bolt.brightness, 0.0, 1.0) if _bolt and _in_storm_cloud else 0.0


## The direction of the strike as seen from the camera.
func get_flash_direction() -> Vector3:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _bolt == null:
		return Vector3.UP
	return (_bolt.ground_point + Vector3.UP * _flash_height - camera.global_position).normalized()


func _process(delta: float) -> void:
	_watch_storm_cloud(delta)
	_audible_for -= delta
	if _storm_active or _audible_for > 0.0:
		# Deep rumbling goes through walls more easily than the hiss of rain
		_indoor_sound.update(bus, _shelter.get_indoors(), indoor_muffle, 500.0, 5.0, delta)
	if lightning_light == null:
		return
	var flash := get_flash()
	lightning_light.visible = flash > 0.04
	lightning_light.light_energy = _peak_energy * flash if lightning_light.visible else _light_before


func _watch_storm_cloud(delta: float) -> void:
	if _storm_active:
		return
	var sky := get_node_or_null("../WorldEnvironment")
	var camera := get_viewport().get_camera_3d()
	if sky == null or camera == null or not sky.has_method("get_storm_position"):
		return
	var spot : Vector3 = sky.get_storm_position()
	if spot == Vector3.INF:
		return
	spot.y = camera.global_position.y - 5.0
	var distance := spot.distance_to(camera.global_position)
	_far_timer -= delta
	if _far_timer <= 0.0 and distance > 3000.0 and distance < 22000.0:
		_far_timer = randf_range(2.0, 7.0)
		_strike_in_storm_cloud(spot)


func _pick_place(camera: Camera3D, eye: Vector3) -> Vector3:
	var angle := randf() * TAU
	if camera and randf() < in_view_chance:
		var look := -camera.global_basis.z
		angle = atan2(look.z, look.x) + deg_to_rad(randf_range(-38.0, 38.0))
	var place := eye + Vector3(cos(angle), 0.0, sin(angle)) * randf_range(min_distance, max_distance)
	# Hit the ground if there is any, or else end just below eye level
	place.y = eye.y - 10.0
	var from := Vector3(place.x, eye.y + cloud_height * 0.9, place.z)
	var query := PhysicsRayQueryParameters3D.create(from, place + Vector3.DOWN * 1000.0)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query) if camera else {}
	return hit.position if hit else place


func _play_thunder(distance: float) -> void:
	var sounds := thunder_sounds
	if distance < close_distance and not close_thunder_sounds.is_empty():
		sounds = close_thunder_sounds
	if sounds.is_empty():
		return
	if thunder_delay > 0.0:
		await get_tree().create_timer(minf(distance / 1000.0 * thunder_delay, 6.0)).timeout
		if not is_inside_tree():
			return
	var far := clampf(inverse_lerp(min_distance, max_distance, distance), 0.0, 1.0)
	# Every thunder gets its own player, so a new one doesn't cut off the last
	var player := AudioStreamPlayer.new()
	player.bus = &"Weather Thunder"
	player.stream = sounds.pick_random()
	player.volume_db = lerpf(volume_max_db, volume_min_db, far)
	# Storms on the horizon are only a soft rumble
	player.volume_db -= clampf((distance - max_distance) / 1000.0, 0.0, 14.0)
	player.pitch_scale = randf_range(pitch_min, pitch_max)
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()
