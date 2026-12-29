class_name OriginalData
extends RefCounted
## Runtime reader for locally generated client/data/original/ files.

const DATA_DIR := "res://data/original"
var root_dir: String

var catalog: Dictionary = {}
var models_by_id: Dictionary = {}
var scenes_list: Array = []
var missions_list: Array = []
var _atlas_texture: ImageTexture
var _scene_cache: Dictionary = {}
var _mission_cache: Dictionary = {}


func _init(directory: String = DATA_DIR) -> void:
	root_dir = directory


func is_available() -> bool:
	return FileAccess.file_exists(root_dir.path_join("catalog.json"))


func load_catalog() -> bool:
	if not is_available():
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(root_dir.path_join("catalog.json")))
	if not (parsed is Dictionary):
		return false
	catalog = parsed
	models_by_id.clear()
	for m: Dictionary in catalog.get("models", []):
		models_by_id[str(m.get("id", ""))] = m
	scenes_list = catalog.get("scenes", [])
	missions_list = catalog.get("missions", [])
	return true


func get_atlas_texture() -> ImageTexture:
	if _atlas_texture != null:
		return _atlas_texture
	var atlas_info: Dictionary = catalog.get("ground_atlas", {})
	var file_name: String = str(atlas_info.get("file", "ground_atlas.png"))
	var path := ProjectSettings.globalize_path(root_dir.path_join(file_name))
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null:
		return null
	_atlas_texture = ImageTexture.create_from_image(img)
	return _atlas_texture


func load_scene(scene_id: String) -> Dictionary:
	if _scene_cache.has(scene_id):
		return _scene_cache[scene_id]
	var path := "%s/scenes/%s.json" % [root_dir, scene_id]
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {}
	var scene: Dictionary = parsed
	scene["cells_raw"] = Marshalls.base64_to_raw(str(scene.get("cells_b64", "")))
	_scene_cache[scene_id] = scene
	return scene


func load_mission(mission_id: String) -> Dictionary:
	if _mission_cache.has(mission_id):
		return _mission_cache[mission_id]
	var path := "%s/missions/%s.json" % [root_dir, mission_id]
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {}
	_mission_cache[mission_id] = parsed
	return parsed


func missions_for_scene(scene_id: String) -> Array:
	var out: Array = []
	for m: Dictionary in missions_list:
		var slots: Array = m.get("scenes", [])
		if scene_id in slots:
			out.append(m)
	return out


static func cell_info(scene: Dictionary, x: int, y: int) -> Dictionary:
	var w := int(scene.get("width", 0))
	var h := int(scene.get("height", 0))
	if x < 0 or y < 0 or x >= w or y >= h:
		return {}
	var raw: PackedByteArray = scene.get("cells_raw", PackedByteArray())
	var off := (y * w + x) * 8
	if off + 8 > raw.size():
		return {}
	var base_tile := raw.decode_u16(off)
	var cover_tile := raw.decode_u16(off + 2)
	var flags := raw.decode_u16(off + 4)
	var walkable := ((flags & 0x8000) == 0) and ((flags & 0x000F) != 0)
	return {
		"x": x, "y": y, "base": base_tile, "cover": cover_tile,
		"flags": flags, "walkable": walkable
	}


static func build_ground_textures(scene: Dictionary) -> Dictionary:
	var w := int(scene.get("width", 128))
	var h := int(scene.get("height", 128))
	var raw: PackedByteArray = scene.get("cells_raw", PackedByteArray())
	var total := w * h
	var cell_bytes := PackedByteArray()
	cell_bytes.resize(total * 4)
	var walk_bytes := PackedByteArray()
	walk_bytes.resize(total)
	for i in total:
		var off := i * 8
		var base_tile := raw.decode_u16(off)
		var cover_tile := raw.decode_u16(off + 2)
		var flags := raw.decode_u16(off + 4)
		var p := i * 4
		cell_bytes[p] = base_tile & 0xFF
		cell_bytes[p + 1] = (base_tile >> 8) & 0xFF
		cell_bytes[p + 2] = cover_tile & 0xFF
		cell_bytes[p + 3] = (cover_tile >> 8) & 0xFF
		var walkable := ((flags & 0x8000) == 0) and ((flags & 0x000F) != 0)
		walk_bytes[i] = 255 if walkable else 0
	var cell_img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, cell_bytes)
	var walk_img := Image.create_from_data(w, h, false, Image.FORMAT_R8, walk_bytes)
	return {
		"cell_tex": ImageTexture.create_from_image(cell_img),
		"walk_tex": ImageTexture.create_from_image(walk_img),
	}
