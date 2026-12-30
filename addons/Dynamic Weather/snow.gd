extends GPUParticles3D
## Falling snow, from a few drifting flakes to a blizzard.
##
## This node only makes the flakes in the air. Snow lying on the ground is made
## by the SnowAccumulator node, which can be switched off separately.

@export_category("Snow Appearance")
## Colour of the flakes.
@export var snow_base_color : Color = Color(0.92, 0.96, 1.0, 1.0)
## 0 = crisp flakes, 1 = soft blobs.
@export_range(0.0, 1.0) var flake_softness : float = 0.45
## How much of the six-armed star shape shows on flakes close to the camera.
@export_range(0.0, 1.0) var flake_arm_blend : float = 0.5
## Size of the smallest and largest flakes, in metres.
@export var flake_size : Vector2 = Vector2(0.02, 0.055)

@export_category("Snow Amount")
## Flakes in the air in the heaviest snow.
@export_range(100, 20000) var max_amount : int = 7000

@export_category("Wind")
## Sideways speed of the flakes in the heaviest snow, in metres per second.
@export_range(0.0, 20.0) var blizzard_wind : float = 5.0

@export_category("Roofs")
## Keep the flakes out from under roofs, bridges and trees. Needs colliders on them.
## What counts as a roof is set on the SnowAccumulator node: Roof Mask.
@export var stop_at_roofs : bool = true

const FADE_SPEED := 0.35
const AREA := Vector3(9.0, 6.0, 9.0)   # snow fills this box around the camera, in metres
const VEIL_SHADER = preload("Shaders/snow_veil.gdshader")

var player: Node3D = null
var flake_material: ShaderMaterial = null

var _current_coverage: float = 0.0
var _target_coverage: float = 0.0
var _wind: float = 0.0
var _time: float = 0.0
var _drift := Vector2.ZERO
var _ground_depth: float = 2.0   # how far the ground is below the camera

var _shelter: DynamicWeatherShelter
var _veil: MeshInstance3D
var _veil_material: ShaderMaterial
var _sun: Node
var _moon: Node
var _lightning: Node3D
var _sky: Node


func _ready() -> void:
	player = _find_player()
	_sun = get_node_or_null("../Sun")
	_moon = get_node_or_null("../Moon")
	_lightning = get_node_or_null("../Lightning")
	_sky = get_node_or_null("../WorldEnvironment")

	var mesh: Mesh = get_draw_pass_mesh(0)
	flake_material = mesh.surface_get_material(0) as ShaderMaterial if mesh else null
	if flake_material == null:
		push_error("Snow: the draw pass needs a mesh with a ShaderMaterial!")
		set_process(false)
		return
	flake_material.set_shader_parameter("softness", flake_softness)
	flake_material.set_shader_parameter("arm_blend", flake_arm_blend)

	_shelter = DynamicWeatherShelter.find_for(self)
	_shelter.add_material(flake_material)
	_setup_flakes()
	_create_veil()


## Called by DynamicWeather. coverage: 0 = no snow, 1 = blizzard.
func set_snow(coverage: float, wind_strength: float = 0.0) -> void:
	_target_coverage = clampf(coverage, 0.0, 1.0)
	_wind = clampf(wind_strength, 0.0, 1.0)


## Used by DynamicWeather when the weather has to be there right away.
func settle() -> void:
	_current_coverage = _target_coverage


## How hard it is snowing right now, from 0 to 1.
func get_snowfall() -> float:
	return _current_coverage


func _process(delta: float) -> void:
	_time += delta
	_current_coverage = move_toward(_current_coverage, _target_coverage, delta * FADE_SPEED)

	# Light snow should still look like snow, so the amount rises quickly at first
	amount_ratio = pow(_current_coverage, 0.7)
	var snowing: bool = _current_coverage > 0.01
	if emitting != snowing:
		emitting = snowing
	_veil.visible = _current_coverage > 0.02
	if not snowing:
		return

	var camera: Camera3D = get_viewport().get_camera_3d()
	var centre: Node3D = camera if camera else player
	if centre == null:
		return
	var ahead: Vector3 = -centre.global_basis.z
	ahead.y = 0.0
	global_position = centre.global_position + ahead.normalized() * AREA.z * 0.5 + Vector3(0.0, 1.5, 0.0)

	if stop_at_roofs:
		_shelter.keep_up_to_date()
	flake_material.set_shader_parameter("use_shelter_map", stop_at_roofs)

	# Heavier snow is blown along faster, in slow gusts
	var angle: float = deg_to_rad(_sky.cloud_wind_angle if _sky and "cloud_wind_angle" in _sky else 45.0)
	var gust: float = 0.7 + 0.35 * sin(_time * 0.45) + 0.2 * sin(_time * 1.3 + 2.0)
	var speed: float = blizzard_wind * _current_coverage * _current_coverage * gust * lerpf(0.35, 1.1, _wind)
	var wind := Vector3(cos(angle), 0.0, sin(angle)) * speed
	var velocity: Vector3 = wind + Vector3.DOWN * 1.5
	var falling := process_material as ParticleProcessMaterial
	falling.direction = velocity.normalized()
	falling.initial_velocity_min = velocity.length() * 0.75
	falling.initial_velocity_max = velocity.length() * 1.25

	# Snow has no light of its own: dim at night, brighter under the moon or in a flash
	var daylight: float = _sun.get_base_energy() if _sun and _sun.has_method("get_base_energy") else 1.0
	var moonlight: float = _moon.get_moonlight() if _moon and _moon.has_method("get_moonlight") else 0.0
	var light_level: float = lerpf(0.09 + 0.20 * moonlight, 0.95, daylight)
	if _lightning and _lightning.visible:
		light_level = 1.4
	flake_material.set_shader_parameter("snow_color", snow_base_color)
	flake_material.set_shader_parameter("light_level", light_level)

	_veil.global_position = centre.global_position
	_drift += Vector2(wind.dot(centre.global_basis.x), 1.5) * delta
	_veil_material.set_shader_parameter("snow_color", snow_base_color)
	_veil_material.set_shader_parameter("light_level", light_level)
	_veil_material.set_shader_parameter("strength", _current_coverage)
	_veil_material.set_shader_parameter("drift", _drift)
	_veil_material.set_shader_parameter("ground_depth", _ground_depth)


func _physics_process(_delta: float) -> void:
	# Now and then, check how high the camera is above the ground
	if _current_coverage < 0.01 or Engine.get_physics_frames() % 6 != 0:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var from: Vector3 = camera.global_position - camera.global_basis.z * 3.0
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 60.0)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	var depth: float = 40.0 if hit.is_empty() else clampf(camera.global_position.y - hit.position.y, 0.5, 40.0)
	_ground_depth = lerpf(_ground_depth, depth, 0.2)


# ── Setup ──────────────────────────────────────────────────
func _setup_flakes() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = flake_material
	draw_pass_1 = quad

	var falling := ParticleProcessMaterial.new()
	falling.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	falling.emission_box_extents = AREA
	falling.direction = Vector3.DOWN
	falling.spread = 14.0
	falling.gravity = Vector3.ZERO
	falling.scale_min = flake_size.x
	falling.scale_max = flake_size.y
	falling.initial_velocity_min = 1.1
	falling.initial_velocity_max = 1.9
	# Flakes wander through the air instead of falling straight
	falling.turbulence_enabled = true
	falling.turbulence_noise_scale = 3.0
	falling.turbulence_noise_strength = 1.2
	falling.turbulence_influence_min = 0.03
	falling.turbulence_influence_max = 0.09
	process_material = falling

	local_coords = false
	transform_align = GPUParticles3D.TRANSFORM_ALIGN_DISABLED
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	randomness = 1.0
	lifetime = 5.0
	# Never resize or fast-forward while running: both make the game stutter.
	# amount_ratio is used for lighter or heavier snow instead.
	preprocess = 0.0
	amount = max_amount
	amount_ratio = 0.0
	emitting = false


func _create_veil() -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 22.0
	cylinder.bottom_radius = 22.0
	cylinder.height = 44.0
	cylinder.cap_top = false
	cylinder.cap_bottom = false
	cylinder.radial_segments = 24
	cylinder.rings = 1
	_veil_material = ShaderMaterial.new()
	_veil_material.shader = VEIL_SHADER
	cylinder.material = _veil_material
	_veil = MeshInstance3D.new()
	_veil.name = "SnowVeil"
	_veil.mesh = cylinder
	_veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_veil.visible = false
	add_child(_veil)


# ── Auto‑find helpers ─────────────────────────────────────────
func _find_player() -> Node3D:
	var found = _find_node_by_name(get_tree().root, "player")
	return found as Node3D if found is Node3D else null

func _find_node_by_name(parent: Node, target: String) -> Node:
	for child in parent.get_children():
		if child.name.to_lower() == target.to_lower():
			return child
		var deeper = _find_node_by_name(child, target)
		if deeper:
			return deeper
	return null
