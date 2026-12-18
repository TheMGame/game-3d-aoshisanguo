shader_type spatial;
render_mode cull_disabled;

uniform float flow = 0.0;
uniform float strength = 0.0;
uniform vec2 hub;
uniform float contact;
varying vec2 bed;

void vertex() {
	bed = VERTEX.xz - hub;
}

void fragment() {
	vec2 p = bed;
	float t = flow;
	float wave = sin(8.0*p.y - 2.1*t + 1.8*sin(4.6*p.x+t)) +
		0.48*sin(15.0*p.y + 3.0*p.x - 3.3*t) + 0.22*cos(19.0*p.x + t);
	float d = length(vec2(p.x, abs(p.y)-contact));
	float ripple = sin(21.0*d-6.2*t + wave)*exp(-1.8*d);
	float gleam = smoothstep(1.22, 1.68, wave);
	float froth = strength * (smoothstep(0.1, 0.7, ripple) + 0.66*exp(-6.0*d));
	vec3 water = mix(vec3(0.009,0.046,0.085),vec3(0.041,0.19,0.265),0.48 + 0.20*wave);
	ALBEDO = mix(water, vec3(0.72,0.95,0.98), clamp(froth + 0.26*gleam,0.0,1.0));
	ROUGHNESS = 0.34;
	SPECULAR = 0.38;
}
