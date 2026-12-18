shader_type canvas_item;
render_mode unshaded;
uniform float offset = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.54);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 w = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash(i), hash(i+vec2(1,0)), w.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), w.x), w.y);
}

void fragment() {
	vec2 p = vec2((UV.x - 0.5) * 2.0, 1.0 - UV.y);
	vec2 flow = vec2(p.x * 4.2 + offset, p.y * 4.0 - TIME * 3.2);
	float n = noise(flow) * 0.55 + noise(flow * 2.0) * 0.30 + noise(flow * 4.0) * 0.15;
	float fire = 1.21 - p.y * 1.22 - abs(p.x + (n - 0.5) * p.y) * 1.20 + (n - 0.53) * 1.55;
	float fade = smoothstep(0.0, 0.21, p.y) * (1.0 - smoothstep(0.73, 1.0, p.y));
	vec3 flame = mix(vec3(0.84, 0.21, 0.025), vec3(1.0, 0.74, 0.12), smoothstep(0.18, 0.64, fire));
	flame = mix(flame, vec3(1.0, 1.0, 0.78), smoothstep(0.58, 0.93, fire));
	COLOR = vec4(flame, fade * smoothstep(0.0, 0.62, fire));
}
