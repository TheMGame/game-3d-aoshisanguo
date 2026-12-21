shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

instance uniform float phase = 0.0;

void vertex() {
	// Keep the fire rooted on the bowl as the camera orbits the gate.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], vec4(0.0, 1.0, 0.0, 0.0), INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float turbulence(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(
		mix(hash(cell), hash(cell + vec2(1, 0)), f.x),
		mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1)), f.x), f.y);
}

void fragment() {
	float h = 1.0 - UV.y;
	float x = 2.0 * UV.x - 1.0;
	vec2 flow = vec2(x * 3.3 + sin(phase * 4.0), h * 5.5 - phase * 4.8);
	float eddies = turbulence(flow) + 0.44 * turbulence(flow * 2.4) - 0.72;
	x += h * (0.19 * sin(h * 11.0 - phase * 5.0) - 0.17);
	float fire = 0.89 - h - abs(x) * 1.4 + (0.4 + 0.52 * h) * eddies;
	vec3 color = mix(vec3(1.0, 0.047, 0.001), vec3(1.8, 0.58, 0.028), smoothstep(0.02, 0.38, fire));
	ALBEDO = mix(color, vec3(2.3, 1.6, 0.59), smoothstep(0.40, 0.76, fire));
	ALPHA = smoothstep(-0.16, 0.19, fire) * (1.0 - smoothstep(0.72, 1.0, h))
			* smoothstep(0.0, 0.06, h);
}
