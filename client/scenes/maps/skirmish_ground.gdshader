shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D survey : source_color, repeat_disable, filter_linear;
uniform sampler2D soil : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec2 office = vec2(-100.0);

float noise_cell(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 ground = UV * 128.0;
	vec3 explored = texture(survey, UV).rgb;
	vec3 detail = texture(soil, UV * 28.0).rgb;
	float grain = noise_cell(floor(ground * 6.0));
	vec3 turf = explored * (vec3(0.27, 0.22, 0.20) + detail * 2.2);
	turf *= 0.65 + grain * 0.58;

	vec2 yard = ground - office - vec2(0.0, 8.5);
	float boundary = max(abs(yard.x) - 5.0, abs(yard.y) - 3.0);
	float paving = 1.0 - smoothstep(-0.6, 0.6, boundary + grain * 0.8);
	vec2 stone = vec2(ground.x * 1.5 + mod(floor(ground.y * 2.1), 2.0) * 0.5, ground.y * 2.1);
	vec2 edge = min(fract(stone), 1.0 - fract(stone));
	float mortar = smoothstep(0.0, 0.09, min(edge.x, edge.y));
	vec3 pavement = vec3(0.23, 0.22, 0.18) * (0.6 + mortar * 0.4 + 0.15 * noise_cell(floor(stone)));
	ALBEDO = mix(turf, pavement, paving * step(0.005, explored.r));
	ROUGHNESS = 1.0;
}
