shader_type spatial;
// The little crown of water a drop throws up when it lands
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled, shadows_disabled;
#include "renderer_colors.gdshaderinc"

uniform vec3 rain_color : source_color = vec3(0.75, 0.82, 0.92);
uniform float light_level = 1.0;
uniform float opacity : hint_range(0.0, 1.0) = 0.85;
uniform float now = 0.0;
uniform float life = 0.28;

varying float age;
varying float seed;

void vertex() {
	// INSTANCE_CUSTOM.x = when it landed, .y = random number
	age = (now - INSTANCE_CUSTOM.x) / life;
	seed = INSTANCE_CUSTOM.y;
	if (age < 0.0 || age >= 1.0) {
		VERTEX = vec3(0.0);   // finished: draw nothing
	} else {
		// Stand upright and turn to face the camera
		vec3 centre = MODEL_MATRIX[3].xyz;
		vec3 to_camera = CAMERA_POSITION_WORLD - centre;
		vec3 side = normalize(vec3(to_camera.z, 0.0001, -to_camera.x));
		float size = length(MODEL_MATRIX[1].xyz);
		vec3 world = centre + (side * VERTEX.x + vec3(0.0, 1.0, 0.0) * (VERTEX.y + 0.5)) * size;
		VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	}
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);
	float shape = 0.0;
	// Droplets thrown up and outwards, each on its own small arc
	for (int i = 0; i < 6; i++) {
		float r1 = fract(seed * 17.3 + float(i) * 0.618);
		float r2 = fract(seed * 41.7 + float(i) * 0.387);
		float drop_age = clamp(age * mix(0.9, 1.5, r2), 0.0, 1.0);
		vec2 drop = vec2((r1 * 2.0 - 1.0) * drop_age * 0.8, 0.14 + mix(0.8, 3.0, r2) * drop_age * (1.0 - drop_age));
		float size = mix(0.03, 0.075, r1);
		shape += smoothstep(size, size * 0.3, length((p - drop) * vec2(1.0, 0.7))) * (1.0 - drop_age);
	}
	// Ripple spreading along the ground, seen at a low angle
	float ring = abs(length((p - vec2(0.0, 0.14)) * vec2(1.0, 6.0)) - age * 0.8);
	shape += smoothstep(0.12, 0.0, ring) * 0.45;
	ALBEDO = to_screen(to_light(rain_color) * light_level);
	ALPHA = clamp(shape, 0.0, 1.0) * (1.0 - age) * opacity;
}
