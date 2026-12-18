shader_type canvas_item;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform bool looping = false;

void fragment() {
	vec4 worker = texture(TEXTURE, UV);
	vec3 sky = mix(vec3(0.36, 0.55, 0.82), vec3(0.97, 0.89, 0.66), UV.y);
	vec3 rgb = mix(sky, worker.rgb, worker.a);
	if (looping) {
		// Emboss the repeat mark before the portrait's top-to-bottom color wipe.
		vec2 p = UV - vec2(0.585, 0.775);
		p.x = abs(p.x) - 0.146;
		float ring = abs(length(p) - 0.137);
		float shadow = abs(length(p - vec2(0.0, 0.034)) - 0.137);
		rgb = mix(rgb, vec3(0.12, 0.04, 0.03), 1.0 - smoothstep(0.040, 0.073, shadow));
		vec3 red = mix(vec3(1.0, 0.06, 0.17), vec3(0.56, 0.01, 0.025), smoothstep(0.0, 0.05, ring));
		red += vec3(0.6, 0.42, 0.3) * (1.0 - smoothstep(0.0, 0.032, ring)) * step(p.y, 0.0);
		rgb = mix(rgb, red, 1.0 - smoothstep(0.035, 0.062, ring));
	}
	float gray = dot(rgb, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(UV.y < progress ? rgb : vec3(gray * 0.85), 1.0);
}
