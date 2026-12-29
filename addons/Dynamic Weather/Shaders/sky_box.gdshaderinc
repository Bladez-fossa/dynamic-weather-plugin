// The whole sky: gradients, sun, moon, stars and clouds.
//
// Used by two small shaders that only differ in cloud resolution:
//   sky_box.gdshader       clouds at half resolution (Medium and High quality)
//   sky_box_fast.gdshader  clouds at a quarter resolution (Low quality)
// The clouds are then laid over the full resolution sky.

// Only Forward+ can do that properly, so Mobile and Compatibility keep the mesh clouds.
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
#define VOLUMETRIC_CLOUDS
#endif

#ifdef VOLUMETRIC_CLOUDS
#ifdef FAST_CLOUDS
render_mode use_quarter_res_pass;
#define CLOUD_PASS AT_QUARTER_RES_PASS
#define CLOUD_COLOR QUARTER_RES_COLOR
#else
render_mode use_half_res_pass;
#define CLOUD_PASS AT_HALF_RES_PASS
#define CLOUD_COLOR HALF_RES_COLOR
#endif
#include "volumetric_clouds.gdshaderinc"
#endif

group_uniforms Directions;
uniform vec3 sun_dir; // towards the sun (from sky controller)
uniform vec3 sun_dir_previous; // where the sun was last frame
uniform vec3 moon_dir; // towards the moon (from sky controller)
// Which way the camera looks, to keep the sun and moon round. Zero turns that off.
uniform vec3 camera_forward = vec3(0.0);
// Seconds the game has run, for drifting cirrus and turning stars. Don't use TIME in
// here: Godot would then redraw the sky in the editor without end, behind your game.
uniform float sky_time = 0.0;

// Sky gradients
group_uniforms SkyGradients;
uniform sampler2D sun_zenith_gradient : source_color, repeat_disable;
uniform sampler2D view_zenith_gradient : source_color, repeat_disable;
uniform sampler2D sun_view_gradient : source_color, repeat_disable;

// Sun
group_uniforms Sun;
uniform float sun_radius : hint_range(0,1) = 0.05;
// Set these on the Sun node, not here
uniform vec3 sun_color : source_color = vec3(1.0,1.0,1.0);
uniform float sun_brightness : hint_range(0.0, 10.0) = 2.0;

// Moon
group_uniforms Moon;
uniform float moon_radius : hint_range(0, 1) = 0.05;
uniform float moon_exposure : hint_range(-16,16) = 0;
uniform samplerCube moon_cubemap : source_color, filter_linear;
uniform mat3 moon_world_to_object;

// Stars
group_uniforms Stars;
uniform samplerCube star_cubemap: source_color;
uniform float star_exposure : hint_range(-16,16) = 0;
uniform float star_power : hint_range(1,5) = 1;
uniform float star_latitude : hint_range(-90, 90) = 0;
uniform float star_speed = 0.001;
uniform samplerCube star_constellation_cubemap : source_color;
uniform vec3 star_constellation_color : source_color = vec3(0.0,0.3,0.6);

// Weather
group_uniforms Weather;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.0;
uniform float fog_density : hint_range(0.0, 1.0) = 0.0;
uniform float precipitation : hint_range(0.0, 1.0) = 0.0;
uniform float light_multiplier : hint_range(0.0, 3.0) = 1.0;
uniform float cirrus_weight : hint_range(0.0, 1.0) = 0.0;
uniform float cirrostratus_weight : hint_range(0.0, 1.0) = 0.0;
uniform float altocumulus_weight : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D cirrus_noise : filter_linear_mipmap, repeat_enable;

// Night
group_uniforms Night;
/// How much darker the sky gets at night: 0 = as painted in the gradients, 1 = black.
uniform float night_darkness : hint_range(0.0, 1.0) = 0.65;
group_uniforms;

// Multiply sky light by this. 1 by day, fading down after sunset.
float get_night_dimming() {
	return 1.0 - night_darkness * smoothstep(0.02, -0.30, sun_dir.y);
}

// ── Sunrise and sunset ──────────────────────────────────────────
group_uniforms SunriseSunset;
/// Colour of this morning or evening. skybox_controller.gd picks a new one every time.
uniform vec3 dusk_tint = vec3(1.0);
/// How strong the colours are: 0 = grey, 1 = natural, 2 = like a postcard.
uniform float dusk_vividness : hint_range(0.0, 2.0) = 1.1;
/// Keeps the colours deep while the sun climbs, in degrees. Set by skybox_controller.gd.
uniform float dusk_depth = 0.0;
group_uniforms;

// The sun's height in degrees
float get_sun_height() {
	return degrees(asin(clamp(sun_dir.y, -1.0, 1.0)));
}

// Blend five colours, for a sun 9, 2, -3, -7 and -13 degrees high
vec3 by_height(float height, vec3 c9, vec3 c2, vec3 cm3, vec3 cm7, vec3 cm13) {
	vec3 c = mix(c2, c9, smoothstep(2.0, 9.0, height));
	c = mix(cm3, c, smoothstep(-3.0, 2.0, height));
	c = mix(cm7, c, smoothstep(-7.0, -3.0, height));
	return mix(cm13, c, smoothstep(-13.0, -7.0, height));
}

// Makes the deep colours of a sun on the horizon last while it climbs
float deepen(float height) {
	return height - dusk_depth * smoothstep(-3.0, 4.0, height) * smoothstep(17.0, 6.0, height);
}

vec3 dusk_grade(vec3 color, float warm) {
	color *= mix(vec3(1.0), dusk_tint, warm);
	return max(mix(vec3(dot(color, vec3(0.3, 0.55, 0.15))), color, dusk_vividness), 0.0);
}

// How much of the sky is painted by get_dusk_sky: none by day and in the dark of night
float get_dusk_amount(float height) {
	return smoothstep(17.0, 8.0, height) * smoothstep(-19.0, -12.0, height);
}

// The sky around sunrise and sunset, in layers from the horizon up.
vec3 get_dusk_sky(vec3 view_dir) {
	float height = deepen(get_sun_height());
	float up = max(view_dir.y, 0.0);
	// 1 = towards the sun, 0 = away from it
	float side = 0.5 + 0.5 * dot(normalize(view_dir.xz + 0.0001), normalize(sun_dir.xz + 0.0001));
	side = mix(0.5, side, smoothstep(1.0, 0.75, up));
	side = side * side * (3.0 - 2.0 * side);

	// Towards the sun: glowing horizon, peach, rose, then blue
	vec3 horizon = by_height(height, vec3(1.02, 0.74, 0.46), vec3(1.25, 0.47, 0.13), vec3(1.05, 0.25, 0.065), vec3(0.62, 0.14, 0.08), vec3(0.070, 0.045, 0.075));
	vec3 low = by_height(height, vec3(0.70, 0.64, 0.56), vec3(0.86, 0.43, 0.25), vec3(0.70, 0.215, 0.175), vec3(0.36, 0.12, 0.17), vec3(0.036, 0.036, 0.080));
	vec3 middle = by_height(height, vec3(0.31, 0.46, 0.64), vec3(0.38, 0.315, 0.40), vec3(0.265, 0.150, 0.265), vec3(0.13, 0.085, 0.21), vec3(0.018, 0.025, 0.062));

	// Away from it: the shadow of the Earth rises blue-grey, with a pink band above
	vec3 far_horizon = by_height(height, vec3(0.55, 0.55, 0.60), vec3(0.42, 0.33, 0.41), vec3(0.115, 0.135, 0.240), vec3(0.055, 0.070, 0.150), vec3(0.014, 0.019, 0.045));
	vec3 far_low = by_height(height, vec3(0.41, 0.49, 0.63), vec3(0.47, 0.30, 0.39), vec3(0.330, 0.170, 0.275), vec3(0.120, 0.085, 0.190), vec3(0.013, 0.019, 0.048));
	vec3 far_middle = by_height(height, vec3(0.19, 0.36, 0.60), vec3(0.175, 0.220, 0.415), vec3(0.110, 0.105, 0.255), vec3(0.050, 0.055, 0.155), vec3(0.010, 0.016, 0.042));
	vec3 top = by_height(height, vec3(0.085, 0.23, 0.49), vec3(0.058, 0.135, 0.335), vec3(0.032, 0.062, 0.195), vec3(0.020, 0.036, 0.120), vec3(0.007, 0.012, 0.034));

	horizon = mix(far_horizon, horizon, side);
	low = mix(far_low, low, side);
	middle = mix(far_middle, middle, side);

	// The layers sink towards the horizon as the sun goes down
	float sink = mix(0.72, 1.0, smoothstep(-8.0, 4.0, height));
	vec3 color = mix(horizon, low, smoothstep(0.0, 0.15 * sink, up));
	color = mix(color, middle, smoothstep(0.08 * sink, 0.40 * sink, up));
	color = mix(color, top, smoothstep(0.30 * sink, 0.95, up));

	// A wide golden glow around the place where the sun is, or went down
	vec3 glow_dir = normalize(vec3(sun_dir.x, max(sun_dir.y, 0.0) * 0.8 + 0.01, sun_dir.z));
	float near_sun = clamp(dot(view_dir, glow_dir), 0.0, 1.0);
	vec3 glow = by_height(height, vec3(0.62, 0.44, 0.24), vec3(0.92, 0.38, 0.10), vec3(0.66, 0.17, 0.035), vec3(0.18, 0.035, 0.012), vec3(0.0));
	color += glow * (0.42 * pow(near_sun, 7.0) + 0.55 * pow(near_sun, 45.0));
	return dusk_grade(color, mix(0.35, 1.0, side) * smoothstep(0.75, 0.10, up));
}

// Sunlight up in the air: white, gold, orange, red, then gone. High clouds still see the
// sun when it has set for you, so add a few degrees for them.
vec3 get_sunlight(float height, float side) {
	height = deepen(height);
	vec3 color = mix(vec3(1.30, 0.86, 0.50), vec3(1.0, 0.97, 0.92), smoothstep(7.0, 20.0, height));
	color = mix(vec3(1.50, 0.60, 0.25), color, smoothstep(2.0, 8.0, height));
	color = mix(vec3(1.35, 0.34, 0.17), color, smoothstep(-2.0, 2.5, height));
	color = mix(vec3(0.62, 0.12, 0.13), color, smoothstep(-5.0, -2.0, height));
	color *= smoothstep(-7.0, -2.5, height);
	float dusk = smoothstep(12.0, 4.0, height);
	// Clouds opposite the sun turn pink rather than orange
	color *= mix(vec3(1.0), mix(vec3(0.86, 0.92, 1.45), vec3(1.0), side), dusk);
	return mix(color, dusk_grade(color, 1.0), dusk);
}

// ── Helpers ────────────────────────────────────────────────────
// A round disc with a smooth, one pixel wide edge. A hard edge can only move in
// whole pixels, which makes slow movement across the sky look jerky.
float get_disc(vec3 view_dir, vec3 centre, float radius, float pixel) {
	return 1.0 - smoothstep(radius - pixel, radius + pixel, length(view_dir - centre));
}

// A camera stretches round things near the edge of the picture into eggs. For the sun and
// moon that looks wrong, so turn the view direction into the one that draws them round.
vec3 keep_round(vec3 view_dir, vec3 centre) {
	float centre_depth = dot(centre, camera_forward);
	float view_depth = dot(view_dir, camera_forward);
	if (centre_depth < 0.05 || view_depth < 0.05) {
		return view_dir;
	}
	// How far this pixel is from the middle of the sun or moon, measured on the screen
	vec3 offset = view_dir / view_depth - centre / centre_depth;
	// Carry that over to the sky around the sun or moon itself
	vec3 both = camera_forward + centre;
	offset -= both * dot(offset, centre) / (1.0 + centre_depth);
	return normalize(centre + offset);
}

// The sun moves fast when days are short, so also fill the gap since last frame
float get_sun_mask(vec3 view_dir, float radius, float pixel) {
	vec3 path = sun_dir - sun_dir_previous;
	float far = dot(path, path);
	float t = far > 1e-10 && far < 0.01 ? clamp(dot(view_dir - sun_dir_previous, path) / far, 0.0, 1.0) : 1.0;
	return get_disc(view_dir, mix(sun_dir_previous, sun_dir, t), radius * 1.414, pixel);
}

float sphere_intersect(vec3 ray_dir, vec3 sphere_pos, float radius) {
	vec3 oc = -sphere_pos;
	float b = dot(oc, ray_dir);
	float c = dot(oc, oc) - radius * radius;
	float h = b * b - c;
	return -b - sqrt(max(h, 0.0));
}

vec3 get_moon_texture(vec3 dir) {
	dir = moon_world_to_object * dir;
	dir.x = -dir.x;
	dir.z = -dir.z;
	return textureLod(moon_cubemap, dir, 0.0).rgb;
}

mat3 rotation3d(vec3 axis, float angle) {
	axis = normalize(axis);
	float s = sin(angle);
	float c = cos(angle);
	float oc = 1.0 - c;
	return mat3(
		vec3(oc * axis.x * axis.x + c,           oc * axis.x * axis.y - axis.z * s,  oc * axis.z * axis.x + axis.y * s),
		vec3(oc * axis.x * axis.y + axis.z * s,  oc * axis.y * axis.y + c,           oc * axis.y * axis.z - axis.x * s),
		vec3(oc * axis.z * axis.x - axis.y * s,  oc * axis.y * axis.z + axis.x * s,  oc * axis.z * axis.z + c)
	);
}

vec3 get_star_uvm(vec3 view_dir, float latitude, float local_sidereal_time) {
	float tilt = PI * (latitude - 90.0) / 180.0;
	mat3 tilt_rotation = rotation3d(vec3(-1.0, 0.0, 0.0), tilt);
	float spin = (0.75 - local_sidereal_time) * 2.0 * PI;
	mat3 spin_rotation = rotation3d(vec3(0.0, 1.0, 0.0), spin);
	return spin_rotation * tilt_rotation * view_dir;
}

// ── Cirrus: thin streaks of ice crystals, highest of all ────────
// Returns how much cirrus covers this direction, 0 to 1.
float get_cirrus(vec3 view_dir, vec3 camera) {
	if (view_dir.y < 0.015) {
		return 0.0;
	}
	// Where the view meets a layer 8 km up that bends down with the planet
	float curve = 2.0 * 8000.0 * (1.0 - view_dir.y * view_dir.y) / 6360000.0;
	float t = 16000.0 / (view_dir.y + sqrt(view_dir.y * view_dir.y + curve));
	vec2 uv = (camera.xz + view_dir.xz * t) / 30000.0;

	// Two layers at different angles and speeds, so the pattern keeps changing
	vec2 wind = vec2(sky_time * 0.0009, sky_time * 0.0004);
	vec2 turned = vec2(uv.x * 0.83 - uv.y * 0.56, uv.x * 0.56 + uv.y * 0.83);
	float streaks = texture(cirrus_noise, uv + wind).r;
	float veil = texture(cirrus_noise, turned * 0.43 + wind * 0.6 + 0.29).r;

	// Large gaps of clear blue. More weight closes them.
	float patches = texture(cirrus_noise, uv * 0.17 + wind * 0.3 + 0.61, 2.0).r;
	float room = smoothstep(mix(0.70, 0.30, cirrus_weight), mix(0.95, 0.62, cirrus_weight), patches + veil * 0.25);

	float ice = smoothstep(0.42, 0.95, streaks) * 0.75 + smoothstep(0.35, 0.90, veil) * 0.35;
	return clamp(ice * room, 0.0, 1.0) * smoothstep(0.015, 0.16, view_dir.y);
}

// ── Cirrostratus: a thin veil of ice crystals over the whole sky ─
// Returns how much it covers this direction, 0 to 1.
float get_cirrostratus(vec3 view_dir, vec3 camera, bool detailed) {
	float height = max(view_dir.y, 0.0);
	float thickness = cirrostratus_weight * 0.33;
	if (detailed && height > 0.015) {
		// Almost even, with a hint of long, soft fibres
		vec2 uv = (camera.xz + view_dir.xz * 7000.0 / (height + 0.06)) / 52000.0 + vec2(sky_time * 0.0005, sky_time * 0.0002);
		float fibres = texture(cirrus_noise, vec2(uv.x * 0.5 + uv.y * 0.2, uv.y * 1.3)).r * 0.6 + texture(cirrus_noise, uv * 0.37 + 0.4, 1.0).r * 0.4;
		thickness *= mix(0.62, 1.38, smoothstep(0.25, 0.75, fibres));
	}
	// Towards the horizon you look through much more of it
	return (1.0 - exp(-thickness / (height * 0.85 + 0.15))) * smoothstep(-0.02, 0.05, view_dir.y);
}

// Ice crystals bend light by at least 22 degrees. That draws a ring around the sun or
// moon: red and sharp inside, fading outwards. When the light is low, crystals that lie
// flat also make a bright spot on either side: sun dogs.
vec3 get_halo(vec3 view_dir, vec3 light_dir) {
	float angle = degrees(acos(clamp(dot(view_dir, light_dir), -1.0, 1.0)));
	// Every colour bends a little further than the one before
	vec3 outside = vec3(angle) - vec3(21.5, 22.0, 22.5);
	vec3 ring = smoothstep(-0.5, 0.6, outside) * exp(-max(outside, 0.0) / 2.4);
	float level = degrees(asin(clamp(view_dir.y, -1.0, 1.0)) - asin(clamp(light_dir.y, -1.0, 1.0)));
	float dogs = exp(-level * level / 2.6) * (1.0 - smoothstep(0.45, 0.70, light_dir.y));
	vec3 spots = smoothstep(-0.5, 0.6, outside) * exp(-max(outside, 0.0) / 1.7) * dogs;
	return (ring * 0.36 + spots * 1.5) * smoothstep(-0.02, 0.06, light_dir.y);
}

#ifdef VOLUMETRIC_CLOUDS
// ── Light on the clouds ─────────────────────────────────────────
CloudLight get_cloud_light(vec3 view_dir) {
	CloudLight light;
	float height = get_sun_height();
	float day = smoothstep(-0.12, 0.10, sun_dir.y);
	float dusk = get_dusk_amount(height);
	float side = 0.5 + 0.5 * dot(normalize(view_dir.xz + 0.0001), normalize(sun_dir.xz + 0.0001));

	// The clouds are a kilometre up, so the sun sets later for them
	vec3 sunlight = get_sunlight(height + 1.0, side) * cloud_sun_brightness * sun_color;
	vec3 moonlight = vec3(0.55, 0.68, 1.0) * smoothstep(0.0, 0.2, moon_dir.y) * cloud_moon_brightness * moon_brightness;
	moonlight *= smoothstep(-6.0, -12.0, height);

	// Just after sunset the light comes from below, and the undersides glow
	bool use_sun = height > -8.0;
	light.direction = normalize(use_sun ? sun_dir : moon_dir);
	light.color = use_sun ? sunlight : moonlight;

	// Take the soft light from the sky itself, so it follows the time of day
	vec2 uv = vec2((sun_dir.y + 1.0) * 0.5, 0.5);
	vec3 zenith = textureLod(sun_zenith_gradient, uv, 0.0).rgb;
	float grey = dot(zenith, vec3(0.3, 0.5, 0.2));
	light.sky = mix(zenith, vec3(grey), 0.55) * cloud_sky_brightness * get_night_dimming() + vec3(0.10, 0.11, 0.13) * day;
	// Around sunrise and sunset the shaded sides are blue and violet, not grey
	vec3 shade = by_height(deepen(height), vec3(0.33, 0.38, 0.50), vec3(0.245, 0.225, 0.345), vec3(0.135, 0.105, 0.195), vec3(0.045, 0.042, 0.088), vec3(0.016, 0.020, 0.040));
	light.sky = mix(light.sky, dusk_grade(shade, 0.3), dusk);
	light.sky += moonlight * 0.4;
	// Thick cloud lets less light down to the horizon
	light.haze = light.sky * 0.75 + light.color * 0.22;
	// Far clouds melt into the sky behind them
	light.haze = mix(light.haze, get_dusk_sky(normalize(vec3(view_dir.x, 0.05, view_dir.z))) * 0.85, dusk);
	light.haze *= mix(1.0, 0.30, nimbo_weight);
	light.haze += vec3(0.75, 0.85, 1.0) * lightning_flash * 0.30;
	// A closed layer of stratus is grey: the sheet spreads the sunlight out
	light.color *= mix(1.0, 0.55, stratus_weight) * mix(1.0, 0.80, stratocumulus_weight);
	return light;
}

// ── Altocumulus: rows of small puffs, high above the other clouds ──
// Too small and far away to need raymarching. Comparing the thickness with a
// spot nearer the sun gives each puff a bright and a dark side.
float altocumulus_thickness(vec2 uv) {
	float puffs = textureLod(cloud_coverage_noise, uv * 3.0, 0.0).r * 0.7
			+ textureLod(cloud_coverage_noise, uv * 7.3 + vec2(0.37, 0.71), 0.0).r * 0.3;
	float groups = textureLod(cloud_coverage_noise, uv * 0.31 + vec2(0.13, 0.52), 1.0).r;
	float amount = puffs * 0.65 + groups * 0.45;
	float edge = mix(0.72, 0.30, altocumulus_weight);
	return smoothstep(edge, edge + 0.30, amount);
}

vec4 get_altocumulus(vec3 view_dir, vec3 camera, CloudLight light) {
	if (altocumulus_weight < 0.01 || view_dir.y < 0.02) {
		return vec4(0.0);
	}
	float t = distance_to_height(view_dir.y, 4500.0);
	vec2 uv = (camera.xz + view_dir.xz * t + cloud_wind_offset * 0.7) / 20000.0;
	float thickness = altocumulus_thickness(uv);
	if (thickness <= 0.0) {
		return vec4(0.0);
	}
	float towards_sun = altocumulus_thickness(uv + normalize(light.direction.xz + 0.001) * 0.007);
	float lit = clamp(0.75 - (towards_sun - 0.35) * 0.55, 0.25, 1.1);
	float edge_glow = pow(clamp(dot(view_dir, light.direction), 0.0, 1.0), 12.0) * (1.0 - thickness);
	vec3 color = light.color * (lit * 0.72 + edge_glow) + light.sky * 0.75;
	float opacity = thickness * 0.85 * smoothstep(0.03, 0.16, view_dir.y);
	return vec4(color * opacity, opacity);
}
#endif

// ── Main sky ─────────────────────────────────────────────────────
void sky() {
#ifdef VOLUMETRIC_CLOUDS
	CloudLight cloud_light = get_cloud_light(EYEDIR);
	if (CLOUD_PASS) {
		vec4 clouds;
		if (AT_CUBEMAP_PASS && !clouds_in_reflections) {
			// Godot redraws the sky 6 more times per frame for ambient light and
			// reflections. An average cloud colour is enough for that, and far cheaper.
			float cover = max(cloud_overcast(), max(cumulus_weight * 0.6, stratocumulus_weight * 0.75) * smoothstep(-0.05, 0.10, EYEDIR.y));
			clouds = volumetric_clouds_enabled ? vec4(cloud_light.haze, 1.0) * cover : vec4(0.0);
		} else {
			clouds = march_all_clouds(EYEDIR, POSITION, FRAGCOORD.xy, cloud_light, AT_CUBEMAP_PASS ? 10 : cloud_steps);
		}
		COLOR = clouds.rgb;
		ALPHA = clouds.a;
	} else {
#endif
	vec3 sun_dir_to_sun = sun_dir;
	vec3 view_dir = EYEDIR;

	float pixel = max(length(fwidth(view_dir)), 0.0005);

	// Stars – only worked out at night, when they can be seen
	bool stars_visible = sun_dir.y < 0.0 && !AT_CUBEMAP_PASS;
	vec3 star_output = vec3(0.0);
	vec3 constellation_output = vec3(0.0);
	if (stars_visible) {
		vec3 star_uvw = get_star_uvm(view_dir, star_latitude, mod(sky_time * star_speed, 1.0));
		star_output = pow(textureLod(star_cubemap, star_uvw, 0.0).rgb, vec3(star_power));
		constellation_output = textureLod(star_constellation_cubemap, star_uvw, 0.0).rgb;
	}

	// Angular dots
	float sun_view_dot = dot(sun_dir_to_sun, view_dir);
	float sun_zenith_dot = sun_dir_to_sun.y;
	float view_zenith_dot = view_dir.y;

	float sun_view_dot01 = (sun_view_dot + 1.0) * 0.5;
	float sun_zenith_dot01 = (sun_zenith_dot + 1.0) * 0.5;

	// Sky gradients
	vec3 sun_zenith_color = texture(sun_zenith_gradient, vec2(sun_zenith_dot01, 0.5)).rgb;
	vec3 view_zenith_color = texture(view_zenith_gradient, vec2(sun_zenith_dot01, 0.5)).rgb;
	float vz_mask = pow(clamp(1.0 - view_zenith_dot, 0.0, 1.0), 4.0);

	vec3 sun_view_color = texture(sun_view_gradient, vec2(sun_zenith_dot01, 0.5)).rgb;
	float sv_mask = pow(clamp(sun_view_dot, 0.0, 1.0), 4.0);

	vec3 sky_output = sun_zenith_color + vz_mask * view_zenith_color + sv_mask * sun_view_color;
	sky_output *= get_night_dimming();
	float sun_height = get_sun_height();
	float dusk = get_dusk_amount(sun_height);
	if (dusk > 0.0) {
		sky_output = mix(sky_output, get_dusk_sky(view_dir), dusk);
	}
	float sun_side = 0.5 + 0.5 * dot(normalize(view_dir.xz + 0.0001), normalize(sun_dir.xz + 0.0001));

	// Sun disc
	bool make_round = !AT_CUBEMAP_PASS && dot(camera_forward, camera_forward) > 0.5;
	vec3 sun_view = make_round ? keep_round(view_dir, sun_dir) : view_dir;
	float sun_mask = get_sun_mask(sun_view, sun_radius, max(length(fwidth(sun_view)), 0.0005));
	// Low down the sun turns from white to deep orange
	vec3 low_sun = mix(vec3(1.0, 0.42, 0.10), vec3(1.0), smoothstep(-1.0, 13.0, sun_height));
	vec3 sun_output = sun_color * low_sun * sun_mask * (1.0 + sun_brightness);
	if (!AT_CUBEMAP_PASS) {
		// The glow around it is what makes it look bright: the disc can't get whiter than white
		float away = degrees(acos(clamp(dot(sun_view, sun_dir), -1.0, 1.0)));
		float glow = 0.26 * exp(-max(away - 1.5, 0.0) / 1.3) + 0.07 * exp(-away / 6.0);
		sun_output += sun_color * glow * sun_brightness * mix(vec3(1.0, 0.52, 0.20), vec3(1.0), smoothstep(0.0, 0.30, sun_dir.y));
	}
	sun_output *= smoothstep(-0.05, 0.05, sun_dir_to_sun.y);

	// Moon (no extra rotation – moon_dir already rotates via the node)
	vec3 moon_view = make_round ? keep_round(view_dir, moon_dir) : view_dir;
	float moon_mask = get_disc(moon_view, moon_dir, moon_radius, max(length(fwidth(moon_view)), 0.0005));
	vec3 moon_output = vec3(0.0);
	if (moon_mask > 0.0) {
		float moon_intersect = sphere_intersect(moon_view, moon_dir, moon_radius);
		vec3 moon_normal = normalize(moon_view * moon_intersect - moon_dir);
		float moon_ndotl = clamp(dot(moon_normal, sun_dir_to_sun), 0.0, 1.0);
		moon_output = moon_mask * moon_ndotl * exp2(moon_exposure) * get_moon_texture(moon_normal);
	}

	// Stars – hide behind sun/moon
	float star_mask = (1.0 - sun_mask) * (1.0 - moon_mask);
	float star_strength = (1.0 - sun_view_dot01) * clamp(-sun_zenith_dot, 0.0, 1.0);

	constellation_output *= star_constellation_color * star_mask * star_strength;
	star_output *= star_mask * exp2(star_exposure) * star_strength;

	// Fog
	vec3 fog_color = sun_zenith_color * get_night_dimming();
	if (dusk > 0.0) {
		fog_color = mix(fog_color, get_dusk_sky(normalize(vec3(view_dir.x, 0.1, view_dir.z))) * 0.7, dusk);
	}
	float fog_mask = fog_density * (1.0 - view_zenith_dot);
	sky_output = mix(sky_output, fog_color, clamp(fog_mask, 0.0, 1.0));

	// Cloud darkening
	float darkening = cloud_coverage;
#ifdef VOLUMETRIC_CLOUDS
	// Volumetric clouds cover the sun and sky themselves, so only overcast dims what's behind
	if (volumetric_clouds_enabled) {
		darkening = cloud_overcast() * 0.7;
	}
#endif
	sky_output *= mix(1.0, 0.15, darkening);
	sun_output  *= mix(1.0, 0.08, darkening);
	moon_output *= mix(1.0, 0.0,  darkening);
	star_output *= mix(1.0, 0.1,  darkening);

	// Cirrostratus
	if (cirrostratus_weight > 0.005) {
		float veil = get_cirrostratus(view_dir, POSITION, !AT_CUBEMAP_PASS);
		float towards_sun = clamp(sun_view_dot, 0.0, 1.0);
		float after_sunset = smoothstep(-0.16, 0.02, sun_dir.y);
		vec3 sunlight = get_sunlight(sun_height + 3.0, sun_side);
		// How much of the moon is lit
		float moon_phase = 0.5 - 0.5 * dot(sun_dir, moon_dir);
		vec3 moonlight = vec3(0.62, 0.74, 1.0) * smoothstep(0.0, 0.2, moon_dir.y) * moon_phase * moon_phase * (1.0 - after_sunset);

		vec3 veil_light = sunlight * (0.66 + 0.16 * pow(towards_sun, 5.0) + 0.45 * pow(towards_sun, 140.0));
		veil_light += moonlight * (0.012 + 0.10 * pow(clamp(dot(moon_dir, view_dir), 0.0, 1.0), 60.0));
		sky_output = mix(sky_output, veil_light, veil);
		if (!AT_CUBEMAP_PASS) {
			float strength = smoothstep(0.15, 0.80, cirrostratus_weight) * (1.0 - darkening);
			sky_output += (get_halo(view_dir, sun_dir) * sunlight * 0.75 + get_halo(view_dir, moon_dir) * moonlight * 0.10) * strength;
		}
		// The sun still shines through, but the stars hardly do
		sun_output *= 1.0 - veil * 0.15;
		moon_output *= 1.0 - veil * 0.5;
		star_output *= 1.0 - min(veil * 1.6, 0.95);
	}

	// Cirrus
	bool high_clouds_visible = !AT_CUBEMAP_PASS;
#ifdef VOLUMETRIC_CLOUDS
	// Don't work out what thick cloud is hiding
	high_clouds_visible = high_clouds_visible && CLOUD_COLOR.a < 0.98;
#endif
	float cirrus = cirrus_weight > 0.005 && high_clouds_visible ? get_cirrus(view_dir, POSITION) * smoothstep(0.0, 0.25, cirrus_weight) : 0.0;
	if (cirrus > 0.002) {
		// Ice lets sunlight straight through, so it glows around the sun
		float towards_sun = clamp(sun_view_dot, 0.0, 1.0);
		float glow = 0.25 * pow(towards_sun, 6.0) + 0.60 * pow(towards_sun, 60.0);
		// So high up that it catches the light well after sunset
		vec3 sunlight = get_sunlight(sun_height + 3.0, sun_side);
		float moonlight = clamp(moon_dir.y, 0.0, 1.0) * (0.03 + 0.10 * pow(clamp(dot(moon_dir, view_dir), 0.0, 1.0), 8.0));
		vec3 ice_light = sunlight * (0.86 + glow) + vec3(0.62, 0.74, 1.0) * moonlight * (1.0 - smoothstep(-0.16, 0.02, sun_dir.y));

		// The faint ring that ice crystals draw around the sun, 22 degrees out
		float ring = acos(clamp(sun_view_dot, -1.0, 1.0)) - 0.384;
		ice_light += sunlight * 0.22 * exp(-ring * ring * 2600.0) * smoothstep(0.05, 0.25, sun_dir.y);

		sky_output = mix(sky_output, ice_light, cirrus * 0.80);
	}

	// Final combine
	vec3 output = sky_output + sun_output + moon_output + star_output;
#ifdef VOLUMETRIC_CLOUDS
	// Clouds go in front of everything in the sky, lowest last
	if (volumetric_clouds_enabled && high_clouds_visible) {
		vec4 alto = get_altocumulus(view_dir, POSITION, cloud_light);
		output = output * (1.0 - alto.a) + alto.rgb;
	}
	output = output * (1.0 - CLOUD_COLOR.a) + CLOUD_COLOR.rgb;
#endif
	COLOR = output * light_multiplier;
#ifdef VOLUMETRIC_CLOUDS
	}
#endif
}
