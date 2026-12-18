shader_type canvas_item;
render_mode unshaded;

// Extend only the outermost strip of the artwork. The menu itself stays 4:3.
uniform vec2 overscan = vec2(1.0);

void fragment() {
	vec2 pos = (UV - 0.5) * overscan + 0.5;
	vec2 edge = max(abs(pos - 0.5) - 0.5, vec2(0.0));
	float d = length(edge);
	if (d == 0.0) {
		discard;
	}
	vec2 point = clamp(pos, vec2(0.0), vec2(1.0)) - sign(pos - 0.5) * min(edge * 0.25, vec2(0.017));
	vec2 tangent = edge.x > 0.0 ? vec2(0.0, 0.09) : vec2(0.09, 0.0);
	vec3 color = vec3(0.0);
	for (int i = -5; i <= 5; i++) {
		color += texture(TEXTURE, point + float(i) * tangent * d).rgb;
	}
	COLOR = vec4((color / 11.0) * exp(-d * 18.0), 1.0);
}
