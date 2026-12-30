extends GPUParticles3D
## Rain, from light drizzle to a storm.
##
## Built from four parts, blended by the weather:
##   this node     big fast drops (heavy rain)
##   drizzle       fine, slow drops that drift in the air
##   curtain       rain in the distance: a thin veil in drizzle, heavy sheets in storms
##   splashes      where drops hit the ground, roofs or anything else with a collider

@export_category("Rain Appearance")
## Colour of heavy rain.
@export var rain_color_heavy : Color = Color(0.72, 0.82, 0.95)
## Colour of light rain.
@export var rain_color_light : Color = Color(0.88, 0.92, 0.98)
## How visible heavy rain is.
@export_range(0.0, 1.0) var opacity_heavy : float = 0.6
## How visible light rain is.
@export_range(0.0, 1.0) var opacity_light : float = 0.55

@export_category("Rain Amount")
## Drops in the air in the heaviest rain.
@export_range(100, 10000) var max_amount : int = 9000
## Drops in the air in the thickest drizzle.
@export_range(100, 10000) var light_rain_amount : int = 6000

@export_category("Wind")
## How far storm wind pushes the rain over, in degrees. Gusts vary around this.
@export_range(0.0, 60.0) var storm_slant : float = 16.0

@export_category("Roofs")
## Keep the rain out from under roofs, bridges and trees. Needs colliders on them.
## What counts as a roof is set on the SnowAccumulator node: Roof Mask.
@export var stop_at_roofs : bool = true

@export_category("Splashes")
## Splashes per second in the heaviest rain. 0 turns them off.
@export_range(0, 1000) var splash_rate : int = 600
## What rain can land on.
@export_flags_3d_physics var splash_mask : int = 1

const FADE_SPEED := 0.6
const AREA := 12.0               # rain falls this far around the camera, in metres
const HEIGHT := 9.0              # and starts this far above it
const SPLASH_RADIUS := 11.0
const SPLASH_COUNT := 256
const HEAVY_SPEED := Vector2(17.0, 22.0)   # slowest and fastest drops, metres per second
const DRIZZLE_SPEED := Vector2(3.5, 5.5)

const CURTAIN_SHADER = preload("Shaders/rain_curtain.gdshader")
const SPLASH_SHADER = preload("Shaders/rain_splash.gdshader")

var player: Node3D = null
var streak_material: ShaderMaterial = null

# What the weather asked for, and where we are on the way there
var _target_intensity: float = 0.0
var _target_drizzle: float = 0.0
var _intensity: float = 0.0
var _drizzle_blend: float = 0.0

var _drizzle: GPUParticles3D
var _drizzle_material: ShaderMaterial
var _curtain: MeshInstance3D
var _curtain_material: ShaderMaterial
var _splashes: MultiMeshInstance3D
var _splash_material: ShaderMaterial
var _splash_index: int = 0
var _splash_debt: float = 0.0
var _ground_depth: float = 2.0   # how far the ground is below the camera

var _shelter: DynamicWeatherShelter
var _weather: Node
var _sun: Node
var _lightning: Node3D
var _sky: Node
var _time: float = 0.0
var _fall: float = 0.0


func _ready() -> void:
	player = _find_player()
	_weather = get_parent()
	_sun = get_node_or_null("../Sun")
	_lightning = get_node_or_null("../Lightning")
	_sky = get_node_or_null("../WorldEnvironment")

	var mesh: Mesh = get_draw_pass_mesh(0)
	streak_material = mesh.surface_get_material(0) as ShaderMaterial if mesh else null
	if streak_material == null:
		push_error("Rain: the draw pass needs a mesh with a ShaderMaterial!")
		set_process(false)
		set_physics_process(false)
		return

	_setup_drops(self, streak_material, max_amount, HEAVY_SPEED, Vector2(0.013, 0.70))

	_drizzle_material = streak_material.duplicate()
	_drizzle = GPUParticles3D.new()
	_drizzle.name = "Drizzle"
	add_child(_drizzle)
	_setup_drops(_drizzle, _drizzle_material, light_rain_amount, DRIZZLE_SPEED, Vector2(0.008, 0.15))
	var drift := _drizzle.process_material as ParticleProcessMaterial
	drift.spread = 10.0   # fine drops wander in the air instead of falling straight

	_shelter = DynamicWeatherShelter.find_for(self)
	_shelter.add_material(streak_material)
	_shelter.add_material(_drizzle_material)
	_create_curtain()
	_create_splashes()


## Called by DynamicWeather. intensity: 0 = dry, 1 = pouring. drizzle_blend: 1 = all drizzle.
func set_precipitation(intensity: float, drizzle_blend: float = 0.0) -> void:
	_target_intensity = clampf(intensity, 0.0, 1.0)
	_target_drizzle = clampf(drizzle_blend, 0.0, 1.0)


## Used by DynamicWeather when the weather has to be there right away.
func settle() -> void:
	_intensity = _target_intensity
	_drizzle_blend = _target_drizzle


func _process(delta: float) -> void:
	_time += delta
	_intensity = move_toward(_intensity, _target_intensity, delta * FADE_SPEED)
	_drizzle_blend = move_toward(_drizzle_blend, _target_drizzle, delta * FADE_SPEED)

	var heavy: float = _intensity * (1.0 - _drizzle_blend)
	# Drizzle falls from thin cloud, so it shows even when the intensity is low.
	# A little of it is mixed into heavy rain as fine spray.
	var light: float = clampf(_intensity * 3.0, 0.0, 1.0) * maxf(_drizzle_blend, 0.3)
	_set_flow(self, heavy)
	_set_flow(_drizzle, light)
	var storm: float = smoothstep(0.25, 0.85, heavy)
	var veil: float = storm * 0.42 + light * 0.10
	_curtain.visible = veil > 0.01

	var camera: Camera3D = get_viewport().get_camera_3d()
	var centre: Node3D = camera if camera else player
	if centre == null or _intensity < 0.001:
		return

	# Keep the rain around the camera, mostly in front of it where it can be seen
	var ahead: Vector3 = -centre.global_basis.z
	ahead.y = 0.0
	global_position = centre.global_position + ahead.normalized() * AREA * 0.45 + Vector3(0, HEIGHT, 0)
	_curtain.global_position = centre.global_position

	if stop_at_roofs:
		_shelter.keep_up_to_date()
	streak_material.set_shader_parameter("use_shelter_map", stop_at_roofs)
	_drizzle_material.set_shader_parameter("use_shelter_map", stop_at_roofs)

	# Wind comes in gusts, stronger in storms
	var gust: float = 0.75 + 0.35 * sin(_time * 0.7) + 0.2 * sin(_time * 1.9 + 1.3)
	var angle: float = deg_to_rad(_sky.cloud_wind_angle if _sky and "cloud_wind_angle" in _sky else 45.0)
	var strength: float = _weather.CurrentState.WindSpeed if _weather and "CurrentState" in _weather and _weather.CurrentState else 0.9
	var wind := Vector3(cos(angle), 0.0, sin(angle)) * tan(deg_to_rad(storm_slant)) * gust * lerpf(0.25, 1.1, strength)
	_aim(self, wind * lerpf(0.25, 1.0, storm))
	_aim(_drizzle, wind * lerpf(0.9, 1.6, storm))

	# Rain has no colour of its own: it picks up the light around it
	var daylight: float = _sun.get_base_energy() if _sun and _sun.has_method("get_base_energy") else 1.0
	var moon: Node = get_node_or_null("../Moon")
	var moonlight: float = moon.get_moonlight() if moon and moon.has_method("get_moonlight") else 0.0
	var light_level: float = lerpf(0.07 + 0.12 * moonlight, lerpf(1.0, 0.72, storm), daylight)
	if _lightning and _lightning.visible:
		light_level = 1.6
	var color: Color = rain_color_heavy.lerp(rain_color_light, _drizzle_blend)
	_light(streak_material, rain_color_heavy, light_level)
	_light(_drizzle_material, rain_color_light, light_level)
	streak_material.set_shader_parameter("drop_opacity", opacity_heavy)
	_drizzle_material.set_shader_parameter("drop_opacity", opacity_light)

	_fall += delta
	if _curtain.visible:
		_light(_curtain_material, color, light_level)
		_curtain_material.set_shader_parameter("fall", _fall)
		_curtain_material.set_shader_parameter("strength", veil)
		# Lean the distant rain exactly like the drops nearby
		_curtain_material.set_shader_parameter("rain_axis", (Vector3.UP - wind * lerpf(0.25, 1.0, storm)).normalized())
		_curtain_material.set_shader_parameter("ground_depth", _ground_depth)
	_light(_splash_material, color, light_level)
	_splash_material.set_shader_parameter("now", _time)


func _physics_process(delta: float) -> void:
	if splash_rate == 0 or _intensity < 0.02:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return

	# Drop a few invisible rays around the camera, and splash wherever they land.
	# This way rain also lands on roofs, rocks and slopes.
	var heavy: float = _intensity * (1.0 - _drizzle_blend)
	_splash_debt = minf(_splash_debt + splash_rate * lerpf(0.06 * _intensity, 1.0, heavy) * delta, 12.0)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var middle: Vector3 = camera.global_position - camera.global_basis.z * SPLASH_RADIUS * 0.6
	while _splash_debt >= 1.0:
		_splash_debt -= 1.0
		var offset: Vector2 = Vector2.from_angle(randf() * TAU) * sqrt(randf()) * SPLASH_RADIUS
		var from := Vector3(middle.x + offset.x, camera.global_position.y + 15.0, middle.z + offset.y)
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 45.0, splash_mask)
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty() or hit.normal.y < 0.3:
			continue
		_ground_depth = lerpf(_ground_depth, clampf(camera.global_position.y - hit.position.y, 0.5, 20.0), 0.02)
		var size: float = randf_range(0.16, 0.30) * lerpf(0.5, 1.0, heavy)
		var multimesh: MultiMesh = _splashes.multimesh
		multimesh.set_instance_transform(_splash_index, Transform3D(Basis.from_scale(Vector3.ONE * size), hit.position))
		multimesh.set_instance_custom_data(_splash_index, Color(_time + randf() * delta, randf(), 0, 0))
		_splash_index = (_splash_index + 1) % SPLASH_COUNT


# ── Setup ──────────────────────────────────────────────────
func _setup_drops(particles: GPUParticles3D, material: ShaderMaterial, count: int, speed: Vector2, size: Vector2) -> void:
	var quad := QuadMesh.new()
	quad.size = size
	quad.material = material
	particles.draw_pass_1 = quad

	var falling := ParticleProcessMaterial.new()
	falling.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	falling.emission_box_extents = Vector3(AREA, 1.5, AREA)
	falling.direction = Vector3.DOWN
	falling.spread = 1.5
	# Real drops stop accelerating long before they reach the ground
	falling.gravity = Vector3.ZERO
	falling.initial_velocity_min = speed.x
	falling.initial_velocity_max = speed.y
	particles.process_material = falling

	particles.local_coords = false
	particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	particles.randomness = 1.0
	# Long enough for the slowest drop to fall past the camera and reach the ground
	particles.lifetime = (HEIGHT + 5.0) / speed.x
	particles.fixed_fps = 0
	particles.interpolate = false
	# The amount never changes again: resizing restarts every drop.
	# amount_ratio is used for lighter or heavier rain instead.
	particles.amount = count
	particles.amount_ratio = 0.0
	particles.emitting = false


func _create_curtain() -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 20.0
	cylinder.bottom_radius = 20.0
	cylinder.height = 34.0
	cylinder.cap_top = false
	cylinder.cap_bottom = false
	cylinder.radial_segments = 24
	cylinder.rings = 1
	_curtain_material = ShaderMaterial.new()
	_curtain_material.shader = CURTAIN_SHADER
	cylinder.material = _curtain_material
	_curtain = MeshInstance3D.new()
	_curtain.name = "RainCurtain"
	_curtain.mesh = cylinder
	_curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_curtain.visible = false
	add_child(_curtain)


func _create_splashes() -> void:
	var quad := QuadMesh.new()
	_splash_material = ShaderMaterial.new()
	_splash_material.shader = SPLASH_SHADER
	quad.material = _splash_material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = SPLASH_COUNT
	for i in SPLASH_COUNT:
		multimesh.set_instance_custom_data(i, Color(-100, 0, 0, 0))
	_splashes = MultiMeshInstance3D.new()
	_splashes.name = "Splashes"
	_splashes.multimesh = multimesh
	_splashes.top_level = true   # splashes stay where they land
	_splashes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_splashes.custom_aabb = AABB(Vector3(-1e4, -1e4, -1e4), Vector3(2e4, 2e4, 2e4))
	add_child(_splashes)


# ── Small helpers ──────────────────────────────────────────
func _set_flow(particles: GPUParticles3D, flow: float) -> void:
	particles.amount_ratio = clampf(flow, 0.0, 1.0)
	var on: bool = flow > 0.005
	if particles.emitting != on:
		particles.emitting = on


func _aim(particles: GPUParticles3D, wind: Vector3) -> void:
	(particles.process_material as ParticleProcessMaterial).direction = (Vector3.DOWN + wind).normalized()


func _light(material: ShaderMaterial, color: Color, level: float) -> void:
	material.set_shader_parameter("rain_color", color)
	material.set_shader_parameter("light_level", level)


func _find_player() -> Node3D:
	var found = _find_node_by_name(get_tree().root, "player")
	if found and found is Node3D:
		return found as Node3D
	return null


func _find_node_by_name(parent: Node, target: String) -> Node:
	for child in parent.get_children():
		if child.name.to_lower() == target.to_lower():
			return child
		var deeper = _find_node_by_name(child, target)
		if deeper:
			return deeper
	return null
