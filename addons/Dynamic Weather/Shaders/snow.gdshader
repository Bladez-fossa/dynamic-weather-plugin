shader_type spatial;
render_mode blend_mix, depth_draw_never, unshaded, cull_disabled, fog_disabled, shadows_disabled;
#include "renderer_colors.gdshaderinc"

#include "shelter.gdshaderinc"

uniform vec4 snow_color : source_color = vec4(0.92, 0.96, 1.0, 1.0);
uniform float softness : hint_range(0.0, 1.0) = 0.45;
uniform float arm_blend : hint_range(0.0, 1.0) = 0.5;
/// How bright the surroundings are. Set by the snow script.
uniform float light_level = 1.0;

varying float fade;
varying float star_amount;

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	float distance_away = length(centre - CAMERA_POSITION_WORLD);
	float size = length(MODEL_MATRIX[0].xyz);

	// Never smaller than about a pixel and a half: thinner flakes would flicker
	float pixel = distance_away * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float grow = max(1.0, pixel * 1.6 / size);
	fade = 1.0 / grow;
	fade *= smoothstep(0.4, 1.4, distance_away);        // not right on the lens

	// Appear and melt away gently. INSTANCE_CUSTOM.y is the flake's age, 0 to 1.
	fade *= smoothstep(0.0, 0.12, INSTANCE_CUSTOM.y) * smoothstep(1.0, 0.85, INSTANCE_CUSTOM.y);

	if (is_under_roof(centre - vec3(0.0, size * 0.5, 0.0))) {
		fade = 0.0;
		grow = 0.0;
	}

	// The star shape is only visible close up
	star_amount = arm_blend * smoothstep(5.0, 1.5, distance_away);

	// Turn to the camera, and spin slowly
	float random = fract(sin(float(INSTANCE_ID) * 12.9898) * 43758.5453);
	float spin = random * TAU + TIME * (random - 0.5) * 2.5;
	vec2 corner = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin))) * VERTEX.xy;
	vec4 view_centre = VIEW_MATRIX * vec4(centre, 1.0);
	view_centre.xy += corner * size * grow;
	POSITION = PROJECTION_MATRIX * view_centre;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float dist = length(p);
	float blob = 1.0 - smoothstep(softness * 0.6, 1.0, dist);
	float arms = pow(abs(cos(3.0 * atan(p.y, p.x))), 6.0);
	float star = (1.0 - smoothstep(0.75, 1.0, dist)) * mix(arms, 1.0, smoothstep(0.35, 0.05, dist));
	ALBEDO = to_screen(to_light(snow_color.rgb) * light_level);
	ALPHA = mix(blob, star, star_amount) * fade * snow_color.a;
}
