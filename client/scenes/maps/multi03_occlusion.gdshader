shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform sampler2D units_image : source_color, filter_nearest, repeat_disable;
uniform vec4 capture_uv = vec4(1.0, 1.0, 0.0, 0.0);
uniform sampler2D scene_image : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float unit_visibility = 0.5;

vec3 display_rgb(vec3 linear_rgb) {
	return mix(1.055 * pow(max(linear_rgb, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055,
			12.92 * linear_rgb, lessThanEqual(linear_rgb, vec3(0.0031308)));
}

vec3 lighting_rgb(vec3 display) {
	return mix(pow((display + 0.055) / 1.055, vec3(2.4)), display / 12.92,
			lessThanEqual(display, vec3(0.04045)));
}

void fragment() {
	// A missing/cutout/hidden wall fragment did not write the visible opaque depth.
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	if (abs(depth - FRAGCOORD.z) > max(0.000001, 0.55 * fwidth(FRAGCOORD.z))) {
		discard;
	}
	vec2 uv = SCREEN_UV * capture_uv.xy + capture_uv.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) {
		discard;
	}
	vec4 unit = texture(units_image, uv);
	if (unit.a < 0.01) {
		discard;
	}
	vec3 background = textureLod(scene_image, SCREEN_UV, 0.0).rgb;
	// Both inputs are fixed for the frame, even for coplanar building submeshes.
	ALBEDO = lighting_rgb(mix(display_rgb(background), display_rgb(unit.rgb), unit_visibility * unit.a));
	ALPHA = 1.0;
}
