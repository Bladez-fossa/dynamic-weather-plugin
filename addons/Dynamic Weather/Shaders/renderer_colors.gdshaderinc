// Compatibility paints the sky and everything unshaded in screen colours (sRGB), the other
// renderers in amounts of light (linear). These shaders think in light: colours you pick go
// through to_light() on the way in, and the result through to_screen() on the way out.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
vec3 to_light(vec3 color) {
	return mix(color / 12.92, pow((color + 0.055) / 1.055, vec3(2.4)), step(0.04045, color));
}
vec3 to_screen(vec3 light) {
	light = max(light, vec3(0.0));
	return mix(light * 12.92, 1.055 * pow(light, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, light));
}
#else
vec3 to_light(vec3 color) { return color; }
vec3 to_screen(vec3 light) { return light; }
#endif
