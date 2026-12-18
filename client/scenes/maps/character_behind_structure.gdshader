shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_inverted, cull_back, shadows_disabled;

// Solid building surfaces write this reference value in the opaque pass.
stencil_mode read, compare_equal, 42;

uniform sampler2D character_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 character_color : source_color = vec4(1.0);
uniform float alpha_cutoff = 0.12;

void fragment() {
	vec4 tint = texture(character_texture, UV) * character_color;
	if (tint.a < alpha_cutoff) {
		discard;
	}
	ALBEDO = mix(tint.rgb, vec3(0.72, 0.64, 0.44), 0.15);
	ALPHA = 0.42 * tint.a;
}
