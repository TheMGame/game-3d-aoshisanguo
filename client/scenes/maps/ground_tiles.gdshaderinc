uniform sampler2D ground_atlas : source_color, filter_linear, repeat_disable;
uniform sampler2D cell_tex : filter_nearest, repeat_disable;
uniform vec2 atlas_grid = vec2(96.0, 91.0);
uniform float tile_px = 32.0;
uniform int tile_count = 8704;

vec4 ground_tile(int id, vec2 pixel) {
	if (id >= tile_count) return vec4(0.0);
	int columns = int(atlas_grid.x);
	vec2 tile = vec2(float(id % columns), float(id / columns));
	return textureLod(ground_atlas, (tile + (pixel + 0.5) / tile_px) / atlas_grid, 0.0);
}

vec3 ground_cell(ivec2 cell, vec2 pixel) {
	ivec4 ids = ivec4(round(texelFetch(cell_tex, cell, 0) * 255.0));
	vec4 base = ground_tile(ids.r + ids.g * 256, pixel);
	vec4 cover = ground_tile(ids.b + ids.a * 256, pixel);
	return mix(mix(vec3(0.08, 0.09, 0.10), base.rgb, base.a), cover.rgb, cover.a);
}

// Filter as one continuous map. Only the half-texel margins need samples
// from other map cells, which can be anywhere in the atlas.
vec3 ground_color(vec2 pos) {
	vec2 last = vec2(textureSize(cell_tex, 0)) * tile_px - 1.0;
	vec2 p = clamp(pos * tile_px - 0.5, vec2(0.0), last);
	ivec2 cell = ivec2(floor(p / tile_px));
	vec2 local = p - vec2(cell) * tile_px;
	vec2 pixel = min(local, vec2(tile_px - 1.0));
	vec2 weight = local - pixel;

	vec3 color = ground_cell(cell, pixel);
	if (weight.x > 0.0) {
		vec3 right = ground_cell(cell + ivec2(1, 0), vec2(0.0, pixel.y));
		color = mix(color, right, weight.x);
	}
	if (weight.y > 0.0) {
		vec3 below = ground_cell(cell + ivec2(0, 1), vec2(pixel.x, 0.0));
		if (weight.x > 0.0) {
			vec3 diagonal = ground_cell(cell + ivec2(1, 1), vec2(0.0));
			below = mix(below, diagonal, weight.x);
		}
		color = mix(color, below, weight.y);
	}
	return color;
}
