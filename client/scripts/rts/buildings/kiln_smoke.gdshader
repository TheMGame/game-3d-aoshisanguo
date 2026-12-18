shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec2 phase = vec2(0.0);
varying flat int panel;

void vertex() {
	panel = INSTANCE_ID;
	if (panel == 0) {
		VERTEX.y += 0.47;
	}
	// Keep the model-space centres and sizes while facing the RTS camera.
	MODELVIEW_MATRIX[0].xyz = vec3(length(MODEL_MATRIX[0].xyz), 0.0, 0.0);
	MODELVIEW_MATRIX[1].xyz = vec3(0.0, length(MODEL_MATRIX[1].xyz), 0.0);
}

float grain(vec2 p) {
	vec3 v = fract(p.xyx*vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y)*v.z);
}

float noise2(vec2 p) {
	vec2 k = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(grain(k), grain(k + vec2(1,0)), f.x),
		mix(grain(k + vec2(0,1)), grain(k + vec2(1,1)), f.x), f.y);
}

vec4 plume(vec2 p) {
	float h = p.y;
	vec2 drift = vec2(sin(phase.x), cos(phase.x));
	vec2 at = vec2(p.x*4.0, h*12.0);
	float roll = noise2(at*0.48 + drift*0.73);
	float eddy = noise2(at + vec2(roll, sin(16.0*h - phase.x)));
	float flecks = noise2(at*3.5 + drift.yx);
	float centre = h*(0.22 + 0.10*sin(14.0*h - phase.x)) + 0.18*(roll - 0.5);
	float radius = 0.19 + 0.43*h + 0.15*eddy;
	float across = (p.x - centre) / radius;
	float density = exp(-2.4*across*across) * (0.26 + 0.34*eddy + 0.14*flecks);
	density *= smoothstep(0.0, 0.08, h) * (1.0 - smoothstep(0.28, 1.0, h));
	vec3 tint = mix(vec3(0.33,0.26,0.18), vec3(0.87,0.83,0.75), 0.17 + 0.43*roll + 0.29*eddy);
	return vec4(tint, density);
}

vec4 firebox(vec2 p, bool small) {
	float t = phase.y + (small ? 2.6 : 0.0);
	p.y = (p.y - 0.5)*2.0;
	// A recessed stone opening with embers beneath three flickering tongues.
	float soot = noise2(p*11.0);
	float r = max(length(vec2(p.x, max(p.y, 0.0))), -p.y) + soot*0.14;
	float opening = 1.0 - smoothstep(0.62, 0.82, r);
	float fuel = 0.73 + 0.16*sin(t*2.0) + 0.11*cos(t*5.0);
	float glow = exp(-2.9*dot(p,p))*fuel;
	float lift = (p.y + 0.54) / (0.8 + 0.24*fuel);
	float x = p.x + lift*0.09*sin(t*4.0 + lift*8.0);
	float turbulence = noise2(vec2(x*8.0, p.y*4.0) + vec2(cos(t),sin(t)));
	float tip = 0.31 + 0.20*cos(x*15.0 + t*2.0) + 0.57*turbulence;
	float heat = 1.0 - smoothstep(-0.28, 0.45, lift + abs(x)*1.27 - tip);
	heat *= smoothstep(-0.15, 0.20, lift) * opening;
	float wood = 1.0 - smoothstep(0.035, 0.079, abs(p.y + 0.49 - abs(p.x + 0.025)*0.44));
	vec3 coals = vec3(0.017, 0.006, 0.003) + glow*vec3(0.29, 0.036, 0.002);
	vec3 flames = vec3(1.0, 0.58*heat*heat, 0.074*heat)*heat*heat;
	vec3 tint = mix(coals + flames, coals*soot, wood) * (0.57 + 0.61*soot);
	return vec4(tint * (small ? 0.38 : 1.0), max(opening, 0.80*glow));
}

void fragment() {
	vec2 p = vec2(UV.x*2.0 - 1.0, 1.0 - UV.y);
	vec4 rgba = panel == 0 ? plume(p) : firebox(p, panel == 2);
	ALBEDO = rgba.rgb;
	ALPHA = rgba.a;
}
