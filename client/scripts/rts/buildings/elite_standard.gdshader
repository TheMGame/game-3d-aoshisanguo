shader_type spatial;
render_mode cull_disabled;

instance uniform float phase = 0.0;

void vertex() {
	// The hoist stays fastened to the pole. Both tails follow the same fold.
	float wave = UV.x * 8.0 - phase * 5.2;
	float tail = abs(2.0 * UV.y - 1.0);
	VERTEX.x -= UV.x * (1.0 - tail) * 0.029;
	VERTEX.y += UV.x * (0.0045 * sin(wave - 0.7) - 0.009);
	VERTEX.z += UV.x * (0.042 + 0.018 * sin(wave));
	NORMAL = normalize(vec3(-0.36 - 1.2 * UV.x * cos(wave), 0.0, 1.0));
}

void fragment() {
	float edge = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	float diamond = abs(UV.x - 0.39) + 0.69 * abs(UV.y - 0.5);
	bool gold = edge < 0.055 || abs(diamond - 0.168) < 0.032 || diamond < 0.065;
	float fold = 0.83 + 0.17 * sin(UV.x * 8.0 - phase * 5.2 + 0.12 * UV.y);
	ALBEDO = fold * (gold ? vec3(0.96, 0.56, 0.115) : vec3(0.49, 0.017, 0.011));
	ROUGHNESS = 0.82;
}
