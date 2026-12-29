class_name DynamicWeatherBolt
extends MeshInstance3D
## One lightning bolt. Every strike builds a new random path with new branches, so
## no two look the same. The ThunderController makes this node and calls strike().

const SHADER = preload("Shaders/lightning_bolt.gdshader")

## Brightness right now: 0 = dark, about 1 = the peak of a flash.
var brightness : float = 0.0
## Where the last bolt hit the ground.
var ground_point : Vector3 = Vector3.ZERO

var _core : ShaderMaterial
var _halo : ShaderMaterial
var _time : float = 99.0
var _pulses : Array[Vector2] = []     # x = when, y = how bright
var _grow_time : float = 0.08
var _with_bolt : bool = true

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _uvs := PackedVector2Array()
var _uv2s := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _top : float


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 300.0
	_core = _make_material(1.0, 1.0, 1.2)
	_halo = _make_material(16.0, 3.0, 7.0)
	_core.set_shader_parameter("bolt_color", Color(0.86, 0.92, 1.0))
	_halo.set_shader_parameter("bolt_color", Color(0.45, 0.58, 1.0))
	hide()


## Strike from the cloud at "from" to the ground at "to". Without "visible_bolt"
## only the clouds light up. Without "flicker" there is one soft flash.
func strike(from: Vector3, to: Vector3, visible_bolt: bool = true, flicker: bool = true) -> void:
	ground_point = to
	_with_bolt = visible_bolt
	_time = 0.0
	_grow_time = randf_range(0.05, 0.10) if visible_bolt else 0.0
	_pulses = [Vector2(_grow_time, 1.0)]
	if flicker:
		# Real lightning often runs down the same path two to five times
		var when := _grow_time
		for i in randi_range(1, 4):
			when += randf_range(0.05, 0.14)
			_pulses.append(Vector2(when, randf_range(0.35, 0.95)))
	if visible_bolt:
		_build(from, to)
	visible = visible_bolt


func is_striking() -> bool:
	return _time < _pulses[-1].x + 0.6 if not _pulses.is_empty() else false


func _process(delta: float) -> void:
	if not is_striking():
		brightness = 0.0
		hide()
		return
	# Never skip the first flash, even when the game stutters
	_time += minf(delta, 0.04)

	var flash := 0.0
	var channel := 0.0      # the bolt itself keeps glowing a little longer
	for pulse in _pulses:
		if _time >= pulse.x:
			flash += pulse.y * exp((pulse.x - _time) / 0.06)
			channel += pulse.y * exp((pulse.x - _time) / 0.09)
	brightness = minf(flash, 1.2)
	if not _with_bolt:
		return

	# First a faint streak feels its way down, then the whole path lights up at once
	var growing := _time < _grow_time
	var reach := _time / _grow_time if growing else 1.1
	var first := exp((_grow_time - _time) / 0.10)      # branches only light up fully once
	var branches := 0.35 if growing else channel * lerpf(0.15, 0.8, clampf(first, 0.0, 1.0))
	for material in [_core, _halo]:
		var strength := 7.0 if material == _core else 0.55
		material.set_shader_parameter("reach", reach)
		material.set_shader_parameter("main_glow", strength * (0.35 if growing else channel))
		material.set_shader_parameter("branch_glow", strength * branches)


# ── Building the path ──────────────────────────────────────
func _build(from: Vector3, to: Vector3) -> void:
	global_position = to
	_top = from.y - to.y
	var length := from.distance_to(to)
	var trunk := _jagged(from - to, Vector3.ZERO, 7, 0.13)
	# The glow follows a smoother path, or it would show corners at every kink
	_add_ribbon(_smooth(trunk, 8), length * 0.0016, 1.0, true)

	var branches : Array[Dictionary] = []
	for i in randi_range(4, 8):
		# More branches near the top, none close to the ground
		var at := int(trunk.size() * randf_range(0.08, 0.80))
		_grow_branch(branches, trunk, at, trunk[at].length() * randf_range(0.20, 0.60), length * 0.0009, 0.65, 1)
	for branch in branches:
		if branch.level == 1:
			_add_ribbon(_smooth(branch.path, 8), branch.width, branch.light, false)
	var glow := _surface()

	_add_ribbon(trunk, length * 0.0016, 1.0, true)
	for branch in branches:
		_add_ribbon(branch.path, branch.width, branch.light, false)
	var line := _surface()

	var bolt := ArrayMesh.new()
	bolt.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, glow)
	bolt.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, line)
	mesh = bolt
	set_surface_override_material(0, _halo)
	set_surface_override_material(1, _core)


# Hands over what has been collected so far and starts again
func _surface() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_TEX_UV2] = _uv2s
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	_points = PackedVector3Array()
	_normals = PackedVector3Array()
	_uvs = PackedVector2Array()
	_uv2s = PackedVector2Array()
	_colors = PackedColorArray()
	_indices = PackedInt32Array()
	return arrays


# Averages the points around every so many, keeping both ends
func _smooth(path: PackedVector3Array, step: int) -> PackedVector3Array:
	var result := PackedVector3Array([path[0]])
	for i in range(step, path.size() - 1, step):
		var sum := Vector3.ZERO
		var count := 0
		for j in range(maxi(i - step / 2, 0), mini(i + step / 2 + 1, path.size())):
			sum += path[j]
			count += 1
		result.append(sum / count)
	result.append(path[-1])
	return result


func _grow_branch(found: Array[Dictionary], parent: PackedVector3Array, at: int, length: float, width: float, light: float, level: int) -> void:
	var start := parent[at]
	var ahead := (parent[-1] - start).normalized()
	# Away from the parent, but still on the way down
	var sideways := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
	var direction := (ahead + sideways * randf_range(0.6, 1.6)).normalized()
	var end := start + direction * length
	end.y = maxf(end.y, _top * 0.04)
	var path := _jagged(start, end, 5 if level == 1 else 4, 0.13)
	found.append({path = path, width = width, light = light, level = level})
	if level < 3:
		for i in randi_range(0, 2):
			_grow_branch(found, path, int(path.size() * randf_range(0.2, 0.8)), length * randf_range(0.25, 0.5), width * 0.7, light * 0.65, level + 1)


# Start with a straight line. Again and again, cut every piece in half and push the
# middle sideways, less each time. That gives big bends with small kinks in them.
func _jagged(from: Vector3, to: Vector3, rounds: int, amount: float) -> PackedVector3Array:
	var path := PackedVector3Array([from, to])
	for i in rounds:
		var finer := PackedVector3Array()
		for j in path.size() - 1:
			var piece := path[j + 1] - path[j]
			var push := Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0))
			push -= piece * push.dot(piece) / maxf(piece.length_squared(), 0.0001)
			finer.append(path[j])
			finer.append(path[j] + piece * randf_range(0.4, 0.6) + push * piece.length() * amount)
		finer.append(path[-1])
		path = finer
	return path


func _add_ribbon(path: PackedVector3Array, width: float, light: float, main: bool) -> void:
	var first := _points.size()
	var last := path.size() - 1
	for i in path.size():
		var along := (path[mini(i + 1, last)] - path[maxi(i - 1, 0)]).normalized()
		var end := float(i) / last
		# Branches get thin and faint towards their tips
		var taper := 1.0 if main else 1.0 - end * 0.85
		for side in [-1.0, 1.0]:
			_points.append(path[i])
			_normals.append(along)
			_uvs.append(Vector2(side, clampf(1.0 - path[i].y / _top, 0.0, 1.0)))
			_uv2s.append(Vector2(width * taper, light * taper))
			_colors.append(Color.WHITE if main else Color.BLACK)
		if i < last:
			var at := first + i * 2
			_indices.append_array(PackedInt32Array([at, at + 1, at + 2, at + 1, at + 3, at + 2]))


func _make_material(width: float, softness: float, pixels: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.render_priority = 1       # in front of the storm fog
	material.set_shader_parameter("width_scale", width)
	material.set_shader_parameter("softness", softness)
	material.set_shader_parameter("min_pixels", pixels)
	return material
