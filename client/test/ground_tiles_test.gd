extends SceneTree
## GPU regression: godot --path client --audio-driver Dummy -s res://test/ground_tiles_test.gd

const TILES := preload("res://scenes/maps/ground_tiles.gdshaderinc")


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("Ground tile rendering skipped (requires a graphics device)")
		quit()
		return
	_run.call_deferred()


func _run() -> void:
	# Neighbours in the map have unrelated atlas locations. Magenta catches leaks.
	var atlas := Image.create_empty(512, 544, false, Image.FORMAT_RGBA8)
	atlas.fill(Color.MAGENTA)
	var reference := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	var cells := PackedByteArray()
	cells.resize(16)
	var colors := [Color.RED, Color.GREEN, Color.BLUE, Color.WHITE]
	for i in 4:
		var id: int = [257, 4, 66, 260][i]
		var origin := Vector2i(id % 16, id / 16) * 32
		var target := Vector2i(i % 2, i / 2) * 32
		atlas.fill_rect(Rect2i(origin, Vector2i(32, 32)), colors[i])
		reference.fill_rect(Rect2i(target, Vector2i(32, 32)), colors[i])
		cells.encode_u16(i * 4, id)
		cells.encode_u16(i * 4 + 2, 65535)
	# A transparent cover leaves the upper left visible. Mark the last
	# column so the test also distinguishes the two sides of the tile.
	atlas.fill_rect(Rect2i(0, 0, 32, 32), Color.TRANSPARENT)
	cells.encode_u16(2, 0)
	atlas.fill_rect(Rect2i(63, 512, 1, 32), Color.YELLOW)
	reference.fill_rect(Rect2i(31, 0, 1, 32), Color.YELLOW)
	# The lower right is an opaque cover over green. Its high byte matters too.
	cells.encode_u16(12, 4)
	cells.encode_u16(14, 260)
	var indices := Image.create_from_data(2, 2, false, Image.FORMAT_RGBA8, cells)
	var shader := Shader.new()
	shader.code = "shader_type canvas_item;\n" + TILES.code + """
uniform sampler2D reference : source_color, filter_linear, repeat_disable;
void fragment() {
	vec3 error = abs(ground_color(UV * 2.0) - texture(reference, UV).rgb);
	COLOR = vec4(1.0 - error, 1.0);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("ground_atlas", ImageTexture.create_from_image(atlas))
	material.set_shader_parameter("cell_tex", ImageTexture.create_from_image(indices))
	material.set_shader_parameter("atlas_grid", Vector2(16, 17))
	material.set_shader_parameter("tile_count", 272)
	material.set_shader_parameter("reference", ImageTexture.create_from_image(reference))
	var viewport := SubViewport.new()
	viewport.size = Vector2i(257, 257) # Center pixel lies exactly on the four-cell junction.
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var rect := ColorRect.new()
	rect.color = Color.BLACK # An uncompiled shader must not pass as zero error.
	rect.size = viewport.size
	rect.material = material
	viewport.add_child(rect)
	await RenderingServer.frame_post_draw
	var result := viewport.get_texture().get_image()
	result.convert(Image.FORMAT_RGB8)
	var peak := 0
	for value in result.get_data():
		peak = maxi(peak, 255 - value)
	print("Ground tile filtering vs continuous texture: max channel error %d/255" % peak)
	quit(1 if peak > 2 else 0)
