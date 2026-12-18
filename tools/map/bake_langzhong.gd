extends SceneTree

const TerrainPaint := preload("res://scripts/rts/map/langzhong_landscape.gd")
const DIRECTORY := "res://scenes/maps/langzhong_cells"
const OUTPUT := DIRECTORY + "/terrain3d_00_00.res"
const LAYOUT_FILE := "res://data/mvp/multi03.json"


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var layouts: Array = JSON.parse_string(FileAccess.get_file_as_string(LAYOUT_FILE))
	var layout: Dictionary = layouts[0]
	var rows: Array = layout.ground
	if rows.size() != 128:
		quit(1)
		return
	for row: String in rows:
		if row.length() != 128 or not row.replace("#", "").replace(".", "").is_empty():
			push_error("Unexpected Langzhong ground classes or dimensions")
			quit(1)
			return
	if OS.get_cmdline_user_args().has("--verify"):
		quit(0 if _verify(rows) else 1)
		return
	if FileAccess.file_exists(OUTPUT):
		print("Existing editable terrain ", OUTPUT)
		quit()
		return
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK:
		quit(1)
		return
	var terrain := Terrain3D.new()
	terrain.free_editor_textures = false
	root.add_child(terrain)
	terrain.region_size = Terrain3D.SIZE_128
	TerrainPaint.new(layout).prepare(terrain)
	terrain.data.save_directory(DIRECTORY)
	terrain.free()
	quit(0 if _verify(rows) else 1)


func _verify(rows: Array) -> bool:
	var region := ResourceLoader.load(OUTPUT, "", ResourceLoader.CACHE_MODE_IGNORE) as Terrain3DRegion
	if region == null:
		return false
	var heights := region.get_height_map()
	var controls := region.get_control_map()
	if heights.get_size() != Vector2i(128, 128) or controls.get_size() != heights.get_size():
		push_error("Expected a 128-square region, found height %s and control %s" % [heights.get_size(), controls.get_size()])
		return false
	var control_bytes := controls.get_data()
	var present := 0
	for z in 128:
		for x in 128:
			var active: bool = rows[z][x] == "."
			var expected := Terrain3DUtil.enc_base(0 if active else 3)
			if heights.get_pixel(x, z).r != 0.0 or control_bytes.decode_u32(4 * (128 * z + x)) != expected:
				push_error("Langzhong terrain differs at (%s,%s)" % [x, z])
				return false
			if active:
				present += 1
	print("Verified 16384 flat cells, flag present ", present, ", flag absent ", 16384 - present)
	return present == 13812
