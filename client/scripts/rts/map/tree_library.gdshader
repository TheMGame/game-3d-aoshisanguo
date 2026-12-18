shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform vec4 work_site = vec4(0.0);
varying vec3 crown_normal;

void vertex() {
	// The twig cards use outward-biased normals on both sides.
	crown_normal = MODELVIEW_NORMAL_MATRIX * NORMAL;
	// Bark, bamboo stems and ground cover occupy the first three atlas tiles.
	if (UV.y > 0.25 || UV.x > 0.75) {
		float phase = dot(MODEL_MATRIX[3].xz, vec2(1.47, 0.62));
		float wind = sin(TIME * 1.68 + phase + VERTEX.x + VERTEX.z);
		float extent = 1.0 - fract(UV.y * 4.0);
		VERTEX.x += wind * extent * 0.042;
		VERTEX.z += wind * extent * 0.022;
	}
}

void fragment() {
	// Thin only foreground foliage directly over the worker and tool.
	if (work_site.w > 0.0 && (UV.y > 0.25 || UV.x > 0.75)) {
		vec3 offset = VERTEX - (VIEW_MATRIX * vec4(work_site.xyz, 1.0)).xyz;
		if (offset.z > 0.0) {
			float dist = length(offset.xy * vec2(1.04, 1.0)) / work_site.w;
			float screen_noise = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.00584))));
			if (screen_noise > smoothstep(0.64, 1.0, dist)) {
				discard;
			}
		}
	}
	vec4 texel = texture(atlas, UV, -0.35);
	ALPHA = texel.a;
	ALPHA_SCISSOR_THRESHOLD = 0.32;
	ALBEDO = texel.rgb * COLOR.rgb;
	NORMAL = normalize(crown_normal);
	ROUGHNESS = 0.97;
}
