shader_type spatial;
render_mode specular_disabled;

uniform float feed_time = 0.0;
uniform vec3 feeding_phase;
varying vec3 skin;
varying vec3 surface_normal;
varying float seed;

// Weights use the bind pose. UV.x separates ear cartilage, face and tail
// from the continuous skin. All three pigs share one mesh and one draw.
void vertex() {
	skin = VERTEX;
	seed = INSTANCE_CUSTOM.x;
	float t = feed_time + seed;
	float phase = feeding_phase[int(INSTANCE_CUSTOM.y)] + seed;
	float head = smoothstep(0.22, 0.405, -skin.x);
	float chew = sin(t * 6.8) * 0.012 * smoothstep(0.4, 0.51, -skin.x);
	float nose_down = 0.37 + sin(phase * 2.0) * 0.063 - pow(max(0.0, sin(phase)), 5.0) * 0.61;
	float pitch = head * nose_down;
	mat2 tilt = mat2(vec2(cos(pitch), sin(pitch)), vec2(-sin(pitch), cos(pitch)));
	vec2 pivot = vec2(-0.235, 0.30);
	VERTEX.xy = pivot + tilt * (VERTEX.xy - pivot);
	NORMAL.xy = tilt * NORMAL.xy;
	surface_normal = NORMAL;
	VERTEX.z += head * sin(phase) * 0.038;
	VERTEX.y += chew + smoothstep(0.12, 0.42, skin.y) * 0.005 * sin(t * 2.95);
	if (abs(UV.x - 0.25) < 0.04) {
		float flick = pow(max(0.0, sin(t * 2.6 + sign(skin.z))), 14.0);
		VERTEX.y += smoothstep(0.13, 0.21, abs(skin.z)) * (flick * 0.036 - 0.012);
	}
	if (abs(UV.x - 0.75) < 0.04) {
		VERTEX.z += sin(t * 4.5) * smoothstep(0.35, 0.45, skin.x) * 0.037;
	}
}

float grain(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec3 pigment = COLOR.rgb;
	float dust = grain(floor(skin * vec3(92.0, 490.0, 255.0)));
	// Soft irregular markings on the shoulders and flank of each animal.
	if (UV.x < 0.05) {
		float edge = 0.02 * sin(26.0 * skin.y + seed) + 0.009 * sin(73.0 * skin.z) + (dust - 0.5) * 0.016;
		float left = distance(skin, vec3(0.18 + 0.05 * cos(seed), 0.4, -0.135));
		float near_ear = distance(skin, vec3(-0.29, 0.37, 0.112 * cos(seed)));
		float marks = min(left - 0.157 + 0.059 * sin(seed), near_ear - 0.084 + 0.028 * cos(seed));
		float brow = distance(skin, vec3(-0.362, 0.347, 0.104));
		marks = min(marks, brow - 0.071 - 0.044 * cos(seed));
		float coat = (1.0 - smoothstep(-0.02, 0.025, marks + edge)) * smoothstep(0.1, 0.22, skin.y);
		pigment = mix(pigment * (0.98 + 0.20 * cos(seed)), vec3(0.069,0.044,0.032), coat * 0.93);
		float muzzle = smoothstep(0.39, 0.50, -skin.x);
		pigment = mix(pigment, pigment * vec3(1.15, 0.76, 0.67), muzzle);
	}
	// Diffuse light from the open side under the eaves. The normal follows
	// the feeding pose so the bridge of the nose catches light on the lift.
	float skylight = max(0.0, dot(normalize(surface_normal), vec3(-0.58, 0.78, 0.23)));
	float shade = mix(0.35, 0.82, smoothstep(-0.24, 0.36, -skin.x));
	ALBEDO = pigment * shade * (0.48 + 0.86 * skylight) * (0.914 + dust * 0.166);
	// Warm bounce from the straw and trough, strongest at the open side.
	EMISSION = ALBEDO * vec3(0.41, 0.29, 0.19) * smoothstep(0.08, 0.28, skin.y);
	ROUGHNESS = 0.94;
}
