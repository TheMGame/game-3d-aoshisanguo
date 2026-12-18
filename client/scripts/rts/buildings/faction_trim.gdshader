shader_type spatial;
render_mode depth_draw_never, cull_disabled;

uniform vec4 faction : source_color;
uniform vec3 trim = vec3(-1.0);
uniform vec2 height_limits;
uniform bool workshop = false;
uniform sampler2D fabric : source_color, filter_linear_mipmap;
varying float height_ratio;
varying float local_z;

void vertex() {
	height_ratio = (VERTEX.y - height_limits.x) / max(0.001, height_limits.y);
	local_z = VERTEX.z;
}

void fragment() {
	if (workshop) {
		vec3 cloth = texture(fabric, UV).rgb;
		if (local_z > -0.31 || height_ratio < 0.34 || cloth.r <= 2.4 * max(cloth.g, cloth.b)) discard;
		ALBEDO = faction.rgb * (0.35 + cloth.r);
		ALPHA = 0.95;
	} else {
		vec3 distance_to_trim = abs(vec3(height_ratio) - trim);
		float edge = min(min(distance_to_trim.x, distance_to_trim.y), distance_to_trim.z);
		if (edge > 0.008) discard;
		float relief = 1.0 - smoothstep(0.003, 0.008, edge);
		ALBEDO = faction.rgb * (0.45 + 0.42 * relief);
		ALPHA = 0.8 * relief;
	}
	ROUGHNESS = 0.85;
}
