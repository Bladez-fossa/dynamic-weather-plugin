class_name SnowAccumulator
extends Node3D
## Snow that settles on the ground, builds up while it snows and melts afterwards.
##
## It is drawn on top of each object's own material, so nothing in your scene has
## to be prepared. Turn it off with "enabled", in the Inspector or while playing.
##
## Choosing what gets snow:
##   Cover Everything on   every mesh, except those in the group "no_snow"
##   Cover Everything off  only meshes in the group "snow_ground"
## Both groups also work on a parent: everything below it follows.

signal AccumulationChanged(amount: float)

## Turn snow on the ground on or off.
@export var enabled : bool = true:
	set(value):
		enabled = value
		if is_node_ready():
			_refresh()
## Cover every mesh in the scene, or only the ones in the group "snow_ground".
@export var cover_everything : bool = true:
	set(value):
		cover_everything = value
		if is_node_ready():
			_rescan()

@export_group("Speed")
## Seconds of heavy snow until the ground is completely white.
@export_range(1.0, 1800.0) var seconds_to_cover : float = 60.0
## Seconds until a full cover has melted at 5 °C. Warmer air and rain melt it faster.
@export_range(1.0, 1800.0) var seconds_to_melt : float = 90.0
## How many degrees warmer than the air the snow gets in full sunshine, so it can
## melt on a sunny day just below freezing. Clouds and night take it away. 0 = off.
@export_range(0.0, 20.0) var sun_warmth : float = 5.0
## Snow already on the ground when the game starts.
@export_range(0.0, 1.0) var start_amount : float = 0.0

@export_group("Look")
@export var snow_color : Color = Color(0.90, 0.93, 0.98)
## Steepest surface snow stays on: 0 = even walls, 1 = only flat ground.
@export_range(0.0, 1.0) var slope_limit : float = 0.55
## Size of the patches while the ground is half covered, in metres.
@export var patch_size : float = 14.0
@export_range(0.0, 1.0) var sparkle : float = 0.35

@export_group("Shelter")
## Keep the ground dry under roofs, bridges and trees. Needs colliders on them.
@export var respect_roofs : bool = true
## What counts as a roof.
@export_flags_3d_physics var roof_mask : int = 1

const GROUND_SHADER = preload("Shaders/snow_ground.gdshader")
const PATCH_NOISE = preload("Noise/cloud_coverage.res")
const CELLS := 64            # the shelter map is this many cells wide...
const CELL_SIZE := 0.75      # ...of this many metres each
const RAYS_PER_TICK := 48
const OPEN_SKY := -10000.0

## Snow on the ground right now: 0 = bare, 1 = fully covered.
var accumulation : float = 0.0

var _material : ShaderMaterial
var _covered : Array[GeometryInstance3D] = []
var _showing : bool = false
var _last_sent : float = -1.0
var _manual_intensity : float = -1.0
var _snow : Node
var _weather : Node
var _sun : Node
var _clouds : Node

var _heights := PackedFloat32Array()
var _queue : Array[Vector2i] = []
var _next_cell : int = 0
var _map_cell := Vector2i(999999, 999999)
var _map : ImageTexture
var _map_dirty : bool = false
var _ignored : Array[RID] = []


func _ready() -> void:
	_snow = get_node_or_null("../Snow")
	_weather = get_parent()
	_sun = get_node_or_null("../Sun")
	_clouds = get_node_or_null("../CloudOchestrator")
	accumulation = start_amount

	_material = ShaderMaterial.new()
	_material.shader = GROUND_SHADER
	# Draw before all other see-through things, or it would paint over falling snow
	_material.render_priority = -100
	_material.set_shader_parameter("patch_noise", PATCH_NOISE)
	_material.set_shader_parameter("shelter_cell", CELL_SIZE)
	_material.set_shader_parameter("shelter_cells", float(CELLS))

	_heights.resize(CELLS * CELLS)
	_heights.fill(OPEN_SKY)
	_map = ImageTexture.create_from_image(_map_image())
	_material.set_shader_parameter("shelter_map", _map)

	get_tree().node_added.connect(_on_node_added)
	_rescan.call_deferred()


func _exit_tree() -> void:
	_show_snow(false)


## Set the snow on the ground yourself, for example when loading a saved game.
func set_accumulation(amount: float) -> void:
	accumulation = clampf(amount, 0.0, 1.0)
	_refresh()


## Remove all snow from the ground at once.
func clear() -> void:
	set_accumulation(0.0)


## Use your own snowfall (0 to 1) instead of the weather's. -1 goes back to the weather.
func set_intensity(intensity: float) -> void:
	_manual_intensity = clampf(intensity, -1.0, 1.0)


func _process(delta: float) -> void:
	if not enabled:
		return

	var snowfall : float = _manual_intensity
	if snowfall < 0.0:
		snowfall = _snow.get_snowfall() if _snow and _snow.has_method("get_snowfall") else 0.0

	# Without weather information, assume it is mild whenever it isn't snowing
	var temperature : float = -5.0 if snowfall > 0.01 else 5.0
	var rain : float = 0.0
	if _weather and "CurrentState" in _weather and _weather.CurrentState:
		temperature = _weather.CurrentState.Temperature
		rain = _weather.CurrentState.RainIntensity
		if _sun and _sun.has_method("get_sun_strength"):
			temperature += sun_warmth * _sun.get_sun_strength() * (1.0 - _weather.CurrentState.get_cloud_shade())

	var change : float = snowfall / seconds_to_cover
	# Snow only melts above freezing. Rain washes it away.
	change -= clampf(temperature / 5.0, 0.0, 4.0) * (1.0 + rain * 2.0) / seconds_to_melt
	# In very short seasons everything happens faster, see the SeasonManager
	if _clouds and "calendar_speed" in _clouds:
		change *= _clouds.calendar_speed
	accumulation = clampf(accumulation + change * delta, 0.0, 1.0)
	_refresh()


func _physics_process(_delta: float) -> void:
	if _showing and respect_roofs:
		_update_shelter_map()


# ── Showing the snow ───────────────────────────────────────
func _refresh() -> void:
	# With no snow the overlay is removed completely, so it costs nothing
	_show_snow(enabled and accumulation > 0.001)
	if absf(accumulation - _last_sent) > 0.002 or (accumulation == 0.0 and _last_sent != 0.0):
		_last_sent = accumulation
		_material.set_shader_parameter("accumulation", accumulation)
		AccumulationChanged.emit(accumulation)


func _show_snow(on: bool) -> void:
	if on == _showing:
		return
	_showing = on
	if on:
		_material.set_shader_parameter("snow_color", snow_color)
		_material.set_shader_parameter("slope_limit", slope_limit)
		_material.set_shader_parameter("patch_size", patch_size)
		_material.set_shader_parameter("sparkle", sparkle)
		_material.set_shader_parameter("use_shelter_map", respect_roofs)
	for mesh in _covered:
		if is_instance_valid(mesh):
			_apply(mesh)


func _apply(mesh: GeometryInstance3D) -> void:
	if _showing and mesh.material_overlay == null:
		mesh.material_overlay = _material
	elif not _showing and mesh.material_overlay == _material:
		mesh.material_overlay = null


# ── Finding what to cover ──────────────────────────────────
func _rescan() -> void:
	for mesh in _covered:
		if is_instance_valid(mesh) and mesh.material_overlay == _material:
			mesh.material_overlay = null
	_covered.clear()
	_scan(get_tree().root)


func _scan(node: Node) -> void:
	if _wants_snow(node):
		_covered.append(node)
		_apply(node)
	for child in node.get_children():
		_scan(child)


func _on_node_added(node: Node) -> void:
	if node is GeometryInstance3D:
		# Wait until its groups and parents are in place
		_add_later.call_deferred(node.get_instance_id())


func _add_later(id: int) -> void:
	var node := instance_from_id(id) as Node
	if node and node.is_inside_tree() and _wants_snow(node) and not _covered.has(node):
		_covered.append(node)
		_apply(node)


func _wants_snow(node: Node) -> bool:
	if not (node is MeshInstance3D or node is CSGShape3D or node is MultiMeshInstance3D):
		return false
	if _in_group(node, "no_snow"):
		return false
	if _in_group(node, "snow_ground"):
		return true
	if not cover_everything:
		return false
	# Not on characters, and not on the weather's own fog, rain and cloud meshes
	var parent : Node = node.get_parent()
	while parent:
		if parent is CharacterBody3D or parent is GPUParticles3D or parent is BaseCloudController:
			return false
		parent = parent.get_parent()
	return true


func _in_group(node: Node, group: StringName) -> bool:
	while node:
		if node.is_in_group(group):
			return true
		node = node.get_parent()
	return false


# ── Shelter map ────────────────────────────────────────────
# Rays from above find the highest surface in every cell around the camera, a few
# at a time. Anything well below that surface is under a roof and stays dry.
func _update_shelter_map() -> void:
	var camera : Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var middle := Vector2i(floori(camera.global_position.x / CELL_SIZE), floori(camera.global_position.z / CELL_SIZE))
	# Follow the camera in steps of a few metres rather than for every cell
	if maxi(absi(middle.x - _map_cell.x), absi(middle.y - _map_cell.y)) >= 4:
		_move_map(middle)

	var top : float = camera.global_position.y + 60.0
	for i in RAYS_PER_TICK:
		var cell : Vector2i
		if not _queue.is_empty():
			cell = _queue.pop_back()             # new cells first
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
	_map_dirty = true
	_material.set_shader_parameter("shelter_centre", (Vector2(middle) + Vector2(0.5, 0.5)) * CELL_SIZE)


func _cast(from: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 200.0, roof_mask, _ignored)
	var hit : Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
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
