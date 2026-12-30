shader_type canvas_item;

uniform vec4 team : source_color;

void fragment() {
	// Only the lacquered doors and banner are red. Keep roof tiles, stone and brass.
	vec3 ink = COLOR.rgb;
	float lacquer = smoothstep(0.05, 0.30, ink.r - max(ink.g, ink.b) * 1.65);
	COLOR.rgb = mix(ink, team.rgb * (0.36 + ink.r * 1.20), lacquer);
}
