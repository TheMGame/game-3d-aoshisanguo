shader_type spatial;
render_mode depth_draw_never, cull_disabled;

uniform vec4 faction : source_color;
uniform sampler2D fabric : source_color, filter_linear_mipmap;
varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	// The single atlas has white piping on straw-colored cloth and two signs.
	// Sample the fine trim before mipmapping blends it into the canvas.
	if (height < 0.82 || height > 2.26 || (height > 1.36 && height < 1.63)) discard;
	vec3 dye = textureLod(fabric, UV, 2.1).rgb;
	float border = smoothstep(0.17, 0.28, min(min(dye.r, dye.g), dye.b));
	if (border <= 0.0) discard;
	ALBEDO = faction.rgb * (0.36 + 0.32 * dye.r);
	ALPHA = border;
	ROUGHNESS = 0.91;
}
