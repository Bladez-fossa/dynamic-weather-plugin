class_name ThunderController
extends Node

# ── Audio resources ──────────────────────────────────────────
## Every flash plays one of these: rumbles, for lightning far away.
@export var thunder_sounds: Array[AudioStream] = []
## Sharp cracks, for lightning closer than Close Distance. Left empty, the ones above are used.
@export var close_thunder_sounds: Array[AudioStream] = []
@export var close_distance: float = 1300.0
## The audio bus to play on, for example one with its own volume setting in your game.
@export var bus: StringName = &"Master"

# ── Timing & randomness ──────────────────────────────────────
@export var min_delay: float = 5.0
@export var max_delay: float = 20.0
@export var volume_min_db: float = -5.0
@export var volume_max_db: float = 0.0
@export var pitch_min: float = 0.9
@export var pitch_max: float = 1.1
@export_category("LIGHTNING")

# ── Lightning flash ──────────────────────────────────────────
@export var lightning_light: Light3D                # drag the DirectionalLight3D here
## How bright a close strike lights up the ground.
@export var flash_energy: float = 16.0
## Share of the flashes with a visible bolt. The rest stay hidden in the clouds.
@export_range(0.0, 1.0) var bolt_chance: float = 0.8
## Flicker like real lightning. Turn off for one soft flash, for players who are
## sensitive to flashing light.
@export var flicker: bool = true
## How far away lightning strikes, in metres.
@export var min_distance: float = 600.0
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
var _storm_active: bool = false
var _bolt: LightningBolt
var _peak_energy: float = 16.0
var _light_before: float = 1.0

func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_thunder_timeout)
	add_child(_timer)

	_bolt = LightningBolt.new()
	_bolt.name = "LightningBolt"
	_bolt.add_to_group("no_snow")
	add_child(_bolt)
	if lightning_light:
		_light_before = lightning_light.light_energy

	# Automatically find the WeatherManager anywhere in the scene
	var weather = _find_weather_manager()
	if weather:
		weather.StormStateChanged.connect(_on_storm_state_changed)
		print("✅ ThunderController auto‑connected to WeatherManager")
	else:
		push_warning("ThunderController: No node with 'StormStateChanged' signal found. " +
					 "Make sure a WeatherManager is present in the scene.")
	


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

# ── Signal from WeatherManager ───────────────────────────────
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
	var camera := get_viewport().get_camera_3d()
	var eye := camera.global_position if camera else Vector3.ZERO
	if where == Vector3.INF:
		where = _pick_place(camera, eye)
	var distance := Vector2(where.x - eye.x, where.z - eye.z).length()

	var lean := Vector2.from_angle(randf() * TAU) * randf_range(0.0, 350.0)
	var top := Vector3(where.x + lean.x, where.y + cloud_height, where.z + lean.y)
	_bolt.strike(top, where, randf() < bolt_chance, flicker)

	if lightning_light:
		# Light the ground from the side the bolt is on. Far ones are weaker.
		_peak_energy = flash_energy * clampf(remap(distance, 500.0, 3000.0, 1.0, 0.4), 0.3, 1.0)
		var source := where.lerp(top, 0.6)
		if source.distance_to(eye) > 1.0:
			var direction := (eye - source).normalized()
			lightning_light.look_at_from_position(lightning_light.global_position,
					lightning_light.global_position + direction,
					Vector3.UP if absf(direction.y) < 0.99 else Vector3.RIGHT)
	LightningStruck.emit(where, distance)
	_play_thunder(distance)


## How bright the flash is right now, 0 to 1. The sky uses this to light the clouds.
func get_flash() -> float:
	return clampf(_bolt.brightness, 0.0, 1.0) if _bolt else 0.0


## The direction of the strike as seen from the camera.
func get_flash_direction() -> Vector3:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _bolt == null:
		return Vector3.UP
	return (_bolt.ground_point + Vector3.UP * cloud_height - camera.global_position).normalized()


func _process(_delta: float) -> void:
	if lightning_light == null:
		return
	var flash := get_flash()
	lightning_light.visible = flash > 0.04
	lightning_light.light_energy = _peak_energy * flash if lightning_light.visible else _light_before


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
		await get_tree().create_timer(distance / 1000.0 * thunder_delay).timeout
		if not is_inside_tree():
			return
	var far := clampf(inverse_lerp(min_distance, max_distance, distance), 0.0, 1.0)
	# Every thunder gets its own player, so a new one doesn't cut off the last
	var player := AudioStreamPlayer.new()
	player.bus = bus
	player.stream = sounds.pick_random()
	player.volume_db = lerpf(volume_max_db, volume_min_db, far)
	player.pitch_scale = randf_range(pitch_min, pitch_max)
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()
