shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D bed_height : filter_linear, repeat_disable;
uniform float water_height;
varying vec2 world_ground;

void vertex() {
	world_ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float depth = water_height - texture(bed_height, (world_ground + vec2(0.5)) / 128.0).r;
	if (depth <= 0.0) {
		discard;
	}
	float current = sin(dot(world_ground, vec2(1.35, 0.72)) - TIME * 0.9);
	float ripple = sin(dot(world_ground, vec2(-2.9, 1.18)) - TIME * 1.38 + current);
	float near_bank = 1.0 - smoothstep(0.03, 0.55, depth);
	vec3 channel = vec3(0.028, 0.073, 0.066);
	vec3 shallows = vec3(0.096, 0.109, 0.067);
	float sheen = (0.35 * current + 0.65 * ripple) * mix(0.011, 0.005, near_bank);
	ALBEDO = mix(channel, shallows, near_bank) + sheen;
	ROUGHNESS = 0.32 + 0.045 * ripple + 0.23 * near_bank;
	SPECULAR = 0.28;
}
