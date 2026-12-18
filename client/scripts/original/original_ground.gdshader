shader_type spatial;
render_mode unshaded, cull_disabled;

#include "res://scenes/maps/ground_tiles.gdshaderinc"

uniform sampler2D walk_tex : filter_nearest, repeat_disable;
uniform vec2 map_size = vec2(128.0, 128.0);
uniform float show_walkable = 0.0;
uniform float show_grid = 0.0;

void fragment() {
	vec2 world_cell = clamp(UV * map_size, vec2(0.0), map_size - vec2(0.0001));
	ivec2 cell = ivec2(floor(world_cell));
	vec2 local_uv = fract(world_cell);
	vec3 col = ground_color(world_cell);

	if (show_walkable > 0.5) {
		float w = texelFetch(walk_tex, cell, 0).r;
		vec3 tint = w > 0.5 ? vec3(0.18, 0.72, 0.32) : vec3(0.84, 0.22, 0.20);
		col = mix(col, tint, 0.34);
	}
	if (show_grid > 0.5) {
		vec2 edge = min(local_uv, 1.0 - local_uv);
		float line = 1.0 - smoothstep(0.0, 0.045, min(edge.x, edge.y));
		col = mix(col, vec3(0.95, 0.90, 0.72), line * 0.28);
	}
	ALBEDO = col;
}
