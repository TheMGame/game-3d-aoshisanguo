shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D straw : source_color, filter_linear_mipmap_anisotropic;
uniform int stage = 0;
uniform float patch_seed;
varying vec2 soil;

void vertex() {
	// The mature mesh supplies the stubble. The separate stalk
	// layer uses negative U and stores each root's position in V.
	bool stalk = UV.x < -0.5;
	soil = VERTEX.xz;
	float height = stage == 1 ? 0.48 : (stage == 2 ? 0.73 : 1.0);
	if (stalk) {
		// Six patches each choose one of three densities. The pattern
		// changes only when a growth stage changes.
		float variant = mod(floor(sin(UV2.x * 4.3 + patch_seed + float(stage)) * 43.0), 3.0);
		float density = (stage == 1 ? 0.28 : (stage == 2 ? 0.58 : 1.0)) + 0.08 * (variant - 1.0);
		float sample_id = fract(UV.y * 139.73 + patch_seed * 0.19);
		VERTEX.y = 0.118 + (VERTEX.y - 0.118) * height;
		if (stage >= 5 || sample_id > density || (UV.x < -1.5 && stage < 4)) {
			VERTEX = vec3(UV.y, 0.0, 0.0);
		}
	} else if (stage <= 4) {
		// The mature mesh has golden clumps baked into its surface.
		VERTEX = vec3(0.0);
	} else {
		VERTEX.y -= max(VERTEX.y - 0.13, 0.0) * 0.98;
	}
}

void fragment() {
	if (stage >= 5) {
		// Two fallow appearances leave increasingly broken patches of soil.
		vec2 edge = abs(soil / vec2(1.80, 1.45));
		float wash = sin(soil.x * 13.0 + soil.y * 7.0) * sin(soil.y * 16.0 + patch_seed);
		wash += 0.54 * sin(dot(soil, vec2(48.0, -23.0)));
		if (max(edge.x, edge.y) + 0.18 * wash > (stage == 5 ? 0.87 : 0.65)) {
			discard;
		}
	}
	vec3 ripe = UV.x < -0.5 ? COLOR.rgb : texture(straw, UV).rgb;
	vec3 leaves = vec3(0.31, 0.43, 0.047) * dot(ripe, vec3(0.45, 0.9, 0.1));
	ALBEDO = (stage < 4) ? leaves : ripe;
	if (stage >= 5) {
		ALBEDO = mix(ripe, vec3(1.0, 0.66, 0.38) * dot(ripe, vec3(0.42, 0.48, 0.10)), 0.65);
	}
	ROUGHNESS = 0.91;
}
