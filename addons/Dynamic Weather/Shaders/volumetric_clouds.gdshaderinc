// Volumetric clouds, raymarched through a layer of sky that bends down towards
// the horizon with the curve of the planet.
//
// Three cloud types share one raymarch, so having several at once costs no more
// than having one:
//   Stratus       low, thin sheet with holes
//   Cumulus       separate puffy heaps with flat bases
//   Nimbostratus  deep, dark layer covering the whole sky
//
// Shared code: include this from a sky shader and call march_clouds().

group_uniforms VolumetricClouds;
uniform bool volumetric_clouds_enabled = true;
/// How much of each cloud type is in the sky. Set by the weather system.
uniform float cumulus_weight : hint_range(0.0, 1.0) = 0.0;
uniform float stratus_weight : hint_range(0.0, 1.0) = 0.0;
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
/// Show the real cloud shapes in reflections. Costs a lot. Set by the quality setting.
uniform bool clouds_in_reflections = false;
/// Clouds fade into the sky at this distance, in metres.
uniform float cloud_max_distance = 28000.0;
/// How far the wind has carried the clouds, in metres. Set by skybox_controller.gd.
uniform vec2 cloud_wind_offset = vec2(0.0);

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
	return clamp(max(nimbo_weight * 1.3, stratus_weight * 1.1 - 0.1), 0.0, 1.0);
}

// Distance along the ray to a given height, allowing for the planet's curve.
float distance_to_height(float dir_y, float height) {
	float curve = 2.0 * height * (1.0 - dir_y * dir_y) / PLANET_RADIUS;
	return 2.0 * height / (dir_y + sqrt(dir_y * dir_y + curve));
}

// How much room there is for cloud here, before the billows are carved out.
// This is what makes each cloud type different: x = fill, y = thickness of the cloud.
// h is the height inside the cloud layer: 0 = lowest base, 1 = highest top.
vec2 cloud_envelope(vec2 ground, float h) {
	// A map of the sky seen from above
	float map = textureLod(cloud_coverage_noise, ground / cloud_coverage_size, 0.0).r;
	vec2 result = vec2(0.0, 1.0);

	// Cumulus: flat base, rounded top. The middle of a heap grows taller than its edge.
	float amount = remap01(map, mix(0.72, 0.28, cumulus_weight), mix(0.98, 0.72, cumulus_weight));
	amount *= smoothstep(0.0, 0.05, cumulus_weight);
	float top = mix(0.35, 0.90, amount);
	float fill = smoothstep(0.12, 0.18, h) * (1.0 - smoothstep(mix(0.12, top, 0.4), top, h));
	fill *= mix(0.55, 0.85, amount) * step(0.001, amount);
	result = vec2(fill, 1.0);

	// Stratus: thin, low and smooth. Holes open up as it clears.
	if (stratus_weight > 0.01) {
		amount = remap01(map, mix(0.80, -0.15, stratus_weight), mix(1.20, 0.35, stratus_weight));
		fill = smoothstep(0.0, 0.04, h) * (1.0 - smoothstep(0.08, 0.24, h)) * amount * 1.25;
		result = fill > result.x ? vec2(fill, 0.7) : result;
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
float cloud_density_at(vec3 p, float h, float lod, bool detailed) {
	vec2 ground = p.xz + cloud_wind_offset;
	vec2 envelope = cloud_envelope(ground, h);
	if (envelope.x < 0.01) {
		return 0.0;
	}

	// Carve the billows
	vec3 q = vec3(ground.x, p.y, ground.y);
	float shape = textureLod(cloud_shape_noise, q / cloud_shape_size, lod).r;
	float density = remap01(shape, 1.0 - envelope.x, 1.0);
	if (density <= 0.0) {
		return 0.0;
	}

	// Small wisps eat into the thin outer parts
	if (detailed) {
		float detail = textureLod(cloud_detail_noise, q / (cloud_shape_size * 0.16), lod).r;
		density = remap01(density, (1.0 - detail) * cloud_detail_strength, 1.0);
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
float shadow_depth(vec3 p, float h, vec3 to_light, float lod) {
	float reach = cloud_thickness * 0.05;
	float travelled = 0.0;
	float depth = 0.0;
	for (int i = 0; i < cloud_light_steps; i++) {
		float middle = travelled + reach * 0.5;
		float light_h = h + to_light.y * middle / cloud_thickness;
		if (light_h > 1.0) {
			break;
		}
		depth += cloud_density_at(p + to_light * middle, light_h, lod + 1.0, false) * reach;
		travelled += reach;
		reach *= 2.0;
	}
	return depth * cloud_density * cloud_shadow_strength;
}

// Returns the cloud colour (already multiplied by its opacity) and the opacity.
vec4 march_clouds(vec3 ray_dir, vec3 camera, vec2 pixel, CloudLight light, int max_steps) {
	if (!volumetric_clouds_enabled || max(cumulus_weight, max(stratus_weight, nimbo_weight)) < 0.01) {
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
	float start = distance_to_height(ray_dir.y, base);
	float end = min(distance_to_height(ray_dir.y, base + cloud_thickness), cloud_max_distance);
	if (start >= end) {
		return haze;
	}

	// Looking straight up is a short trip, so it needs fewer steps
	// A closed storm layer has no gaps to look through, so it needs fewer too.
	float closed = smoothstep(0.55, 0.85, nimbo_weight);
	max_steps = int(float(max_steps) * mix(1.0, 0.8, closed));
	int steps = clamp(int((end - start) / 90.0), max_steps / 2, max_steps);
	float stop_at = mix(0.03, 0.05, closed);   // when so little shows through that we can stop
	float long_step = (end - start) / float(steps);
	// Inside a cloud, never step further than the light can reach
	float short_step = min(long_step * 0.4, 20.0 + start * 0.006);
	float step_size = long_step;
	// Start each pixel at a slightly different depth, so the steps don't show as bands
	float jitter = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
	float t = start + step_size * jitter;
	float curve = (1.0 - ray_dir.y * ray_dir.y) / (2.0 * PLANET_RADIUS);

	float cos_angle = dot(ray_dir, light.direction);
	float glow = mix(phase(cos_angle, -0.15), min(phase(cos_angle, 0.7), 3.0), 0.35);
	float soft_glow = mix(1.0, phase(cos_angle, 0.3), 0.5);
	float near_bolt = clamp(dot(ray_dir, lightning_dir), 0.0, 1.0);
	vec3 flash = vec3(0.75, 0.85, 1.0) * lightning_flash * (0.35 + 0.6 * pow(near_bolt, 4.0) + 1.6 * pow(near_bolt, 40.0));

	vec3 color = vec3(0.0);
	float distance_sum = 0.0;
	float transmittance = 1.0;   // how much of the sky behind still shows through
	int empty_steps = 0;
	int cloud_samples = 0;
	float depth = 0.0;

	for (int i = 0; i < steps * 3 && t < end; i++) {
		float height = ray_dir.y * t + curve * t * t;
		float h = (height - base) / cloud_thickness;
		vec3 p = vec3(camera.x + ray_dir.x * t, base + camera.y + h * cloud_thickness, camera.z + ray_dir.z * t);
		float lod = clamp(log2(t / 6000.0), 0.0, 3.0);

		float density = cloud_density_at(p, h, lod, true);
		if (density > 0.0 && step_size == long_step) {
			// Just hit a cloud. Go back and walk in slowly, so its edge comes out smooth.
			step_size = short_step;
			t -= long_step - short_step * (0.5 + jitter);
			empty_steps = 0;
			continue;
		}
		if (density > 0.0) {
			empty_steps = 0;
			float absorbed = 1.0 - exp(-density * cloud_density * step_size);

			// Direct light, plus light that has bounced around inside the cloud
			// Shadows change slowly along the ray, so work them out for every other step
			if (cloud_samples % 2 == 0) {
				if (closed > 0.99) {
					// Inside one big layer the shadow mostly depends on the height, so a
					// single look towards the light is enough to shape the billows
					float above = cloud_density_at(p + light.direction * 240.0,
							h + light.direction.y * 240.0 / cloud_thickness, lod + 1.0, false);
					depth = (1.0 - h) * cloud_thickness * cloud_density * cloud_shadow_strength
							* (0.06 + 0.40 * above);
				} else {
					depth = shadow_depth(p, h, light.direction, lod);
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
		} else if (step_size == short_step && ++empty_steps > 3) {
			step_size = long_step;   // back in clear air, so hurry on
		}
		t += step_size;
	}

	float opacity = 1.0 - transmittance;
	if (opacity < 0.001) {
		return haze * smoothstep(0.10, 0.01, ray_dir.y);
	}
	// Fade far clouds into the haze instead of cutting them off
	float fade = 1.0 - smoothstep(cloud_max_distance * 0.35, cloud_max_distance * 0.95, distance_sum / opacity);
	return mix(haze, vec4(color, opacity), fade);
}
