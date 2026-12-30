shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
#include "renderer_colors.gdshaderinc"
// A lightning bolt as a ribbon that always faces the camera. lightning_bolt.gd
// builds the path and sets the brightness.
//   VERTEX  a point on the path        NORMAL  direction of the path there
//   UV      x = side of the ribbon, y = when the bolt gets here (0 = first, 1 = last)
//   UV2     x = width in metres, y = brightness
//   COLOR   r = 1 on the main channel, 0 on branches

uniform vec3 bolt_color : source_color = vec3(0.62, 0.74, 1.0);
/// How far the bolt has grown down: 0 = still in the cloud, 1 = at the ground.
uniform float reach = 1.0;
uniform float main_glow = 0.0;
uniform float branch_glow = 0.0;
/// Makes the same path wider and softer, for the glow around it.
uniform float width_scale = 1.0;
/// Thinnest the ribbon may get on the screen, in pixels. Thinner lines flicker.
uniform float min_pixels = 1.1;
uniform float softness = 1.0;

varying float glow;

void vertex() {
	vec3 point = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 along = mat3(MODELVIEW_MATRIX) * NORMAL;
	vec3 side = cross(point, along);
	side = length(side) > 0.0001 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	float pixel = length(point) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	VERTEX = point + side * UV.x * max(UV2.x * width_scale, pixel * min_pixels);
	NORMAL = vec3(0.0, 0.0, 1.0);
	glow = mix(branch_glow, main_glow, COLOR.r) * UV2.y;
	// Far bolts fade into the rain
	glow *= exp(-length(point) / 11000.0);
}

void fragment() {
	float shape = pow(clamp(1.0 - abs(UV.x), 0.0, 1.0), softness);
	float grown = 1.0 - smoothstep(reach - 0.01, reach + 0.01, UV.y);
	ALBEDO = to_screen(to_light(bolt_color) * glow);
	// The first part is still inside the cloud
	ALPHA = shape * grown * smoothstep(0.0, 0.12, UV.y);
}
