shader_type spatial;
// Snow in the distance: small flakes at three depths plus a white haze that
// hides the horizon in heavy snow
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled, shadows_disabled;
#include "renderer_colors.gdshaderinc"

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 snow_color : source_color = vec4(0.92, 0.96, 1.0, 1.0);
uniform float light_level = 1.0;
/// How far the snow has moved, in metres: x = sideways, y = down. Set by the snow script.
uniform vec2 drift = vec2(0.0);
/// How far the ground is below the camera, in metres. Set by the snow script.
uniform float ground_depth = 2.0;

varying vec3 world_position;

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

// One flake per cell, at a random spot, on a sheet this many metres away
float flakes(float angle, float slope, float away, float cell, float radius) {
	float around = floor(TAU * away / cell);              // whole number, so there is no seam
	vec2 grid = vec2(angle * around, slope * away / cell);
	grid += vec2(-drift.x, drift.y) / cell;
	grid.x = mod(grid.x, around);
	vec2 id = floor(grid);
	vec3 random = hash3(id + away);
	vec2 spot = 0.25 + 0.5 * random.xy;
	spot.x += 0.12 * sin(TIME * (0.6 + random.z) + random.z * TAU);
	float d = length(fract(grid) - spot) * cell;
	radius *= mix(0.6, 1.2, random.y);                    // no two flakes alike
	float soft = max(fwidth(slope) * away, radius * 0.5);
	return step(1.0 - strength * 0.45, random.z) * mix(0.35, 1.0, random.x) * (1.0 - smoothstep(radius, radius + soft * 1.5, d));
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 look = normalize(world_position - CAMERA_POSITION_WORLD);
	float angle = atan(look.z, look.x) / TAU + 0.5;
	float slope = look.y / max(length(look.xz), 0.001);

	float snow = flakes(angle, slope, 14.0, 0.55, 0.022) * 0.8
			+ flakes(angle, slope, 20.0, 0.60, 0.024) * 0.6
			+ flakes(angle, slope, 29.0, 0.70, 0.028) * 0.45;

	// Only the horizon needs this: the real flakes cover the sky overhead. The mesh
	// ends at a slope of 1.0, so fade out completely long before that or its rim shows.
	float edge = smoothstep(0.75, 0.10, slope);
	snow *= edge;

	float haze = strength * strength * 0.55 * exp(-abs(slope) * 3.5) * edge;
	// Be gone before touching the ground (the mesh is 22 m away), so no edge shows
	float above_ground = smoothstep(-ground_depth * 0.9 / 22.0, 0.0, slope);
	// At night the haze is darker than the flakes in it
	float shade = mix(min(light_level + 0.35, 0.90), 1.0, clamp(snow, 0.0, 1.0));
	ALBEDO = to_screen(to_light(snow_color.rgb) * light_level * shade);
	ALPHA = clamp(snow + haze, 0.0, 1.0) * above_ground;
}
