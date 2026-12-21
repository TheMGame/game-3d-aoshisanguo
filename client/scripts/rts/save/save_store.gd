extends RefCounted
## One named save per file. The title never becomes part of a path.
## Each slot contains a small index record, an optional picture, and a
## checksummed snapshot made solely from values and local entity IDs.

const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const SimMath := preload("res://scripts/sim/sim_math.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const MATCH := "res://scenes/mvp/multi03_opening.tscn"
const TAG := "SFTX3D.SAVE"
const VERSION := 1
const EXT := ".sav"
const MAX_SIZE := 64 * 1024 * 1024
const BAD_FILE := "进度文件已损坏或不完整。"
const INVALID := "找不到该进度文件。"

var directory := "user://saves"
var error := ""
var busy := false


func _path(id: String) -> String:
	if id.length() != 24 or not id.is_valid_hex_number(false):
		return ""
	return directory.path_join(id + EXT)


func _checksum(data: PackedByteArray) -> PackedByteArray:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish()


func _read(path: String, load_state := false, picture := false) -> Dictionary:
	error = INVALID
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	error = BAD_FILE
	var tag := file.get_buffer(TAG.length())
	if tag.size() != TAG.length() or file.get_length() < TAG.length() + 48:
		return {}
	if not SimMath.save_header_valid(file.get_32(), tag == TAG.to_ascii_buffer()):
		error = "进度文件版本不兼容。"
		return {}
	var info_size := file.get_32()
	var preview_size := file.get_32()
	var size := file.get_32()
	var checksum := file.get_buffer(32)
	if info_size < 4 or info_size > 4096 or preview_size > 1048576 or size < 4 or size > MAX_SIZE:
		return {}
	if file.get_length() != file.get_position() + info_size + preview_size + size:
		return {}
	# Check the whole file before interpreting either the name or the picture.
	# Listing saves still avoids instantiating the unit and map dictionaries.
	var body := file.get_buffer(info_size + preview_size + size)
	if _checksum(body) != checksum:
		return {}
	var info: Variant = bytes_to_var(body.slice(0, info_size))
	if not info is Dictionary or not _valid_header(info):
		return {}
	var result := {"info": info}
	if picture:
		result.picture = body.slice(info_size, info_size + preview_size)
	if load_state:
		var data: Variant = bytes_to_var(body.slice(info_size + preview_size))
		if not data is Dictionary or not Snapshot.valid(data):
			return {}
		result.state = data
	error = ""
	return result


func _valid_header(info: Dictionary) -> bool:
	for key in ["name", "scenario", "player", "city"]:
		if not info.get(key) is String:
			return false
	return info.get("timestamp") is int and info.get("elapsed") is float and info.elapsed >= 0.0


func entries() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	error = ""
	if not DirAccess.dir_exists_absolute(directory):
		return list
	var dir := DirAccess.open(directory)
	if dir == null:
		error = "无法打开进度目录。"
		return list
	for file_name in dir.get_files():
		if not file_name.ends_with(EXT):
			continue
		var id := file_name.trim_suffix(EXT)
		var path := _path(id)
		if path.is_empty():
			continue
		var record := _read(path)
		var meta: Dictionary = record.get("info", {"name": "无法读取的进度", "player": "", "city": "", "scenario": "",
				"elapsed": 0.0, "timestamp": FileAccess.get_modified_time(path)})
		meta.merge({"id": id, "valid": not record.is_empty(), "error": error}, true)
		list.append(meta)
	list.sort_custom(func(a, b): return a.timestamp > b.timestamp)
	error = ""
	return list


func preview(id: String) -> Texture2D:
	var path := _path(id)
	if path.is_empty():
		return null
	var result := _read(path, false, true)
	if result.is_empty() or result.picture.is_empty():
		return null
	var image := Image.new()
	if image.load_jpg_from_buffer(result.picture) != OK:
		return null
	return ImageTexture.create_from_image(image)


func _thumbnail(game: Opening) -> PackedByteArray:
	if DisplayServer.get_name() == "headless":
		return PackedByteArray()
	var viewport := game.views[game.active_map].get_node("Viewport") as SubViewport
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		return PackedByteArray()
	image.resize(448, clampi(roundi(448.0 * image.get_height() / image.get_width()), 1, 448), Image.INTERPOLATE_LANCZOS)
	return image.save_jpg_to_buffer(0.87)


func write(ui: Control, title: String, overwrite_id := "") -> Dictionary:
	error = ""
	var game := ui.get_node_or_null("Match") as Opening
	if busy or game == null or game.loading or game.finished:
		error = "当前无法保存进度。"
		return {}
	title = title.strip_edges()
	if title.is_empty() or title.length() > 40 or title.contains("\n") or title.contains("\r"):
		error = "请输入 1 到 40 个字的进度名称。"
		return {}
	var id := overwrite_id if not overwrite_id.is_empty() else Crypto.new().generate_random_bytes(12).hex_encode()
	var path := _path(id)
	if path.is_empty() or (not overwrite_id.is_empty() and not FileAccess.file_exists(path)):
		error = INVALID
		return {}
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		error = "无法创建进度目录。"
		return {}
	var meta := {"name": title, "scenario": str(game.config.scenario_name), "city": str(game.config.maps[game.active_map].label),
			"player": game.player_name, "elapsed": game.elapsed, "timestamp": int(Time.get_unix_time_from_system())}
	var header := var_to_bytes(meta)
	var thumbnail := _thumbnail(game)
	var data := Snapshot.new().capture(ui)
	if not Snapshot.valid(data):
		error = "当前对局数据不完整，未保存进度。"
		return {}
	var payload := var_to_bytes(data)
	var body := header.duplicate()
	body.append_array(thumbnail)
	body.append_array(payload)
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		error = "无法写入进度目录。"
		return {}
	file.store_buffer(TAG.to_ascii_buffer())
	file.store_32(VERSION)
	file.store_32(header.size())
	file.store_32(thumbnail.size())
	file.store_32(payload.size())
	file.store_buffer(_checksum(body))
	file.store_buffer(body)
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	# Check exactly what was written before committing a new or overwritten slot.
	if not ok or _read(temp, true).is_empty():
		DirAccess.remove_absolute(temp)
		error = "保存进度失败，原有文件未更改。"
		return {}
	if DirAccess.rename_absolute(temp, path) != OK:
		DirAccess.remove_absolute(temp)
		error = "无法写入进度文件，请检查磁盘空间和目录权限。"
		return {}
	meta.merge({"id": id, "valid": true, "error": ""})
	return meta


func remove(id: String) -> bool:
	var path := _path(id)
	if busy or path.is_empty() or DirAccess.remove_absolute(path) != OK:
		error = "删除进度失败。"
		return false
	error = ""
	return true


func load_game(owner: Control, id: String, progress := Callable()) -> bool:
	if busy:
		return false
	var path := _path(id)
	if path.is_empty():
		error = INVALID
		return false
	var record := _read(path, true)
	if record.is_empty():
		return false
	busy = true
	var tree := owner.get_tree()
	var ui := (load(MATCH) as PackedScene).instantiate() as Control
	var game := ui.get_node("Match") as Opening
	ui.saves.directory = directory
	ui.process_mode = Node.PROCESS_MODE_DISABLED
	ui.hide()
	var snapshot := Snapshot.new()
	snapshot.prepare(game, record.state)
	game.loading_step = progress
	tree.root.add_child(ui)
	if game.loading:
		await game.initialized
	game.loading_step = Callable()
	if not snapshot.restore(ui, record.state):
		ui.queue_free()
		error = "无法恢复这份进度，地图或对局数据已变化。"
		busy = false
		return false
	owner.hide()
	tree.current_scene = ui
	ui.show()
	ui.process_mode = Node.PROCESS_MODE_INHERIT
	owner.queue_free()
	busy = false
	return true
