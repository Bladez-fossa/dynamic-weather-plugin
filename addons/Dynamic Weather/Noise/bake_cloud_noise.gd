@tool
extends EditorScript
## Bakes the noise textures used by the volumetric clouds.
##
## You only need this if you want different cloud shapes: change a number below,
## then right-click this file in the FileSystem dock and choose Run.
## The baked .res files are already included with the plugin.
##
## The noise is calculated on the GPU, so it needs the Forward+ or Mobile renderer.

const SHAPE_SIZE := 128     ## Big cloud shapes (3D)
const DETAIL_SIZE := 32     ## Small wisps that eat into the edges (3D)
const CIRRUS_SIZE := 512    ## Streaks of the high ice clouds (2D)
const COVERAGE_SIZE := 256  ## Where clouds are in the sky (2D, seen from above)

# Every noise function below repeats exactly at its "period", so the finished
# textures tile without seams.
const SHADER_CODE := "#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0, std430) writeonly buffer Out { float data[]; };
layout(push_constant) uniform Params { int size; int depth; int mode; int pad; } pc;

uvec3 pcg3d(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return v;
}

vec3 hash3(ivec3 cell, int period, int seed) {
	ivec3 c = ((cell % period) + period) % period;
	return vec3(pcg3d(uvec3(c + ivec3(seed * 131, seed * 57, seed * 211)))) / 4294967295.0;
}

float perlin(vec3 p, int period, int seed) {
	ivec3 i = ivec3(floor(p));
	vec3 f = fract(p);
	vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float n[8];
	for (int k = 0; k < 8; k++) {
		ivec3 o = ivec3(k & 1, (k >> 1) & 1, (k >> 2) & 1);
		n[k] = dot(hash3(i + o, period, seed) * 2.0 - 1.0, f - vec3(o));
	}
	return mix(mix(mix(n[0], n[1], u.x), mix(n[2], n[3], u.x), u.y),
			mix(mix(n[4], n[5], u.x), mix(n[6], n[7], u.x), u.y), u.z);
}

float perlin_fbm(vec3 uvw, int period, int octaves, int seed) {
	float v = 0.0, a = 1.0, total = 0.0;
	for (int k = 0; k < octaves; k++) {
		v += a * perlin(uvw * float(period), period, seed + k);
		total += a; a *= 0.5; period *= 2;
	}
	return clamp(v / total * 0.9 + 0.5, 0.0, 1.0);
}

// Inverted Worley noise: round blobs, bright in the middle. This is the cauliflower look.
float worley(vec3 uvw, int period, int seed) {
	vec3 p = uvw * float(period);
	ivec3 i = ivec3(floor(p));
	vec3 f = fract(p);
	float d = 10.0;
	for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		ivec3 o = ivec3(x, y, z);
		vec3 r = vec3(o) + hash3(i + o, period, seed) - f;
		d = min(d, dot(r, r));
	}
	return clamp(1.0 - sqrt(d), 0.0, 1.0);
}

float worley_fbm(vec3 uvw, int period, int seed) {
	return worley(uvw, period, seed) * 0.625
			+ worley(uvw, period * 2, seed + 1) * 0.25
			+ worley(uvw, period * 4, seed + 2) * 0.125;
}

// Perlin noise that can repeat differently in x and y, which stretches it into streaks
float perlin_wide(vec2 uv, ivec2 period, int seed) {
	vec2 p = uv * vec2(period);
	ivec2 i = ivec2(floor(p));
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float n[4];
	for (int k = 0; k < 4; k++) {
		ivec2 o = ivec2(k & 1, k >> 1);
		ivec2 c = ((i + o) % period + period) % period;
		vec3 h = vec3(pcg3d(uvec3(c.x + seed * 131, c.y + seed * 57, seed * 211))) / 4294967295.0;
		n[k] = dot(h.xy * 2.0 - 1.0, f - vec2(o));
	}
	return mix(mix(n[0], n[1], u.x), mix(n[2], n[3], u.x), u.y);
}

// Cirrus: long ice fibres, bent by the wind and combed into tufts
float cirrus(vec2 uv) {
	vec2 bend = vec2(perlin_wide(uv, ivec2(2, 3), 80), perlin_wide(uv, ivec2(3, 2), 81));
	bend += 0.5 * vec2(perlin_wide(uv, ivec2(5, 6), 82), perlin_wide(uv, ivec2(6, 5), 83));
	vec2 q = uv + bend * vec2(0.05, 0.13);
	float fibres = perlin_wide(q, ivec2(3, 14), 84) + 0.60 * perlin_wide(q + 0.31, ivec2(5, 34), 85)
			+ 0.40 * perlin_wide(q + 0.67, ivec2(8, 76), 86) + 0.22 * perlin_wide(q + 0.13, ivec2(14, 150), 87);
	float tufts = perlin_wide(uv + bend * 0.06, ivec2(3, 4), 88) + 0.5 * perlin_wide(uv, ivec2(7, 9), 89);
	return clamp(0.5 + fibres * 0.62 + tufts * 0.55, 0.0, 1.0);
}

float remap(float v, float a, float b, float c, float d) {
	return c + (v - a) / (b - a) * (d - c);
}

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
	vec3 uvw = (vec3(id) + 0.5) / vec3(pc.size, pc.size, max(pc.depth, 1));
	float v;
	if (pc.mode == 0) {
		// Shape: Perlin joins the blobs together, Worley makes them billow
		float w = worley_fbm(uvw, 6, 10);
		v = clamp(remap(perlin_fbm(uvw, 4, 4, 1), 0.0, 1.0, w, 1.0), 0.0, 1.0);
	} else if (pc.mode == 1) {
		v = worley_fbm(uvw, 4, 40);
	} else if (pc.mode == 3) {
		v = cirrus(uvw.xy);
	} else {
		// Coverage: separate cloud heaps with clear sky between them
		vec3 q = vec3(uvw.xy, 0.37);
		float w = worley(q, 7, 70) * 0.65 + worley(q, 14, 71) * 0.35;
		v = clamp(perlin_fbm(q, 4, 3, 60) * 0.55 + w * 0.55, 0.0, 1.0);
	}
	data[id.x + pc.size * (id.y + pc.size * id.z)] = v;
}
"


func _run() -> void:
	bake(get_script().resource_path.get_base_dir())
	EditorInterface.get_resource_filesystem().scan()


static func bake(folder: String) -> bool:
	var rd: RenderingDevice = RenderingServer.create_local_rendering_device()
	if rd == null:
		push_error("Cloud noise: no GPU compute available. Switch to Forward+ or Mobile and try again.")
		return false

	var source := RDShaderSource.new()
	source.source_compute = SHADER_CODE
	var spirv: RDShaderSPIRV = rd.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_error("Cloud noise: " + spirv.compile_error_compute)
		rd.free()
		return false
	var shader: RID = rd.shader_create_from_spirv(spirv)
	var pipeline: RID = rd.compute_pipeline_create(shader)

	var ok := true
	ok = _save(_volume(_compute(rd, shader, pipeline, SHAPE_SIZE, SHAPE_SIZE, 0), SHAPE_SIZE),
			folder.path_join("cloud_shape.res")) and ok
	ok = _save(_volume(_compute(rd, shader, pipeline, DETAIL_SIZE, DETAIL_SIZE, 1), DETAIL_SIZE),
			folder.path_join("cloud_detail.res")) and ok

	var flat := Image.create_from_data(COVERAGE_SIZE, COVERAGE_SIZE, false, Image.FORMAT_R8,
			_compute(rd, shader, pipeline, COVERAGE_SIZE, 1, 2))
	flat.generate_mipmaps()
	ok = _save(ImageTexture.create_from_image(flat), folder.path_join("cloud_coverage.res")) and ok

	var streaks := Image.create_from_data(CIRRUS_SIZE, CIRRUS_SIZE, false, Image.FORMAT_R8,
			_compute(rd, shader, pipeline, CIRRUS_SIZE, 1, 3))
	streaks.generate_mipmaps()
	ok = _save(ImageTexture.create_from_image(streaks), folder.path_join("cirrus.res")) and ok

	rd.free_rid(pipeline)
	rd.free_rid(shader)
	rd.free()
	return ok


## Runs the noise shader and returns one byte per texel, stretched to use the full 0-255 range.
static func _compute(rd: RenderingDevice, shader: RID, pipeline: RID, size: int, depth: int, mode: int) -> PackedByteArray:
	var count: int = size * size * depth
	var buffer: RID = rd.storage_buffer_create(count * 4)
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	uniform.binding = 0
	uniform.add_id(buffer)
	var uniform_set: RID = rd.uniform_set_create([uniform], shader, 0)
	var push := PackedInt32Array([size, depth, mode, 0]).to_byte_array()

	var list: int = rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	rd.compute_list_set_push_constant(list, push, push.size())
	rd.compute_list_dispatch(list, ceili(size / 8.0), ceili(size / 8.0), depth)
	rd.compute_list_end()
	rd.submit()
	rd.sync()

	var values: PackedFloat32Array = rd.buffer_get_data(buffer).to_float32_array()
	rd.free_rid(uniform_set)
	rd.free_rid(buffer)

	var lowest := 1.0
	var highest := 0.0
	for v in values:
		lowest = minf(lowest, v)
		highest = maxf(highest, v)
	var bytes := PackedByteArray()
	bytes.resize(count)
	for i in count:
		bytes[i] = roundi((values[i] - lowest) / (highest - lowest) * 255.0)
	return bytes


## Builds a 3D texture with mipmaps (smaller copies used for distant clouds).
static func _volume(bytes: PackedByteArray, size: int) -> ImageTexture3D:
	var images: Array[Image] = []
	var level: PackedByteArray = bytes
	var s: int = size
	while true:
		for z in s:
			images.append(Image.create_from_data(s, s, false, Image.FORMAT_R8, level.slice(z * s * s, (z + 1) * s * s)))
		if s == 1:
			break
		var half: int = s / 2
		var next := PackedByteArray()
		next.resize(half * half * half)
		for z in half:
			for y in half:
				for x in half:
					var o: int = 2 * x + s * (2 * y + s * 2 * z)
					next[x + half * (y + half * z)] = (level[o] + level[o + 1] + level[o + s] + level[o + s + 1] \
							+ level[o + s * s] + level[o + s * s + 1] + level[o + s * s + s] + level[o + s * s + s + 1] + 4) / 8
		level = next
		s = half
	var texture := ImageTexture3D.new()
	texture.create(Image.FORMAT_R8, size, size, size, true, images)
	return texture


static func _save(texture: Resource, path: String) -> bool:
	# Keep the same ID when re-baking, so scenes that use the texture don't lose it
	var id: int = ResourceLoader.get_resource_uid(path)
	var error: int = ResourceSaver.save(texture, path, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Cloud noise: could not save %s (error %d)" % [path, error])
		return false
	ResourceSaver.set_uid(path, id if id != ResourceUID.INVALID_ID else ResourceUID.create_id())
	print("✅ Baked ", path)
	return true
