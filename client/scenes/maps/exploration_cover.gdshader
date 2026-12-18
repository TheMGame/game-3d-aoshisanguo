shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_test_disabled, depth_draw_never;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D visibility_texture : filter_linear, repeat_disable;
uniform float map_size = 128.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
	if (depth <= 0.0) {
		discard;
	}
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
	#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
	#endif
	vec4 world = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec2 uv = world.xz / (world.w * map_size);
	vec2 visibility = vec2(0.0);
	if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
		vec2 mask = texture(visibility_texture, uv).rg;
		if (mask.r > 0.0 && mask.g < 1.0) {
			vec2 step_uv = vec2(0.75 / map_size, 0.0);
			mask = mask * 0.5 + 0.125 * (
				texture(visibility_texture, uv + step_uv.xy).rg +
				texture(visibility_texture, uv - step_uv.xy).rg +
				texture(visibility_texture, uv + step_uv.yx).rg +
				texture(visibility_texture, uv - step_uv.yx).rg);
		}
		visibility = smoothstep(vec2(0.08), vec2(0.92), mask);
	}
	ALBEDO = vec3(0.004, 0.006, 0.005);
	ALPHA = 1.0 - visibility.r * mix(0.46, 1.0, visibility.g);
}
