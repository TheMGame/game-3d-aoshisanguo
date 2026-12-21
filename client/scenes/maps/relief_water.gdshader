shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D bed_height : filter_linear, repeat_disable;
uniform sampler2D ripples : filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 surface;

void vertex() {
	surface = VERTEX;
}

void fragment() {
	vec2 p = surface.xz;
	vec2 bed_uv = (p + 0.5) / vec2(textureSize(bed_height, 0));
	float depth = max(0.0, surface.y - texture(bed_height, bed_uv).r);

	// Long ripples and shorter cross waves travel at different speeds.
	float swell = texture(ripples, p * 0.014 - TIME * vec2(0.002, 0.001)).r - 0.5;
	float along = texture(ripples, p * vec2(0.046, 0.158) + swell * 0.075
			- TIME * vec2(0.014, 0.018)).r - 0.5;
	float across = texture(ripples, vec2(p.x + p.y * 0.52, p.y - p.x * 0.32)
			* vec2(0.086, 0.273) - TIME * vec2(0.019, -0.015)).r - 0.5;
	vec2 waves = vec2(across + 0.30 * along, along + 0.46 * across + 0.32 * swell);
	vec3 normal_ws = normalize(vec3(waves.x * 0.24, 1.0, waves.y * 0.40));
	NORMAL = mat3(VIEW_MATRIX) * normal_ws;

	// At the edge a distorted view of the stones gives way to deeper green.
	vec3 bed = texture(gravel, (p + waves * 0.28) * 0.16).rgb;
	vec3 shallows = vec3(0.059, 0.113, 0.079) + bed * vec3(0.52, 0.55, 0.41);
	vec3 channel = mix(vec3(0.036, 0.126, 0.121), vec3(0.015, 0.063, 0.074),
			smoothstep(0.44, 2.3, depth + swell * 0.48));
	vec3 water = mix(shallows, channel, smoothstep(0.0, 0.70, depth));
	float sky = 0.035 + 0.16 * waves.y + 0.066 * swell;
	float glint = smoothstep(0.32, 0.52, waves.y);
	water += vec3(0.52, 0.78, 0.96) * max(0.0, sky + glint * 0.30);

	// Discontinuous, receding threads of foam stay in the shallows.
	float crest = depth + waves.x * 0.10 + 0.044 * sin(TIME * 1.8 + swell * 11.0);
	float foam = (1.0 - smoothstep(0.02, 0.12, abs(crest - 0.095)))
			* smoothstep(-0.18, 0.26, along + swell);
	ALBEDO = mix(water, vec3(0.58, 0.66, 0.55), foam * 0.58);
	ROUGHNESS = 0.29 + 0.18 * foam + 0.09 * along;
	SPECULAR = 0.30;
}
