extends "res://scripts/rts/map/skirmish_landscape.gd"
## The two surface slots display the map's loaded cell flags. Original heights are unknown.

func _init(definition: Dictionary) -> void:
	super(definition)


func river_distance(_spot: Vector2) -> float:
	return INF


func prepare(terrain: Terrain3D) -> void:
	if terrain.data.has_region(Vector2i.ZERO):
		return
	var edge: int = layout.ground.size()
	var controls := PackedByteArray()
	controls.resize(edge * edge * 4)
	heights = Image.create_empty(edge, edge, false, Image.FORMAT_RF)
	heights.fill(Color(0, 0, 0))
	for z in edge:
		var row: String = layout.ground[z]
		for x in edge:
			var surface := 0 if row[x] == "." else 3
			controls.encode_u32(4 * (z * edge + x), Terrain3DUtil.enc_base(surface))
	var control_map := Image.create_from_data(edge, edge, false, Image.FORMAT_RF, controls)
	terrain.data.import_images([heights, control_map, null], Vector3.ZERO)

const GROUND_CACHE := "res://.godot/langzhong-native-ground.png"

func read_overview(terrain: Terrain3D) -> void:
	if layout.has("tiles"):
		_read_tiles(terrain)
		return
	var cache_path: String = layout.get("ground_cache", GROUND_CACHE)
	if not FileAccess.file_exists(cache_path):
		push_warning("Langzhong native terrain cache missing. Run tools/map/import_langzhong_ground.py.")
		super.read_overview(terrain)
		return
	var ground := Image.load_from_file(ProjectSettings.globalize_path(cache_path))
	if ground == null or ground.get_size() != Vector2i(4096, 4096):
		push_error("Invalid Langzhong terrain cache")
		super.read_overview(terrain)
		return
	if DisplayServer.get_name() != "headless":
		ground.generate_mipmaps()
		var material := terrain.material
		var template := RenderingServer.shader_get_code(material.get_shader_rid())
		var fragment := template.find("void fragment()")
		if fragment < 0:
			push_error("Terrain3D vertex shader unavailable")
		else:
			var shader := Shader.new()
			shader.code = template.left(fragment) + """
uniform sampler2D native_ground : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
void fragment() {
	if (any(lessThan(v_vertex.xz, vec2(0.0))) || any(greaterThanEqual(v_vertex.xz, vec2(128.0)))) { discard; }
	ALBEDO = texture(native_ground, v_vertex.xz / 128.0).rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""
			material.shader_override = shader
			material.shader_override_enabled = true
			material.set_shader_param("native_ground", ImageTexture.create_from_image(ground))
	ground.clear_mipmaps()
	ground.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	colors = ground


func _read_tiles(terrain: Terrain3D) -> void:
	var edge: int = layout.ground.size()
	var survey := Marshalls.base64_to_raw(layout.survey).decompress(edge * edge * 3, FileAccess.COMPRESSION_DEFLATE)
	colors = Image.create_from_data(edge, edge, false, Image.FORMAT_RGB8, survey)
	if DisplayServer.get_name() == "headless":
		return
	# Two little-endian tile ids per cell. Share the atlas across all interiors instead
	# of allocating a 4096² (8192² on large fields) ground texture per viewport.
	var bytes := Marshalls.base64_to_raw(layout.tiles).decompress(edge * edge * 4, FileAccess.COMPRESSION_DEFLATE)
	var cells := Image.create_from_data(edge, edge, false, Image.FORMAT_RGBA8, bytes)
	var material := terrain.material
	var template := RenderingServer.shader_get_code(material.get_shader_rid())
	var shader := Shader.new()
	var tiles := preload("res://scenes/maps/ground_tiles.gdshaderinc")
	shader.code = template.left(template.find("void fragment()")) + tiles.code + """
void fragment() {
	vec2 pos = v_vertex.xz;
	if (any(lessThan(pos, vec2(0.0))) || any(greaterThanEqual(pos, vec2(textureSize(cell_tex, 0))))) discard;
	ALBEDO = ground_color(pos);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""
	material.shader_override = shader
	material.shader_override_enabled = true
	material.set_shader_param("ground_atlas", preload("res://assets/skirmish_ground.png"))
	material.set_shader_param("cell_tex", ImageTexture.create_from_image(cells))
