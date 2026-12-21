shader_type spatial;

instance uniform float lift : hint_range(0.0, 1.0) = 0.0;
varying vec3 iron;

void vertex() {
	iron = VERTEX;
	// Feed the bars into the lintel without poking through the balcony above.
	VERTEX.y = min(4.98, VERTEX.y + lift * 4.98);
}

void fragment() {
	bool rivet = iron.z > 0.176;
	bool strap = iron.z > 0.086;
	vec3 steel = strap ? vec3(0.105, 0.077, 0.052) : vec3(0.045, 0.042, 0.04);
	float edge = strap ? mod(iron.y - 0.65 + 0.605, 1.21) - 0.605 : mod(iron.x + 0.245, 0.49) - 0.245;
	float bevel = smoothstep(0.64, 0.96, abs(edge) / (strap ? 0.105 : 0.085));
	vec2 fleck = floor(iron.xy * 50.0);
	float grain = fract(sin(dot(fleck, vec2(12.23, 43.56))) * 4271.79);
	steel *= 0.78 + grain * 0.24 + bevel * (edge > 0.0 ? 0.9 : -0.4);
	ALBEDO = rivet ? vec3(0.50, 0.25, 0.067) : steel;
	METALLIC = rivet ? 0.45 : 0.32;
	ROUGHNESS = rivet ? 0.34 : 0.57;
}
