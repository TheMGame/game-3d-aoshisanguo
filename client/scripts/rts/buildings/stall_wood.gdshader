shader_type spatial;
render_mode specular_disabled;

uniform bool is_roof = false;
uniform sampler2D roof_atlas : source_color, filter_linear_mipmap_anisotropic;
instance uniform int decay = 0;
varying vec3 local;
varying vec3 direction;

void vertex() {
	local = VERTEX;
	direction = NORMAL;
	// Both meshes share the same local origin. Sink the posts together
	// with the rafters, leaving the boards and trough on the ground.
	if (decay > 0) {
		float corner = smoothstep(-1.0, 1.3, local.z);
		float sag = decay == 1 ? 0.07 : 0.16 + 0.24 * corner;
		if (decay == 3) {
			float split = abs(local.z + 0.23 * local.x);
			sag = mix(0.98, 0.44 + 0.27 * corner, smoothstep(0.04, 0.97, split));
		}
		VERTEX.y -= max(local.y - 0.09, 0.0) * sag;
		VERTEX.x += local.y * sag * (0.19 - 0.31 * corner);
	}
}

void fragment() {
	vec3 wood = COLOR.rgb;
	if (is_roof) {
		wood = texture(roof_atlas, UV).rgb;
	} else if (UV.x < 0.35) {
		float u = abs(direction.y) > 0.8 ? local.x : local.y;
		float streak = sin(134.0 * u + 4.1 * sin(45.0 * u + local.z * 3.0 + local.x * 1.8));
		wood *= 0.9 + 0.14 * streak;
	} else if (abs(UV.x - 0.75) < 0.02) {
		float fiber = local.x + abs(local.z) + 0.1 * local.y;
		wood *= 0.98 + 0.22 * sin(411.0 * fiber) + 0.18 * sin(167.0 * fiber);
	}
	float light = is_roof ? 1.0 : mix(0.48, 1.0, smoothstep(0.27, 1.0, -local.x));
	if (decay > 0) {
		wood = mix(wood, vec3(dot(wood, vec3(0.30, 0.45, 0.14))), float(decay) * 0.17);
		if (!is_roof && local.x < -0.70 && local.y < 0.22) {
			wood *= 0.44;
		}
	}
	ALBEDO = wood * light;
	ROUGHNESS = 0.99;
}
