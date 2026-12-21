// Terrain3D supplies the displaced surface and the four shared PBR texture
// arrays. All layers use continuous world coordinates, including cliff faces.
group_uniforms relief;
uniform sampler2D relief_mask : filter_linear, repeat_disable;
uniform sampler2D relief_bed : filter_linear, repeat_disable;

float elevation(vec2 pixel) {
	return textureLod(relief_bed, (pixel + 0.5) / vec2(textureSize(relief_bed, 0)), 0.0).r;
}

void fragment() {
	vec2 p = v_vertex.xz;
	vec2 size = vec2(textureSize(relief_mask, 0));
	if (any(lessThan(p, vec2(0.0))) || any(greaterThanEqual(p, size))) discard;
	vec2 dx = vec2(0.58, 0.0);
	vec3 up = normalize(vec3(elevation(p-dx) - elevation(p+dx), 1.16,
			elevation(p-dx.yx) - elevation(p+dx.yx)));
	vec3 tangent = normalize(cross(up, vec3(0.0, 0.0, 1.0)));
	NORMAL = mat3(VIEW_MATRIX) * up;
	TANGENT = mat3(VIEW_MATRIX) * tangent;
	BINORMAL = mat3(VIEW_MATRIX) * cross(up, tangent);

	// Offset the biome boundary with fine grain and broad, rotated patches.
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	vec2 q = turn * p;
	vec4 broad = texture(_texture_array_albedo, vec3(q * 0.034, 0.0));
	vec4 grass = texture(_texture_array_albedo, vec3(p * 0.112, 0.0));
	vec4 turf = texture(_texture_array_albedo, vec3(q * 0.235, 0.0));
	vec4 loam = texture(_texture_array_albedo, vec3(q * 0.171, 1.0));
	vec4 leaves = texture(_texture_array_albedo, vec3(p * 0.205, 2.0));
	vec4 grit = texture(_texture_array_albedo, vec3(q * 0.178, 3.0));
	vec2 drift = vec2(broad.a - 0.34, loam.a - 0.41) * vec2(4.0, 1.7);
	vec4 marks = texture(relief_mask, (p + drift) / size);
	float patchiness = clamp((broad.a - 0.34) * 3.2 + 0.5, 0.0, 1.0);
	float trail = smoothstep(0.07, 0.83, marks.r + (loam.a - grass.a - 0.06) * 0.82);
	float litter = smoothstep(0.06, 0.98, marks.g + (leaves.a - grass.a) * 0.72);
	float bank = smoothstep(0.14, 0.97, marks.b + (grit.a - 0.61) * 0.62);
	float cliff = smoothstep(0.24, 0.93, marks.a * 0.7 + (1.0 - up.y) * 1.7) * (1.0 - bank);
	float pebbles = max(bank, trail * smoothstep(0.45, 0.96, marks.r) * 0.78);
	vec4 weights = vec4((1.0 - trail) * (1.0 - litter), trail * (1.0 - litter), litter, 0.0);
	weights = mix(weights, vec4(0.0, 0.0, 0.0, 1.0), pebbles);
	vec3 pasture = mix(grass.rgb, turf.rgb, 0.34) * mix(vec3(0.62, 1.06, 0.56), vec3(1.04, 1.25, 0.83), patchiness);
	pasture *= clamp(0.65 + 0.95 * turf.a + (leaves.a - 0.32) * 0.75, 0.67, 1.28);
	vec3 earth = pasture * weights.x + loam.rgb * vec3(1.91, 1.69, 1.43) * weights.y
			+ leaves.rgb * vec3(0.33, 0.42, 0.34) * weights.z
			+ grit.rgb * vec3(2.03, 2.15, 2.60) * weights.w;
	vec4 ng = texture(_texture_array_normal, vec3(p * 0.112, 0.0));
	vec4 nd = texture(_texture_array_normal, vec3(q * 0.171, 1.0));
	vec4 nl = texture(_texture_array_normal, vec3(p * 0.205, 2.0));
	vec4 ns = texture(_texture_array_normal, vec3(q * 0.178, 3.0));
	nd.xy = transpose(turn) * (nd.xy - 0.5) + 0.5;
	ns.xy = transpose(turn) * (ns.xy - 0.5) + 0.5;
	vec4 packed_normal = ng * weights.x + nd * weights.y + nl * weights.z + ns * weights.w;

	// Use vertical projections on scarps rather than stretching the grass.
	vec3 facet = pow(abs(up), vec3(4.0));
	facet /= dot(facet, vec3(1.0));
	vec3 pos = v_vertex * 0.072;
	vec3 stone = texture(_texture_array_albedo, vec3(pos.zy, 3.0)).rgb * facet.x
			+ texture(_texture_array_albedo, vec3(pos.xz, 3.0)).rgb * facet.y
			+ texture(_texture_array_albedo, vec3(pos.xy, 3.0)).rgb * facet.z;
	stone *= mix(vec3(1.46, 1.69, 1.94), vec3(2.26, 2.44, 2.78), patchiness);
	stone *= 0.6 + grit.a * 0.65;
	float moss = smoothstep(0.72, 1.04, up.y + (grass.a - 0.36) * 0.8);
	stone = mix(stone, pasture * vec3(0.76, 0.87, 0.76), moss);
	earth = mix(earth, stone, cliff);
	ALBEDO = earth * mix(0.78, 1.07, patchiness) * mix(0.62, 1.0, smoothstep(-0.3, 0.15, v_vertex.y));
	NORMAL_MAP = mix(packed_normal.rgb, ns.rgb, 0.74 * cliff);
	NORMAL_MAP_DEPTH = 0.83;
	ROUGHNESS = clamp(packed_normal.a - bank * 0.12, 0.54, 1.0);
	SPECULAR = 0.24;
}
