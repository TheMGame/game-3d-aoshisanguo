shader_type spatial;
render_mode cull_disabled;
uniform sampler2D base_map : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 team : source_color;
uniform int garment;

uniform sampler2D rest_map : filter_nearest, repeat_disable;
varying vec2 rest_xy;

void vertex() {
	rest_xy = texelFetch(rest_map, ivec2(VERTEX_ID % 256, VERTEX_ID / 256), 0).rg;
}

void fragment() {
	vec3 base = texture(base_map, UV).rgb;
	vec3 rgb = sqrt(max(base, vec3(0.0)));
	float x = rest_xy.x;
	float y = rest_xy.y;
	float mask = 0.0;
	if (garment == 0) {
		// Brown tunic, including the hem below the sash. Exclude bare arms, neck and trousers.
		float tunic = smoothstep(0.66, 0.71, y) * (1.0 - smoothstep(1.35, 1.39, y));
		tunic *= 1.0 - smoothstep(0.21, 0.24, x) * (1.0 - smoothstep(1.04, 1.12, y));
		float brown = smoothstep(0.08, 0.15, rgb.r - rgb.b) * (1.0 - smoothstep(0.51, 0.68, rgb.r));
		mask = tunic * brown;
	} else if (garment == 1) {
		// The long robe uses a deep crimson dye, with pale edging and gold embroidery.
		mask = smoothstep(0.035, 0.11, rgb.r - rgb.g) * (1.0 - smoothstep(0.32, 0.48, rgb.g));
		mask *= 1.0 - smoothstep(1.39, 1.43, y);
	} else {
		// Dyed undercoat and skirt. Keep pale metal highlights and exposed hands.
		float coat = smoothstep(0.46, 0.56, y) * (1.0 - smoothstep(1.29, 1.34, y));
		coat *= 1.0 - smoothstep(0.22, 0.26, x) * (1.0 - smoothstep(0.94, 1.08, y));
		mask = coat * (1.0 - smoothstep(0.43, 0.61, rgb.r)) * smoothstep(0.015, 0.065, rgb.r - rgb.b);
	}
	float lightness = dot(base, vec3(0.299, 0.587, 0.114));
	vec3 dye = team.rgb * (garment == 0 ? 3.5 : 5.0) * lightness;
	ALBEDO = mix(base, dye, mask * 0.97);
	ROUGHNESS = 0.87;
	SPECULAR = 0.2;
}
