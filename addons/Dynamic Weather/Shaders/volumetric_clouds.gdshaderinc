// Volumetric clouds, raymarched through a layer of sky that bends down towards
// the horizon with the curve of the planet.
//
// Three cloud types share one raymarch, so having several at once costs no more
// than having one:
//   Stratus       low, thin sheet with holes
//   Stratocumulus low, lumpy rolls with bright gaps between them
//   Cumulus       separate puffy heaps with flat bases
//   Nimbostratus  deep, dark layer covering the whole sky
//
// Shared code: include this from a sky shader and call march_clouds().

group_uniforms VolumetricClouds;
uniform bool volumetric_clouds_enabled = true;
/// How much of each cloud type is in the sky. Set by the weather system.
uniform float cumulus_weight : hint_range(0.0, 1.0) = 0.0;
uniform float stratus_weight : hint_range(0.0, 1.0) = 0.0;
uniform float stratocumulus_weight : hint_range(0.0, 1.0) = 0.0;
uniform float nimbo_weight : hint_range(0.0, 1.0) = 0.0;
/// Height of the lowest cloud bases, in metres.
uniform float cloud_base_height = 900.0;
/// Height from the lowest bases to the tallest possible tops, in metres.
uniform float cloud_thickness = 1900.0;
/// How solid the clouds look. Higher = thicker, harder edges.
uniform float cloud_density : hint_range(0.0, 0.1) = 0.03;
/// Size of the cloud heaps, in metres. Bigger number = bigger clouds, further apart.
uniform float cloud_coverage_size = 14000.0;
/// Size of the billows on each cloud, in metres.
uniform float cloud_shape_size = 2400.0;
/// How much the small wisps eat into the edges.
uniform float cloud_detail_strength : hint_range(0.0, 1.0) = 0.45;
/// Most samples taken through the clouds. More = smoother but slower. Set by the quality setting.
uniform int cloud_steps : hint_range(8, 128) = 48;
/// Samples taken towards the sun for shadows. Set by the quality setting.
uniform int cloud_light_steps : hint_range(1, 8) = 3;
/// Adds small lumps and wisps, and finer shadows between them. Set by the quality setting.
uniform bool cloud_fine_detail = false;
/// Show the real cloud shapes in reflections. Costs a lot. Set by the quality setting.
uniform bool clouds_in_reflections = false;
/// Clouds fade into the sky at this distance, in metres.
uniform float cloud_max_distance = 28000.0;
/// How far the wind has carried the clouds, in metres. Set by skybox_controller.gd.
uniform vec2 cloud_wind_offset = vec2(0.0);
/// Which way the wind blows. The rolls of stratocumulus lie across it. Set by skybox_controller.gd.
uniform vec2 cloud_wind_direction = vec2(0.7071, 0.7071);

group_uniforms VolumetricCloudLight;
/// Brightness of sunlight on the clouds.
uniform float cloud_sun_brightness : hint_range(0.0, 4.0) = 1.1;
/// Brightness of the soft light coming from the rest of the sky.
uniform float cloud_sky_brightness : hint_range(0.0, 4.0) = 1.0;
/// Brightness of moonlight on the clouds.
uniform float cloud_moon_brightness : hint_range(0.0, 0.5) = 0.03;
/// How dark the shaded parts get. Higher = stormier.
uniform float cloud_shadow_strength : hint_range(0.0, 2.0) = 0.8;
/// How much light the moon gives: 0 = new moon, 1 = full moon. Set by skybox_controller.gd.
uniform float moon_brightness : hint_range(0.0, 1.0) = 1.0;
/// 1 while lightning is flashing. Set by skybox_controller.gd.
uniform float lightning_flash : hint_range(0.0, 1.0) = 0.0;
/// Where the lightning is. The clouds there light up most. Set by skybox_controller.gd.
uniform vec3 lightning_dir = vec3(0.0, 1.0, 0.0);

group_uniforms StormCloud;
/// 0 = no storm cloud, 1 = fully there. Set by skybox_controller.gd.
uniform float storm_cloud_strength : hint_range(0.0, 1.0) = 0.0;
/// Where it stands (x and z, in metres). Set by skybox_controller.gd.
uniform vec2 storm_cloud_position = vec2(0.0);
/// Which way the wind drags its top. Set by skybox_controller.gd.
uniform vec2 storm_cloud_wind = vec2(1.0, 0.0);
/// A different value gives a differently shaped cloud. Set by skybox_controller.gd.
uniform vec2 storm_cloud_seed = vec2(0.0);
/// How far the billows have climbed, in metres. Set by skybox_controller.gd.
uniform float storm_cloud_rise = 0.0;
/// Lightning inside the cloud. Set by skybox_controller.gd.
uniform float storm_cloud_flash : hint_range(0.0, 1.0) = 0.0;
/// Height from its base to its top, in metres.
uniform float storm_cloud_height = 9500.0;
/// Half the width of the tower, in metres. The top spreads to more than twice this.
uniform float storm_cloud_radius = 3800.0;

group_uniforms CloudNoise;
uniform sampler3D cloud_shape_noise : filter_linear_mipmap, repeat_enable;
uniform sampler3D cloud_detail_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_coverage_noise : filter_linear_mipmap, repeat_enable;
group_uniforms;

const float PLANET_RADIUS = 6360000.0;

struct CloudLight {
	vec3 direction;   // towards the sun, or the moon at night
	vec3 color;
	vec3 sky;         // soft light from above
	vec3 haze;        // colour that far clouds fade into on overcast days
};

float remap01(float v, float low, float high) {
	return clamp((v - low) / (high - low), 0.0, 1.0);
}

// 0 = open sky, 1 = the whole sky is covered
float cloud_overcast() {
	return clamp(max(nimbo_weight * 1.3, max(stratus_weight * 1.1 - 0.1, stratocumulus_weight * 0.5 - 0.15)), 0.0, 1.0);
}

// Distance along the ray to a given height, allowing for the planet's curve.
float distance_to_height(float dir_y, float height) {
	float curve = 2.0 * height * (1.0 - dir_y * dir_y) / PLANET_RADIUS;
	return 2.0 * height / (dir_y + sqrt(dir_y * dir_y + curve));
}

// The way the wind high up drags the top of a storm cloud. It differs from the wind below.
vec2 storm_top_direction() {
	return vec2(storm_cloud_wind.x * 0.34 - storm_cloud_wind.y * 0.94, storm_cloud_wind.x * 0.94 + storm_cloud_wind.y * 0.34);
}

// Beyond this distance (metres) the thin layers turn into flat pictures. There they are
// only a pixel or two thick, too thin to find with steps.
const float SHEETS_FLAT_FROM = 6000.0;
const float SHEETS_FLAT_AT = 10000.0;

// How thick the thin layers are here, 0 to 1. "map" is the big map of the sky.
float stratus_amount(float map) {
	return remap01(map, mix(0.80, -0.15, stratus_weight), mix(1.20, 0.35, stratus_weight));
}

float stratocumulus_amount(vec2 ground, float map, float lod, out vec2 turned) {
	float with_wind = dot(ground, cloud_wind_direction);
	float across = dot(ground, vec2(-cloud_wind_direction.y, cloud_wind_direction.x));
	// While the layer forms, only its broad shapes show: soft patches instead of crumbs
	lod = max(lod, 4.5 * (1.0 - smoothstep(0.15, 0.75, stratocumulus_weight)));
	// Bend the rolls a little, or they would look like corduroy
	with_wind += (map - 0.5) * 2000.0;
	float rolls = textureLod(cloud_coverage_noise, vec2(with_wind / 4000.0, across / 8500.0) + 0.23, lod).r;
	// Turned at an odd angle, so the pattern doesn't repeat in visible rows
	turned = vec2(across * 0.85 - with_wind * 0.53, across * 0.53 + with_wind * 0.85);
	float lumps = textureLod(cloud_coverage_noise, turned / vec2(3100.0, 2700.0) + map * 0.35, lod).r;
	return remap01(rolls * 0.52 + lumps * 0.48 + (map - 0.5) * 0.25,
			mix(0.80, 0.15, stratocumulus_weight), mix(1.05, 0.62, stratocumulus_weight));
}

// How much room there is for cloud here, before the billows are carved out.
// This is what makes each cloud type different: x = fill, y = thickness of the cloud.
// h is the height inside the cloud layer: 0 = lowest base, 1 = highest top.
vec2 cloud_envelope(vec2 ground, float h, float lod, float nearby, out bool below_sheet) {
	below_sheet = false;
	// A map of the sky seen from above
	float map = textureLod(cloud_coverage_noise, ground / cloud_coverage_size, lod).r;
	vec2 result = vec2(0.0, 1.0);

	// A storm swallows the small clouds around it, so it never cuts through them
	float room = 1.0;
	if (storm_cloud_strength > 0.01) {
		vec2 along = storm_top_direction();
		float away = length(ground - cloud_wind_offset - storm_cloud_position + along * storm_cloud_radius * 0.6);
		// The edge follows the clouds themselves, so they shrink instead of being cut
		room = smoothstep(2.0, 3.3, away / storm_cloud_radius + (map - 0.5) * 1.2);
		room = mix(1.0, room, storm_cloud_strength);
	}

	// Cumulus: flat base, rounded top. The middle of a heap grows taller than its edge.
	float amount = remap01(map, mix(0.70, 0.24, cumulus_weight), mix(0.98, 0.70, cumulus_weight));
	amount = max(amount - lod * 0.03, 0.0) * smoothstep(0.0, 0.05, cumulus_weight) * room;
	float top = mix(0.35, 0.90, amount);
	float fill = smoothstep(0.12, 0.18, h) * (1.0 - smoothstep(mix(0.12, top, 0.4), top, h));
	// Let it fade out at the edges. A cloud that is just forming is nothing but edge, so
	// it starts as thin mist and thickens, instead of popping up as a hard white dot.
	fill *= mix(0.55, 0.85, amount) * smoothstep(0.03, 0.24, amount);
	float body = smoothstep(0.06, 0.42, amount) * smoothstep(0.0, 0.25, cumulus_weight);
	result = vec2(fill, mix(0.05, 1.0, body));

	// Stratus: thin, low and smooth. Holes open up as it clears.
	if (nearby > 0.0 && stratus_weight > 0.01 && h < 0.24) {
		amount = stratus_amount(map);
		fill = smoothstep(0.0, 0.04, h) * (1.0 - smoothstep(0.08, 0.24, h)) * amount * 1.25 * room * nearby;
		below_sheet = amount > 0.30;     // thinner than this never becomes visible
		result = fill > result.x ? vec2(fill, 0.7) : result;
	}

	// Stratocumulus: rolls across the wind, broken into lumps. Thicker in the middle of
	// each lump, thin at its edges, so light shines through between them.
	if (nearby > 0.0 && stratocumulus_weight > 0.01 && h < 0.33) {
		vec2 turned;
		amount = stratocumulus_amount(ground, map, 0.0, turned);
		below_sheet = below_sheet || amount > 0.0;
		float low = 0.0;
		if (cloud_fine_detail) {
			// Break the big lumps up into smaller ones that also hang down unevenly
			float small = textureLod(cloud_coverage_noise, turned.yx / vec2(1250.0, 1050.0) + 0.41, 0.0).r - 0.5;
			amount = clamp(amount + (small * 0.42 + 0.17) * smoothstep(0.0, 0.18, amount), 0.0, 1.0);
			low = clamp(0.5 - small * 1.4, 0.0, 1.0) * 0.045;
		}
		float top = mix(0.09, 0.32, amount);
		fill = smoothstep(0.015 + low, 0.055 + low, h) * (1.0 - smoothstep(top * 0.55, top, h));
		fill *= mix(0.45, 0.95, amount) * smoothstep(0.0, 0.12, amount) * room * nearby;
		result = fill > result.x ? vec2(fill, 0.9 * mix(0.10, 1.0, smoothstep(0.0, 0.30, amount) * smoothstep(0.05, 0.50, stratocumulus_weight))) : result;
	}

	// Nimbostratus: deep and solid, with a slightly uneven base
	if (nimbo_weight > 0.01) {
		amount = remap01(map, mix(0.75, -0.60, nimbo_weight), mix(1.15, 0.10, nimbo_weight));
		float base = (1.0 - map) * 0.09;
		fill = smoothstep(base, base + 0.10, h) * (1.0 - smoothstep(0.55, 1.0, h)) * amount;
		result = fill > result.x ? vec2(fill, 1.3) : result;
	}
	return result;
}

// How much cloud is at this point: 0 = clear air, 1 = solid.
// "gap" is 0 at the cloud and 1 or more in clear air, so the march knows how
// carefully it has to go.
float cloud_density_at(vec3 p, float h, float lod, float nearby, bool detailed, out float gap) {
	vec2 ground = p.xz + cloud_wind_offset;
	bool below_sheet;
	vec2 envelope = cloud_envelope(ground, h, lod, nearby, below_sheet);
	gap = below_sheet ? 1.0 : 2.0;     // 2 = nothing thin above or below either
	if (envelope.x < 0.01) {
		return 0.0;
	}

	// Carve the billows
	vec3 q = vec3(ground.x, p.y, ground.y);
	float shape = textureLod(cloud_shape_noise, q / cloud_shape_size, lod).r;
	// Far away the billows are smaller than a pixel. Flatten them, or they turn to dots.
	shape = mix(shape, 0.62, clamp(lod * 0.42 - 0.25, 0.0, 0.75));
	gap = max(1.0 - envelope.x - shape, 0.0);
	float density = remap01(shape, 1.0 - envelope.x, 1.0);
	if (density <= 0.0) {
		return 0.0;
	}

	// Small wisps eat into the thin outer parts
	if (detailed) {
		float detail = textureLod(cloud_detail_noise, q / (cloud_shape_size * 0.16), lod).r;
		density = remap01(density, (1.0 - detail) * cloud_detail_strength, 1.0);
		if (cloud_fine_detail && density > 0.0 && lod < 1.5) {
			// Tiny wisps along the edges. Further away they are too small to see.
			float wisps = textureLod(cloud_detail_noise, q / (cloud_shape_size * 0.05) + 0.31, lod).r;
			density = remap01(density, (1.0 - wisps) * 0.30 * (1.0 - density) * (1.0 - lod / 1.5), 1.0);
		}
	}
	return density * envelope.y;
}

// How strongly light keeps going in its own direction. This gives clouds
// near the sun their bright edges.
float phase(float cos_angle, float g) {
	float k = 1.0 + g * g - 2.0 * g * cos_angle;
	return (1.0 - g * g) / (k * sqrt(k));
}

// How much cloud the light passes through before it reaches this point.
float shadow_depth(vec3 p, float h, vec3 to_light, float lod, float nearby) {
	// Short first steps catch the shadows between small lumps
	float reach = cloud_thickness * (cloud_fine_detail ? 0.024 : 0.05);
	float travelled = 0.0;
	float depth = 0.0;
	float unused;
	for (int i = 0; i < cloud_light_steps; i++) {
		float middle = travelled + reach * 0.5;
		float light_h = h + to_light.y * middle / cloud_thickness;
		if (light_h > 1.0) {
			break;
		}
		depth += cloud_density_at(p + to_light * middle, light_h, lod + 1.0, nearby, false, unused) * reach;
		travelled += reach;
		reach *= 2.0;
	}
	return depth * cloud_density * cloud_shadow_strength * (cloud_fine_detail ? 1.45 : 1.0);
}

// Stratus and stratocumulus far away, as a flat picture. The noise is read at the size
// a pixel has out there, so it stays smooth all the way to the horizon.
float sheet_amount(vec2 ground, float footprint) {
	float map = textureLod(cloud_coverage_noise, ground / cloud_coverage_size, log2(max(footprint / 27.0, 1.0))).r;
	float amount = 0.0;
	if (stratus_weight > 0.01) {
		amount = stratus_amount(map) * 0.8;
	}
	if (stratocumulus_weight > 0.01) {
		vec2 unused;
		float lumps = stratocumulus_amount(ground, map, log2(max(footprint / 7.0, 1.0)), unused);
		amount = max(amount, lumps * smoothstep(0.0, 0.12, lumps));
	}
	return amount;
}

vec4 get_far_sheets(vec3 ray_dir, vec3 camera, float base, CloudLight light, out float t) {
	t = distance_to_height(ray_dir.y, base + cloud_thickness * 0.12);
	float strength = smoothstep(SHEETS_FLAT_FROM, SHEETS_FLAT_AT, t);
	if (strength <= 0.0 || t > cloud_max_distance || max(stratus_weight, stratocumulus_weight) < 0.01) {
		return vec4(0.0);
	}
	vec2 ground = camera.xz + ray_dir.xz * t + cloud_wind_offset;
	// A pixel covers a long, narrow strip of the layer. Take something in between.
	float footprint = t * 0.0035 / sqrt(max(ray_dir.y, 0.02));
	float amount = sheet_amount(ground, footprint);
	if (storm_cloud_strength > 0.01) {
		float away = length(camera.xz + ray_dir.xz * t - storm_cloud_position) / storm_cloud_radius;
		amount *= mix(1.0, smoothstep(2.0, 3.3, away), storm_cloud_strength);
	}
	float towards_light = sheet_amount(ground + light.direction.xz * 420.0, footprint);
	float shade = exp(-(amount * 0.9 + towards_light * 1.1));
	vec3 color = light.color * (0.12 + 0.62 * shade) + light.sky * 0.62;
	color += vec3(0.75, 0.85, 1.0) * lightning_flash * 0.4;
	// The lower the view, the more cloud it passes through
	float opacity = 1.0 - exp(-amount * amount * 5.0 / max(ray_dir.y * 2.0, 0.12));
	opacity *= strength;
	return vec4(color * opacity, opacity);
}

// Returns the cloud colour (already multiplied by its opacity) and the opacity, and
// in "far" how far away the cloud is.
vec4 march_clouds(vec3 ray_dir, vec3 camera, vec2 pixel, CloudLight light, int max_steps, out float far) {
	far = 0.0;
	if (!volumetric_clouds_enabled || max(max(cumulus_weight, stratocumulus_weight), max(stratus_weight, nimbo_weight)) < 0.01) {
		return vec4(0.0);
	}

	// On overcast days the horizon is grey haze, not a strip of blue sky
	float overcast = cloud_overcast();
	vec4 haze = vec4(light.haze, 1.0) * overcast;
	if (ray_dir.y < 0.01) {
		return haze;
	}

	// The part of the ray that is inside the cloud layer
	float base = max(cloud_base_height - camera.y, 50.0);
	// Heaps never reach the very bottom or the very top of the layer. With only those there is
	// a fifth less to search.
	bool only_heaps = max(max(stratus_weight, stratocumulus_weight), nimbo_weight) < 0.01;
	float start = distance_to_height(ray_dir.y, base + (only_heaps ? cloud_thickness * 0.12 : 0.0));
	// Stratus and stratocumulus are thin, so with only those there is less to search
	float tallest = max(cumulus_weight, nimbo_weight) < 0.01 ? cloud_thickness * 0.34 : cloud_thickness * (only_heaps ? 0.90 : 1.0);
	float end = min(distance_to_height(ray_dir.y, base + tallest), cloud_max_distance);
	if (max(cumulus_weight, nimbo_weight) < 0.01) {
		end = min(end, SHEETS_FLAT_AT);    // the rest is flat, see get_far_sheets
	}
	if (start >= end) {
		float sheets_far;
		vec4 far_sheets = get_far_sheets(ray_dir, camera, base, light, sheets_far);
		if (far_sheets.a < 0.001) {
			return haze * smoothstep(0.10, 0.01, ray_dir.y);
		}
		far = sheets_far;
		return mix(haze, far_sheets, 1.0 - smoothstep(cloud_max_distance * 0.25, cloud_max_distance * 0.85, sheets_far));
	}

	// Looking straight up is a short trip, so it needs fewer steps
	// A closed storm layer has no gaps to look through, so it needs fewer too.
	float closed = smoothstep(0.55, 0.85, nimbo_weight);
	max_steps = int(float(max_steps) * mix(1.0, 0.8, closed));
	int steps = clamp(int((end - start) / 90.0), max_steps / 2, max_steps);
	float stop_at = mix(0.03, 0.05, closed);   // when so little shows through that we can stop
	float long_step = (end - start) / float(steps);
	// Inside a cloud, never step further than the light can reach
	float short_step = min(long_step * 0.4, cloud_fine_detail ? 14.0 + start * 0.0045 : 20.0 + start * 0.006);
	// Start each pixel at a slightly different depth, so the steps don't show as bands
	float jitter = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
	float t = start + short_step * jitter;
	float step_size = 0.0;    // the last step
	int careful = 0;          // how many more short steps to take
	bool sheets = max(stratus_weight, stratocumulus_weight) > 0.01;
	float unused;
	float curve = (1.0 - ray_dir.y * ray_dir.y) / (2.0 * PLANET_RADIUS);

	float cos_angle = dot(ray_dir, light.direction);
	float glow = mix(phase(cos_angle, -0.15), min(phase(cos_angle, 0.7), 3.0), 0.35);
	float soft_glow = mix(1.0, phase(cos_angle, 0.3), 0.5);
	float near_bolt = clamp(dot(ray_dir, lightning_dir), 0.0, 1.0);
	vec3 flash = vec3(0.75, 0.85, 1.0) * lightning_flash * (0.35 + 0.6 * pow(near_bolt, 4.0) + 1.6 * pow(near_bolt, 40.0));

	vec3 color = vec3(0.0);
	float distance_sum = 0.0;
	float transmittance = 1.0;   // how much of the sky behind still shows through
	int cloud_samples = 0;
	float depth = 0.0;

	for (int i = 0; i < steps * 3 && t < end; i++) {
		float height = ray_dir.y * t + curve * t * t;
		float h = (height - base) / cloud_thickness;
		vec3 p = vec3(camera.x + ray_dir.x * t, base + camera.y + h * cloud_thickness, camera.z + ray_dir.z * t);
		float lod = clamp(log2(t / 6000.0), 0.0, 3.0);
		float nearby = 1.0 - smoothstep(SHEETS_FLAT_FROM, SHEETS_FLAT_AT, t);

		float gap;
		float density = cloud_density_at(p, h, lod, nearby, true, gap);
		if (density > 0.0 && step_size > short_step * 1.5) {
			// Walked into a cloud with a big step. Go back and find its edge with small ones.
			t -= step_size - short_step * (0.5 + jitter);
			careful = int(step_size / short_step) + 1;
			step_size = short_step;
			continue;
		}
		if (density > 0.0) {
			// Thin mist hardly shows, so don't spend as much on it
			float solid = clamp(density * 9.0, 0.0, 1.0);
			step_size = short_step * mix(1.9, 1.0, solid);
			float absorbed = 1.0 - exp(-density * cloud_density * step_size);

			// Direct light, plus light that has bounced around inside the cloud
			// Shadows change slowly along the ray, so work them out for every other step
			if (cloud_samples % (solid < 0.35 ? 4 : 2) == 0) {
				if (closed > 0.99) {
					// Inside one big layer the shadow mostly depends on the height, so a
					// single look towards the light is enough to shape the billows
					float above = cloud_density_at(p + light.direction * 240.0,
							h + light.direction.y * 240.0 / cloud_thickness, lod + 1.0, nearby, false, unused);
					depth = (1.0 - h) * cloud_thickness * cloud_density * cloud_shadow_strength
							* (0.06 + 0.40 * above);
				} else {
					depth = shadow_depth(p, h, light.direction, lod, nearby);
				}
			}
			cloud_samples++;
			float direct = exp(-depth) * glow * 0.7 + exp(-depth * 0.22) * soft_glow * 0.42;
			// Soft light from above reaches the tops more than the bases
			float open_sky = mix(0.30, 1.0, smoothstep(0.0, 0.85, h)) * mix(1.0, 0.55, nimbo_weight);

			vec3 lit = light.color * direct + light.sky * open_sky + flash * (0.35 + 0.65 * density);
			color += transmittance * absorbed * lit;
			distance_sum += transmittance * absorbed * t;
			transmittance *= 1.0 - absorbed;
			if (transmittance < stop_at) {
				color /= 1.0 - transmittance;   // count the little that is left as cloud
				distance_sum /= 1.0 - transmittance;
				transmittance = 0.0;
				break;   // nothing behind this is visible any more
			}
		} else {
			// Hurry through clear air, but slow down near a cloud. Every pixel has to find
			// the same clouds: if some jump over a thin one, it looks like a checkerboard.
			float furthest = long_step;
			if (sheets && nearby > 0.0 && h < 0.34) {
				// These layers are thin: never drop further than this many metres at once,
				// or whole rows of pixels step right over them
				furthest = min(long_step, (gap < 1.5 ? 24.0 : 42.0) / max(ray_dir.y + 2.0 * curve * t, 0.01));
			}
			step_size = careful > 0 ? short_step : clamp(gap * 550.0, short_step, max(furthest, short_step));
		}
		careful--;
		t += step_size;
	}

	// The flat far part of the thin layers goes behind
	float sheets_far;
	vec4 far_sheets = get_far_sheets(ray_dir, camera, base, light, sheets_far);
	color += transmittance * far_sheets.rgb;
	distance_sum += transmittance * far_sheets.a * sheets_far;
	transmittance *= 1.0 - far_sheets.a;

	float opacity = 1.0 - transmittance;
	far = opacity < 0.001 ? 0.0 : distance_sum / opacity;
	if (opacity < 0.001) {
		return haze * smoothstep(0.10, 0.01, ray_dir.y);
	}
	// Fade far clouds into the haze instead of cutting them off
	float fade = 1.0 - smoothstep(cloud_max_distance * 0.25, cloud_max_distance * 0.85, distance_sum / opacity);
	return mix(haze, vec4(color, opacity), fade);
}

// ── Cumulonimbus: one huge storm cloud, up to 10 km tall ─────────
// It stands outside the layer above, so it gets its own march, only for the rays
// that can hit it. skybox_controller.gd moves it across the sky.

// The smaller of two distances, but blended where they meet, so there is no crease.
float smooth_min(float a, float b, float blend) {
	float k = clamp(0.5 + 0.5 * (b - a) / blend, 0.0, 1.0);
	return mix(b, a, k) - blend * k * (1.0 - k);
}

// How far p is from the outside of the cloud, in metres. Below 0 = inside.
float storm_shape(vec3 p, float h, float anvil) {
	float r = storm_cloud_radius;
	// Winds high up blow another way than those below, so the top leans off to one side
	vec2 along = storm_top_direction();
	vec2 across = vec2(-along.y, along.x);
	// Pull it out of round, differently for every storm
	// Use only the broad shapes of the noise: fine ones would tear off loose pieces
	vec2 spot = (p.xz + storm_cloud_seed + p.y * 0.35) / 26000.0;
	float bend = textureLod(cloud_coverage_noise, spot, 5.0).r - 0.5;
	vec2 ground = p.xz + vec2(bend, -bend) * r * 1.3 - along * r * mix(0.25, 0.80, fract(storm_cloud_seed.x * 0.0131)) * h;
	float bumps = textureLod(cloud_coverage_noise, (p.zx + storm_cloud_seed + p.y * 0.6) / 19000.0, 3.0).r - 0.5;
	ground += vec2(bumps, bumps) * r * 0.55;

	// Every storm has its own proportions. These four are random, from 0 to 1.
	vec4 own = fract(storm_cloud_seed.xyxy * vec4(0.0173, 0.0211, 0.0297, 0.0337));

	// The main tower, and two younger ones growing beside it
	float tower = length(ground) - r * (1.05 - 0.30 * h);
	float height = mix(0.38, 0.74, own.x);
	float side = clamp(h / height, 0.0, 1.0);
	float second = length(ground + along * r * mix(0.80, 1.25, own.y) - across * r * 0.35) - r * mix(0.60, 0.85, own.z) * sqrt(1.0 - side * side);
	second += smoothstep(height - 0.05, height + 0.05, h) * r;
	// The third can stand on either side
	height = mix(0.16, 0.50, own.w);
	side = clamp(h / height, 0.0, 1.0);
	float third = length(ground + along * r * mix(-1.45, 1.80, step(0.4, own.z)) + across * r * mix(-0.4, 0.4, own.x)) - r * mix(0.45, 0.75, own.y) * sqrt(1.0 - side * side);
	third += smoothstep(height - 0.05, height + 0.05, h) * r;
	float d = smooth_min(tower, smooth_min(second, third, r * 0.45), r * 0.45);

	// At the top it hits warmer air, can't rise any further and spreads out: the anvil.
	// The wind stretches it into a long wedge.
	if (anvil > 0.0) {
		vec2 top = vec2(dot(ground, along), dot(ground, across));
		top.x = top.x > 0.0 ? top.x * mix(0.36, 0.62, own.w) : top.x * 0.85;
		d = smooth_min(d, mix(r * 0.6, length(top) - r * 1.35, anvil), r * 0.3);
	}
	return d;
}

// p is measured from the middle of the base. Returns the density, and in "gap" how
// far it is to the cloud when p is outside.
float storm_density_at(vec3 p, float h, float lod, bool detailed, out float gap) {
	float anvil = smoothstep(0.74, 0.88, h);
	float outside = storm_shape(p, clamp(h, 0.0, 1.0), anvil);
	gap = outside - storm_cloud_radius * 0.15;
	if (gap > 0.0 || h > 1.0) {
		return 0.0;
	}
	vec3 q = vec3(p.x + storm_cloud_seed.x, p.y, p.z + storm_cloud_seed.y);

	// Under the cloud: curtains of rain that reach the ground
	if (h < 0.0) {
		float streaks = textureLod(cloud_coverage_noise, q.xz / 9000.0, 1.0).r;
		return 0.022 * smoothstep(0.0, -0.55, outside / storm_cloud_radius) * smoothstep(0.20, 0.70, streaks);
	}

	float fill = clamp(0.28 - outside / storm_cloud_radius * 1.9, 0.0, 0.96);
	fill *= smoothstep(0.0, 0.012, h) * (1.0 - smoothstep(0.90, 1.0, h));
	// Big bulges with smaller ones on them, like a cauliflower. The anvil is flat and smooth.
	vec3 squash = vec3(mix(1.0, 0.6, anvil), mix(1.0, 2.6, anvil), mix(1.0, 0.6, anvil));
	// The billows boil upwards, the small ones faster than the big ones. That keeps
	// changing the outline. The speed must be the same at every height, or the
	// billows would be stretched further and further.
	float rise = storm_cloud_rise;
	float shape = textureLod(cloud_shape_noise, (q * squash - vec3(0.0, rise * 0.55, 0.0)) / 6800.0, lod).r * 0.62
			+ textureLod(cloud_shape_noise, (q * squash - vec3(0.0, rise, 0.0)) / 2300.0 + 0.37, lod).r * 0.38;
	float density = remap01(shape, 1.0 - fill, mix(1.0 - fill * 0.35, 1.0, anvil));
	if (density <= 0.0) {
		return 0.0;
	}
	if (detailed) {
		float detail = textureLod(cloud_detail_noise, (q - vec3(0.0, rise * 1.3, 0.0)) / 900.0, lod).r;
		density = remap01(density, (1.0 - detail) * mix(0.42, 0.25, anvil), 1.0);
	}
	return density * mix(1.0, 0.13, anvil);
}

// Like march_clouds. "far" returns how far away the cloud is.
vec4 march_storm_cloud(vec3 ray_dir, vec3 camera, vec2 pixel, CloudLight light, int max_steps, out float far) {
	far = 1.0e9;
	if (storm_cloud_strength < 0.01 || ray_dir.y < 0.0) {
		return vec4(0.0);
	}
	// Where the ray goes through the cylinder around the cloud
	vec2 centre = storm_cloud_position + storm_top_direction() * storm_cloud_radius * 0.9;
	vec2 from = camera.xz - centre;
	float around = storm_cloud_radius * 3.4;
	float a = max(dot(ray_dir.xz, ray_dir.xz), 0.00001);
	float b = dot(from, ray_dir.xz);
	float c = dot(from, from) - around * around;
	float d = b * b - a * c;
	if (d <= 0.0) {
		return vec4(0.0);
	}
	d = sqrt(d);
	float t = max((-b - d) / a, 0.0);
	float end = min((-b + d) / a, (cloud_base_height + storm_cloud_height - camera.y) / max(ray_dir.y, 0.0001));
	if (t >= end) {
		return vec4(0.0);
	}

	float jitter = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
	float cos_angle = dot(ray_dir, light.direction);
	float glow = mix(1.0, min(phase(cos_angle, 0.6), 3.0), 0.30);
	vec3 color = vec3(0.0);
	float distance_sum = 0.0;
	float transmittance = 1.0;
	float unused;
	t += 200.0 * jitter;

	for (int i = 0; i < max_steps * 2 && t < end; i++) {
		vec3 p = camera + ray_dir * t - vec3(storm_cloud_position.x, cloud_base_height, storm_cloud_position.y);
		float h = p.y / storm_cloud_height;
		float lod = clamp(log2(t / 9000.0), 0.0, 2.5);
		float gap;
		float density = storm_density_at(p, h, lod, true, gap);
		// Clear air: jump towards the cloud. Inside: small steps, larger far away.
		float step_size = clamp(t * 0.011, 70.0, 260.0);
		if (gap > 0.0) {
			t += clamp(gap * 0.75, 200.0, 1400.0);
			continue;
		}
		if (density <= 0.0) {
			t += step_size * 1.6;
			continue;
		}
		// The rain below is thin, so it can go faster there
		if (h < 0.0) {
			step_size = 500.0;
		}

		// Thin edges take finer steps, or they would look grainy
		step_size *= mix(0.45, 1.0, clamp(density * 6.0, 0.0, 1.0));
		float absorbed = 1.0 - exp(-density * 0.022 * step_size);
		float depth = 0.0;
		if (h >= 0.0) {
			depth = storm_density_at(p + light.direction * 260.0, h + light.direction.y * 260.0 / storm_cloud_height, lod + 1.0, false, unused) * 1.9
					+ storm_density_at(p + light.direction * 900.0, h + light.direction.y * 900.0 / storm_cloud_height, lod + 1.5, false, unused) * 1.6
					+ storm_density_at(p + light.direction * 2400.0, h + light.direction.y * 2400.0 / storm_cloud_height, lod + 2.0, false, unused) * 2.0;
		} else {
			depth = 4.0;
		}
		float direct = exp(-depth * 1.3) * glow * 0.85 + exp(-depth * 0.35) * 0.30;
		// The top is in the open, the base is under kilometres of cloud
		float open_sky = mix(0.10, 0.80, smoothstep(0.0, 0.85, h)) * mix(1.0, 0.60, density);
		// Sunlight reaches the sides, but hardly the parts low down
		direct *= mix(0.10, 0.92, smoothstep(0.0, 0.62, h));

		vec3 lit = light.color * direct + light.sky * open_sky;
		// The anvil is thin ice: it lets part of the light through instead of throwing it back
		lit *= mix(1.0, mix(0.62, 0.80, clamp(density * 9.0, 0.0, 1.0)), smoothstep(0.74, 0.90, h));
		// Lightning deep inside makes the middle glow
		float from_flash = length(p - vec3(0.0, storm_cloud_height * 0.30, 0.0));
		lit += vec3(0.72, 0.80, 1.0) * storm_cloud_flash * (9.0 * exp(-from_flash / 1100.0) + 0.45 * exp(-from_flash / 3500.0));

		color += transmittance * absorbed * lit;
		distance_sum += transmittance * absorbed * t;
		transmittance *= 1.0 - absorbed;
		if (transmittance < 0.04) {
			color /= 1.0 - transmittance;
			distance_sum /= 1.0 - transmittance;
			transmittance = 0.0;
			break;
		}
		t += step_size;
	}

	float opacity = 1.0 - transmittance;
	if (opacity < 0.001) {
		return vec4(0.0);
	}
	far = distance_sum / opacity;
	// The air in between makes far clouds paler and bluer
	vec3 air = light.sky * 0.8 + light.color * 0.10;
	color = mix(color, air * opacity, 1.0 - exp(-far / 60000.0));
	return vec4(color, opacity) * storm_cloud_strength;
}

// Both together: whatever is nearer goes in front.
vec4 march_all_clouds(vec3 ray_dir, vec3 camera, vec2 pixel, CloudLight light, int max_steps) {
	float layer_far;
	vec4 layer = march_clouds(ray_dir, camera, pixel, light, max_steps, layer_far);
	// Under a closed storm layer you are below the cloud and can't see its sides
	if (!volumetric_clouds_enabled || storm_cloud_strength < 0.01 || (layer.a > 0.98 && nimbo_weight > 0.6)) {
		return layer;
	}
	float storm_far;
	vec4 storm = march_storm_cloud(ray_dir, camera, pixel, light, max_steps, storm_far);
	// Where both are about as far away they mix. A hard choice would show as a cut line.
	vec4 storm_first = vec4(storm.rgb + layer.rgb * (1.0 - storm.a), storm.a + layer.a * (1.0 - storm.a));
	vec4 layer_first = vec4(layer.rgb + storm.rgb * (1.0 - layer.a), layer.a + storm.a * (1.0 - layer.a));
	return mix(storm_first, layer_first, smoothstep(-1500.0, 1500.0, storm_far - layer_far));
}
