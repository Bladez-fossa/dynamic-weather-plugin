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
## Colour of the snow on the ground.
@export var snow_color : Color = Color(0.90, 0.93, 0.98)
## Steepest surface snow stays on: 0 = even walls, 1 = only flat ground.
@export_range(0.0, 1.0) var slope_limit : float = 0.55
## Size of the patches while the ground is half covered, in metres.
@export var patch_size : float = 14.0
## How much the snow glitters in the sun. 0 = not.
@export_range(0.0, 1.0) var sparkle : float = 0.35

@export_group("Shelter")
## Keep the ground dry under roofs, bridges and trees. Needs colliders on them.
@export var respect_roofs : bool = true
## What counts as a roof, for the ground and for falling rain and snow.
@export_flags_3d_physics var roof_mask : int = 1

const GROUND_SHADER = preload("Shaders/snow_ground.gdshader")
const PATCH_NOISE = preload("Noise/cloud_coverage.res")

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

var _shelter : DynamicWeatherShelter


func _ready() -> void:
	_snow = get_node_or_null("../Snow")
	_weather = get_parent()
	_sun = get_node_or_null("../Sun")
	_clouds = get_node_or_null("../CloudOrchestrator")
	accumulation = start_amount

	_material = ShaderMaterial.new()
	_material.shader = GROUND_SHADER
	# Draw before all other see-through things, or it would paint over falling snow
	_material.render_priority = -100
	_material.set_shader_parameter("patch_noise", PATCH_NOISE)
	_shelter = DynamicWeatherShelter.find_for(self)
	_shelter.roof_mask = roof_mask
	_shelter.add_material(_material)

	get_tree().node_added.connect(_on_node_added)
	_rescan.call_deferred()


func _exit_tree() -> void:
	_show_snow(false)


func get_save_data() -> Dictionary:
	return {"accumulation": accumulation}


## Used by DynamicWeather.load_save_data().
func load_save_data(data: Dictionary) -> void:
	set_accumulation(data.get("accumulation", 0.0))


## Set the snow on the ground yourself.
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
		_shelter.keep_up_to_date()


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
		if parent is CharacterBody3D or parent is GPUParticles3D or parent is DynamicWeatherCloudBase:
			return false
		parent = parent.get_parent()
	return true


func _in_group(node: Node, group: StringName) -> bool:
	while node:
		if node.is_in_group(group):
			return true
		node = node.get_parent()
	return false
