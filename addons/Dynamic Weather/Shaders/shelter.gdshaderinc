// Hides rain and snow under roofs. The map comes from weather_shelter.gd.
uniform bool use_shelter_map = false;
uniform sampler2D shelter_map : filter_nearest, repeat_enable;
uniform vec2 shelter_centre = vec2(0.0);
uniform float shelter_cell = 0.75;
uniform float shelter_cells = 64.0;

// The highest surface in one cell of the map
float shelter_height(vec2 cell) {
	return texelFetch(shelter_map, ivec2(mod(cell, shelter_cells)), 0).r;
}

// True if something hangs over this point. "p" is the lowest point of the drop or flake, so
// it stops as soon as its tip touches the roof.
bool is_under_roof(vec3 p) {
	vec2 away = abs(p.xz - shelter_centre) / (shelter_cell * shelter_cells * 0.5);
	if (!use_shelter_map || max(away.x, away.y) > 0.97) {
		return false;
	}
	// Roofs rarely end exactly between two cells. Take the highest of the four nearest
	// ones, so nothing slips in along the edges.
	vec2 cell = floor(p.xz / shelter_cell - 0.5);
	float roof = max(max(shelter_height(cell), shelter_height(cell + vec2(1.0, 0.0))),
			max(shelter_height(cell + vec2(0.0, 1.0)), shelter_height(cell + vec2(1.0, 1.0))));
	return p.y < roof - 0.02;
}
