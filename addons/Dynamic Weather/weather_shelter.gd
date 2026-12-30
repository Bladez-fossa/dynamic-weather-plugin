class_name DynamicWeatherShelter
extends Node
## Knows what lies under a roof, so rain and snow stay outside.
##
## Rays from above find the highest surface in every cell around the camera, a few at a
## time. Anything well below that surface is sheltered. Roofs need a collider to count.
## The rain, the falling snow and the snow on the ground share this one map. It only
## works while one of them needs it.

const CELLS := 64            # the map is this many cells wide...
const CELL_SIZE := 0.75      # ...of this many metres each
const RAYS_PER_TICK := 48
const HURRY_RAYS := 192      # while there are cells it knows nothing about yet
const OPEN_SKY := -10000.0

## What counts as a roof.
var roof_mask : int = 1

var _heights := PackedFloat32Array()
var _queue : Array[Vector2i] = []
var _next_cell : int = 0
var _map_cell := Vector2i(999999, 999999)
var _map : ImageTexture
var _map_dirty : bool = false
var _ignored : Array[RID] = []
var _materials : Array[ShaderMaterial] = []
var _needed_until : int = -1


## The map that everything below this weather node shares. Makes it the first time.
static func find_for(node: Node) -> DynamicWeatherShelter:
	var weather : Node = node.get_parent()
	if weather.has_meta(&"weather_shelter"):
		return weather.get_meta(&"weather_shelter")
	var shelter := DynamicWeatherShelter.new()
	shelter.name = "WeatherShelter"
	# The parent is still busy adding its own children while the scene starts
	weather.add_child.call_deferred(shelter)
	weather.set_meta(&"weather_shelter", shelter)
	return shelter


func _init() -> void:
	_heights.resize(CELLS * CELLS)
	_heights.fill(OPEN_SKY)
	_map = ImageTexture.create_from_image(_map_image())


## Give this material the map. Its shader needs the "shelter_" uniforms.
func add_material(material: ShaderMaterial) -> void:
	_materials.append(material)
	material.set_shader_parameter("shelter_map", _map)
	material.set_shader_parameter("shelter_cell", CELL_SIZE)
	material.set_shader_parameter("shelter_cells", float(CELLS))
	material.set_shader_parameter("shelter_centre", _centre())


## Call this every frame while you need the map. Otherwise it rests.
func keep_up_to_date() -> void:
	_needed_until = Engine.get_physics_frames() + 30


# ── Indoors or outdoors ─────────────────────────────────────
# Rays go from the camera to all parts of the sky. The fewer get out, the more we are
# indoors. A window or an open door lets a few through, a porch or a tree many.
const EARS := 24
const EAR_RANGE := 60.0

var _ear_directions := PackedVector3Array()
var _ear_blocked := PackedByteArray()
var _next_ear : int = 0
var _listening_until : int = -1
var _last_ear_position := Vector3.INF

## How much the camera is indoors: 0 = under the open sky, 1 = in a closed room.
## Only up to date while you keep calling it every frame.
func get_indoors() -> float:
	_listening_until = Engine.get_physics_frames() + 30
	if _ear_blocked.is_empty() or _last_ear_position == Vector3.INF:
		return 0.0
	var open : float = 1.0 - _ear_blocked.count(1) / float(EARS)
	# The last rays go almost straight up. Without a roof, high walls alone don't count.
	var roof : float = _ear_blocked.slice(-3).count(1) / 3.0
	return (1.0 - smoothstep(0.05, 0.35, open)) * roof

func _listen() -> void:
	var camera : Camera3D = get_viewport().get_camera_3d()
	if camera == null or Engine.get_physics_frames() > _listening_until:
		_last_ear_position = Vector3.INF
		return
	if _ear_directions.is_empty():
		_ear_blocked.resize(EARS)
		for i in EARS:      # evenly spread over the upper half of a ball
			var height : float = lerpf(0.06, 1.0, (i + 0.5) / EARS)
			var around : float = i * 2.39996
			_ear_directions.append(Vector3(cos(around) * sqrt(1.0 - height * height), height, sin(around) * sqrt(1.0 - height * height)))
	var from : Vector3 = camera.global_position
	# Two rays at a time will do, but after a jump look everywhere at once
	var jumped : bool = _last_ear_position == Vector3.INF or from.distance_to(_last_ear_position) > 3.0
	_last_ear_position = from
	for i in (EARS if jumped else 2):
		_ear_blocked[_next_ear] = int(_is_blocked(from, from + _ear_directions[_next_ear] * EAR_RANGE))
		_next_ear = (_next_ear + 1) % EARS

func _is_blocked(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, roof_mask, _ignored)
	var hit : Dictionary = get_viewport().find_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and (hit.collider is CharacterBody3D or hit.collider is RigidBody3D):
		if not _ignored.has(hit.rid):
			_ignored.append(hit.rid)
			return _is_blocked(from, to)
		return false
	return not hit.is_empty()


func _physics_process(_delta: float) -> void:
	_listen()
	if Engine.get_physics_frames() > _needed_until:
		return
	var camera : Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var middle := Vector2i(floori(camera.global_position.x / CELL_SIZE), floori(camera.global_position.z / CELL_SIZE))
	# Follow the camera in steps of a few metres rather than for every cell
	if maxi(absi(middle.x - _map_cell.x), absi(middle.y - _map_cell.y)) >= 4:
		_move_map(middle)

	var top : float = camera.global_position.y + 60.0
	for i in (RAYS_PER_TICK if _queue.is_empty() else HURRY_RAYS):
		var cell : Vector2i
		if not _queue.is_empty():
			cell = _queue.pop_back()             # new cells first, the nearest ones before all
		else:
			cell = _map_cell + Vector2i(_next_cell % CELLS, _next_cell / CELLS) - Vector2i(CELLS / 2, CELLS / 2)
			_next_cell = (_next_cell + 1) % (CELLS * CELLS)
		var height : float = _cast(Vector3((cell.x + 0.5) * CELL_SIZE, top, (cell.y + 0.5) * CELL_SIZE))
		var index : int = _index(cell)
		if absf(_heights[index] - height) > 0.02:
			_heights[index] = height
			_map_dirty = true

	if _map_dirty and Engine.get_physics_frames() % 6 == 0:
		_map_dirty = false
		_map.update(_map_image())


func _move_map(middle: Vector2i) -> void:
	var half := Vector2i(CELLS / 2, CELLS / 2)
	var old := Rect2i(_map_cell - half, Vector2i(CELLS, CELLS))
	var now := Rect2i(middle - half, Vector2i(CELLS, CELLS))
	_map_cell = middle
	_queue = _queue.filter(func(cell: Vector2i) -> bool: return now.has_point(cell))
	for y in range(now.position.y, now.end.y):
		for x in range(now.position.x, now.end.x):
			var cell := Vector2i(x, y)
			if not old.has_point(cell):
				_heights[_index(cell)] = OPEN_SKY
				_queue.append(cell)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - middle).length_squared() > (b - middle).length_squared())
	_map_dirty = true
	for material in _materials:
		material.set_shader_parameter("shelter_centre", _centre())


func _centre() -> Vector2:
	return (Vector2(_map_cell) + Vector2(0.5, 0.5)) * CELL_SIZE


func _cast(from: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 200.0, roof_mask, _ignored)
	var hit : Dictionary = get_viewport().find_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return OPEN_SKY
	# Characters and loose objects move about, so they don't count as roofs
	if hit.collider is CharacterBody3D or hit.collider is RigidBody3D:
		if not _ignored.has(hit.rid):
			_ignored.append(hit.rid)
			return _cast(from)
		return OPEN_SKY
	return hit.position.y


func _index(cell: Vector2i) -> int:
	return posmod(cell.x, CELLS) + CELLS * posmod(cell.y, CELLS)


func _map_image() -> Image:
	return Image.create_from_data(CELLS, CELLS, false, Image.FORMAT_RF, _heights.to_byte_array())
