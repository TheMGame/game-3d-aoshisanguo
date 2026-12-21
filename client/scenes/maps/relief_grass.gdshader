shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
varying vec3 blade;
varying vec3 face;

void vertex() {
	vec2 origin = MODEL_MATRIX[3].xz;
	float wave = sin(dot(origin, vec2(0.7, 0.52)) + TIME * 1.42);
	float wind = 0.065 * wave + 0.021 * sin(TIME * 3.3 + origin.y + COLOR.g);
	VERTEX.xz += vec2(wind, wind * 0.49) * COLOR.r * COLOR.r;
	float reed = smoothstep(0.41, 0.78, length(MODEL_MATRIX[1].xyz));
	float gold = smoothstep(0.67, 1.0, COLOR.g + 0.09 * wave);
	vec3 leaf = mix(vec3(0.097, 0.122, 0.032), vec3(0.064, 0.112, 0.035), reed);
	vec3 end = mix(vec3(0.24, 0.28, 0.063), vec3(0.43, 0.35, 0.12), gold);
	blade = mix(leaf * 0.51, end, COLOR.r);
	face = MODELVIEW_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	ALBEDO = blade;
	NORMAL = normalize(face);
	ROUGHNESS = 0.92;
}
