shader_type spatial;
// Rain in the distance, too far away for single drops.
//
// The mesh is only a surface to draw on. The streaks are worked out from the
// direction the rain really falls in, so they always look straight and lean the
// right way wherever the camera points.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled, shadows_disabled;
#include "renderer_colors.gdshaderinc"

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 rain_color : source_color = vec3(0.75, 0.82, 0.92);
uniform float light_level = 1.0;
uniform float fall = 0.0;
/// Opposite to the way the rain falls: straight up when there is no wind. Set by the rain script.
uniform vec3 rain_axis = vec3(0.0, 1.0, 0.0);
/// How far the ground is below the camera, in metres. Set by the rain script.
uniform float ground_depth = 2.0;

const float CURTAIN_DISTANCE = 20.0;   // metres

varying vec3 world_position;

float hash(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 19.31);
	return fract(p.x * p.y);
}

// One layer of falling streaks. Each column falls at its own speed.
// around: 0-1 once around the rain direction. height: metres along it.
float streaks(float around, float height, float columns, float streak_length, float speed) {
	float x = around * columns;
	float column = floor(x);
	float random = hash(vec2(column, columns));
	float y = (height + fall * speed * mix(0.8, 1.2, random)) / streak_length + random * 37.0;
	float chance = hash(vec2(column, floor(y)));
	float across = 1.0 - abs(fract(x) * 2.0 - 1.0);
	float along = fract(y);
	return step(0.55, chance) * across * smoothstep(0.0, 0.3, along) * smoothstep(1.0, 0.6, along);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 look = normalize(world_position - CAMERA_POSITION_WORLD);

	// Split the view direction into "along the rain" and "around the rain".
	// Lines that only go along the rain are straight on screen, like real rain.
	vec3 axis = normalize(rain_axis);
	vec3 side = normalize(cross(axis, vec3(0.0, 0.0, 1.0)));
	vec3 front = cross(side, axis);
	float along = dot(look, axis);
	vec2 across = vec2(dot(look, side), dot(look, front));
	float around = atan(across.y, across.x) / TAU + 0.5;
	float height = along / max(length(across), 0.001) * CURTAIN_DISTANCE;

	float rain = streaks(around, height, 1500.0, 3.0, 24.0) * 0.6
			+ streaks(around, height, 2300.0, 2.0, 20.0) * 0.4;
	// Gusts: some sheets are denser than others
	float sheet = 0.75 + 0.25 * sin(around * TAU * 5.0 + fall * 0.9) * sin(around * TAU * 2.0 - fall * 0.5);

	// Only the horizon needs this: the nearby drops cover the sky overhead. Be gone
	// well before the top of the mesh (17 m) and before touching the ground, so no edge shows.
	float level = look.y / max(length(look.xz), 0.001) * CURTAIN_DISTANCE;
	float ends = exp(-max(level, 0.0) * 0.12) * smoothstep(15.0, 4.0, level)
			* smoothstep(-ground_depth * 0.95, 0.0, level);

	ALBEDO = to_screen(to_light(rain_color) * light_level);
	ALPHA = rain * sheet * ends * strength;
}
