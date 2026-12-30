shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled, shadows_disabled;
#include "renderer_colors.gdshaderinc"

#include "shelter.gdshaderinc"

uniform float drop_opacity : hint_range(0.0, 1.0) = 0.5;
uniform vec3 rain_color : source_color = vec3(0.75, 0.82, 0.92);
/// How bright the surroundings are: dark at night, a flash in lightning. Set by the rain script.
uniform float light_level = 1.0;

varying float fade;

void vertex() {
	// Drops further than a few metres are thinner than a pixel and would flicker.
	// Keep them one pixel wide and make them more see-through instead.
	vec3 centre = MODEL_MATRIX[3].xyz;
	float distance_away = length(centre - CAMERA_POSITION_WORLD);
	float width = abs(VERTEX.x) * 2.0;
	float pixel = distance_away * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float widen = max(1.0, pixel * 1.1 / max(width, 0.0001));
	VERTEX.x *= widen;
	fade = pow(1.0 / widen, 0.65);

	// No giant streaks right in front of the lens
	fade *= smoothstep(1.0, 3.5, distance_away);

	// Every drop is a little different
	float random = fract(sin(float(INSTANCE_ID) * 12.9898) * 43758.5453);
	VERTEX.y *= mix(0.55, 1.25, random);
	fade *= mix(0.45, 1.0, fract(random * 7.31));

	// Lie along the direction of travel and turn the flat side to the camera.
	// Doing this in the world, not on screen, gives the drops real perspective.
	vec3 travel = normalize(MODEL_MATRIX[1].xyz);
	// The lower end of the drop, whichever way its mesh points
	vec3 tip = centre - travel * abs(VERTEX.y) * sign(travel.y);
	if (is_under_roof(tip)) {
		fade = 0.0;
		VERTEX = vec3(0.0);
	}
	vec3 side = normalize(cross(travel, CAMERA_POSITION_WORLD - centre) + vec3(0.00001));
	vec3 world = centre + side * VERTEX.x + travel * VERTEX.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	// Bright at the leading end, fading out along the trail
	float along = smoothstep(1.0, 0.3, UV.y) * smoothstep(0.0, 0.08, UV.y);
	float across = 1.0 - pow(abs(UV.x * 2.0 - 1.0), 2.0);
	ALBEDO = to_screen(to_light(rain_color) * light_level);
	ALPHA = along * across * fade * drop_opacity;
}
