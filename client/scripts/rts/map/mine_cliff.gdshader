shader_type spatial;
render_mode specular_disabled;

uniform sampler2D rock : source_color, filter_linear_mipmap;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D gravel : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 world;
varying float slope;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	slope = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
}

void fragment() {
	// A second, world-aligned layer carries grit and moss across stone seams.
	vec2 uv = (world.xz + world.y * vec2(0.54, -0.82)) * 0.5;
	vec3 grit = texture(gravel, uv).rgb;
	float moss = smoothstep(0.44, 0.90, slope + texture(gravel, uv * 0.35).r);
	vec3 tint = mix(vec3(1.33, 1.29, 0.98), vec3(0.93, 1.03, 0.57), moss);
	float ambient = mix(0.66, 1.12, smoothstep(0.0, 1.55, world.y));
	ALBEDO = texture(rock, UV).rgb * tint * ambient * (0.49 + 5.8 * grit);
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = 1.35;
	ROUGHNESS = 1.0;
}
