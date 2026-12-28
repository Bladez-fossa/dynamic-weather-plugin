shader_type spatial;
// Snow lying on things. Drawn over an object's own material (as its
// "material overlay"), so the original look stays underneath.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

/// 0 = bare ground, 1 = fully covered. Set by SnowAccumulator.
uniform float accumulation : hint_range(0.0, 1.0) = 0.0;
uniform vec3 snow_color : source_color = vec3(0.90, 0.93, 0.98);
/// Steepest surface snow stays on: 0 = even walls, 1 = only flat ground.
uniform float slope_limit : hint_range(0.0, 1.0) = 0.55;
/// Size of the patches while the ground is half covered, in metres.
uniform float patch_size = 14.0;
uniform float sparkle : hint_range(0.0, 1.0) = 0.35;
uniform sampler2D patch_noise : filter_linear_mipmap, repeat_enable;

// A map of the highest surface around the camera, so no snow lies under roofs
uniform bool use_shelter_map = false;
uniform sampler2D shelter_map : filter_nearest, repeat_enable;
uniform vec2 shelter_centre = vec2(0.0);
uniform float shelter_cell = 0.75;
uniform float shelter_cells = 64.0;

varying vec3 world_position;
varying vec3 world_normal;

float open_at(vec2 cell, float height) {
	float roof = texelFetch(shelter_map, ivec2(mod(cell, shelter_cells)), 0).r;
	return smoothstep(roof - 0.45, roof - 0.25, height);
}

// 1 = open to the sky, 0 = something is overhead
float get_openness(vec3 p) {
	if (!use_shelter_map) {
		return 1.0;
	}
	vec2 grid = p.xz / shelter_cell - 0.5;
	vec2 cell = floor(grid);
	vec2 f = smoothstep(0.0, 1.0, fract(grid));
	float open = mix(
			mix(open_at(cell, p.y), open_at(cell + vec2(1.0, 0.0), p.y), f.x),
			mix(open_at(cell + vec2(0.0, 1.0), p.y), open_at(cell + vec2(1.0, 1.0), p.y), f.x), f.y);
	// The map only reaches so far. Beyond it, assume open sky.
	vec2 away = abs(p.xz - shelter_centre) / (shelter_cell * shelter_cells * 0.5);
	return mix(open, 1.0, smoothstep(0.82, 0.94, max(away.x, away.y)));
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 up = normalize(world_normal);
	float flat_enough = smoothstep(slope_limit - 0.15, slope_limit + 0.15, up.y);

	// Snow settles in patches first, which grow until they join up
	vec2 uv = world_position.xz / patch_size;
	float large = texture(patch_noise, uv).r;
	float small = texture(patch_noise, uv * 5.3 + 0.37).r;
	float bare = large * 0.65 + small * 0.35;
	float depth = accumulation * 1.25 - bare;             // above 0 = snow here
	float cover = smoothstep(0.0, 0.22, depth) * flat_enough;
	if (cover < 0.004) {
		discard;
	}
	cover *= get_openness(world_position);

	// Soft lumps, fading out in the distance where they would only flicker
	float far = length(world_position - CAMERA_POSITION_WORLD);
	float detail = smoothstep(60.0, 8.0, far);
	vec2 e = vec2(0.012, 0.0);
	float lump = texture(patch_noise, uv * 3.1).r;
	vec2 tilt = vec2(texture(patch_noise, uv * 3.1 + e.xy).r, texture(patch_noise, uv * 3.1 + e.yx).r) - lump;
	vec3 bumpy = normalize(up - vec3(tilt.x, 0.0, tilt.y) * 2.2 * detail);
	NORMAL = normalize((VIEW_MATRIX * vec4(bumpy, 0.0)).xyz);

	// Tiny crystals that catch the light as you move
	vec2 grain = floor(world_position.xz * 70.0);
	float random = fract(sin(dot(grain, vec2(12.9898, 78.233))) * 43758.5453);
	float glint = step(0.9975, random) * smoothstep(9.0, 2.0, far) * sparkle;

	ALBEDO = snow_color * mix(0.84, 0.94, lump);
	ROUGHNESS = mix(0.85, 0.25, glint);
	SPECULAR = mix(0.3, 1.0, glint);
	ALPHA = cover * mix(0.86, 1.0, smoothstep(0.1, 0.5, depth));
}
