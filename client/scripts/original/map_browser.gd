class_name OriginalMapBrowser
extends Control
## Interactive 3D browser for all 91 original scenes and 37 missions.

const DataLoader := preload("res://scripts/original/original_data.gd")
const AppearanceReg := preload("res://scripts/original/original_appearance.gd")
const GROUND_SHADER := preload("res://scripts/original/original_ground.gdshader")
const DEFAULT_SCENE := "small17_langzhong_128"
const DEFAULT_PITCH := 30.0
const DEFAULT_YAW := 0.0
const DEFAULT_SIZE := 35.0

var data := DataLoader.new()
var appearance := AppearanceReg.new()

var current_scene: Dictionary = {}
var current_mission: Dictionary = {}
var current_objects: Array = []
var selected_object: Dictionary = {}
var force_placeholder := false
var show_labels := true
var show_walkable := false
var show_grid := false

var _filtered_scenes: Array = []
var _matching_missions: Array = []
var _camera_target := Vector3(64.0, 0.0, 64.0)
var _camera_yaw := DEFAULT_YAW
var _camera_pitch := DEFAULT_PITCH
var _camera_size := DEFAULT_SIZE
var _dragging_pan := false
var _dragging_rot := false
var _last_mouse := Vector2.ZERO

var _viewport_container: SubViewportContainer
var _viewport: SubViewport
var _world: Node3D
var _camera: Camera3D
var _ground_mesh: MeshInstance3D
var _ground_mat: ShaderMaterial
var _objects_root: Node3D
var _mask_mesh: MeshInstance3D

var _search_input: LineEdit
var _scene_select: OptionButton
var _mission_select: OptionButton
var _walk_toggle: CheckButton
var _grid_toggle: CheckButton
var _placeholder_toggle: CheckButton
var _label_toggle: CheckButton
var _status_label: Label
var _inspector: RichTextLabel


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_ui()
	_build_world()
	if not data.load_catalog():
		_inspector.text = "[color=#e07060]未找到原版导入数据。[/color]\n\n请在项目根目录运行：\n[code]python tools/original/import_all.py \"sanguo-three-kingdoms-research/original/Dragon Throne - Battle of Red Cliffs\"[/code]"
		_status_label.text = "缺少 client/data/original/catalog.json"
		return
	_populate_scene_list("")
	var initial := DEFAULT_SCENE
	if not _select_scene_by_id(initial) and not _filtered_scenes.is_empty():
		_select_scene_by_id(str(_filtered_scenes[0].get("id", "")))


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#121718")
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(bg)

	var root_box := VBoxContainer.new()
	root_box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	root_box.add_theme_constant_override("separation", 0)
	add_child(root_box)

	var top_panel := PanelContainer.new()
	var top_style := StyleBoxFlat.new()
	top_style.bg_color = Color("#1d1c17")
	top_style.border_width_bottom = 1
	top_style.border_color = Color("#6c5b3e")
	top_style.content_margin_left = 10
	top_style.content_margin_right = 10
	top_style.content_margin_top = 6
	top_style.content_margin_bottom = 6
	top_panel.add_theme_stylebox_override("panel", top_style)
	root_box.add_child(top_panel)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	top_panel.add_child(bar)

	var title := Label.new()
	title.text = "原版地图浏览器"
	title.add_theme_color_override("font_color", Color("#dfbc76"))
	bar.add_child(title)

	_search_input = LineEdit.new()
	_search_input.placeholder_text = "筛选场景..."
	_search_input.custom_minimum_size = Vector2(130, 0)
	_search_input.text_changed.connect(_populate_scene_list)
	bar.add_child(_search_input)

	_scene_select = OptionButton.new()
	_scene_select.custom_minimum_size = Vector2(260, 0)
	_scene_select.item_selected.connect(_on_scene_selected)
	bar.add_child(_scene_select)

	_mission_select = OptionButton.new()
	_mission_select.custom_minimum_size = Vector2(170, 0)
	_mission_select.tooltip_text = "叠加任务初始对象 (.tsk/.int)"
	_mission_select.item_selected.connect(_on_mission_selected)
	bar.add_child(_mission_select)

	_walk_toggle = CheckButton.new()
	_walk_toggle.text = "通行层"
	_walk_toggle.toggled.connect(func(v: bool):
		show_walkable = v
		if _ground_mat != null:
			_ground_mat.set_shader_parameter("show_walkable", 1.0 if v else 0.0))
	bar.add_child(_walk_toggle)

	_grid_toggle = CheckButton.new()
	_grid_toggle.text = "网格"
	_grid_toggle.toggled.connect(func(v: bool):
		show_grid = v
		if _ground_mat != null:
			_ground_mat.set_shader_parameter("show_grid", 1.0 if v else 0.0))
	bar.add_child(_grid_toggle)

	_placeholder_toggle = CheckButton.new()
	_placeholder_toggle.text = "强制方块"
	_placeholder_toggle.toggled.connect(func(v: bool):
		force_placeholder = v
		_rebuild_objects())
	bar.add_child(_placeholder_toggle)

	_label_toggle = CheckButton.new()
	_label_toggle.text = "标签"
	_label_toggle.button_pressed = true
	_label_toggle.toggled.connect(func(v: bool):
		show_labels = v
		_rebuild_objects())
	bar.add_child(_label_toggle)

	var reset_btn := Button.new()
	reset_btn.text = "复位视角 (R)"
	reset_btn.pressed.connect(reset_camera)
	bar.add_child(reset_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var back_btn := Button.new()
	back_btn.text = "返回"
	back_btn.pressed.connect(func():
		if ResourceLoader.exists("res://scenes/mvp/game_setup.tscn"):
			get_tree().change_scene_to_file("res://scenes/mvp/game_setup.tscn"))
	bar.add_child(back_btn)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_box.add_child(split)

	_viewport_container = SubViewportContainer.new()
	_viewport_container.stretch = true
	_viewport_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_viewport_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewport_container.gui_input.connect(_on_viewport_input)
	split.add_child(_viewport_container)

	_viewport = SubViewport.new()
	_viewport.handle_input_locally = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport_container.add_child(_viewport)

	var side := PanelContainer.new()
	side.custom_minimum_size = Vector2(330, 0)
	var side_style := StyleBoxFlat.new()
	side_style.bg_color = Color("#181814")
	side_style.border_width_left = 1
	side_style.border_color = Color("#6c5b3e")
	side_style.content_margin_left = 10
	side_style.content_margin_right = 10
	side_style.content_margin_top = 8
	side_style.content_margin_bottom = 8
	side.add_theme_stylebox_override("panel", side_style)
	split.add_child(side)

	var side_box := VBoxContainer.new()
	side_box.add_theme_constant_override("separation", 6)
	side.add_child(side_box)

	_status_label = Label.new()
	_status_label.text = "加载中..."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_color_override("font_color", Color("#dfbc76"))
	side_box.add_child(_status_label)

	var sep := HSeparator.new()
	side_box.add_child(sep)

	_inspector = RichTextLabel.new()
	_inspector.bbcode_enabled = true
	_inspector.selection_enabled = true
	_inspector.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector.text = "左键点击地图查看地格与对象详情。\nWASD/中键拖动平移，滚轮缩放，右键拖动或 Q/E 旋转，R 复位。"
	side_box.add_child(_inspector)


func _build_world() -> void:
	_world = Node3D.new()
	_world.name = "World"
	_viewport.add_child(_world)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#101516")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#d8d3c8")
	env.ambient_light_energy = 0.72
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_world.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	sun.light_energy = 1.05
	sun.shadow_enabled = false
	_world.add_child(sun)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.near = 1.0
	_camera.far = 400.0
	_world.add_child(_camera)

	_ground_mesh = MeshInstance3D.new()
	_ground_mesh.name = "Ground"
	_world.add_child(_ground_mesh)

	_objects_root = Node3D.new()
	_objects_root.name = "Objects"
	_world.add_child(_objects_root)

	_mask_mesh = MeshInstance3D.new()
	_mask_mesh.name = "SelectionMask"
	_world.add_child(_mask_mesh)

	_apply_camera()


func _populate_scene_list(query: String) -> void:
	var q := query.strip_edges().to_lower()
	_filtered_scenes.clear()
	_scene_select.clear()
	for entry: Dictionary in data.scenes_list:
		var sid: String = str(entry.get("id", ""))
		var folder: String = str(entry.get("folder", ""))
		if not q.is_empty() and q not in sid.to_lower() and q not in folder.to_lower():
			continue
		_filtered_scenes.append(entry)
		var label := "%s (%dx%d · %d)" % [sid, int(entry.get("width", 0)), int(entry.get("height", 0)),
			int(entry.get("objects", 0))]
		_scene_select.add_item(label)


func _select_scene_by_id(scene_id: String) -> bool:
	for i in _filtered_scenes.size():
		if str(_filtered_scenes[i].get("id", "")) == scene_id:
			_scene_select.select(i)
			open_scene(scene_id)
			return true
	return false


func _on_scene_selected(index: int) -> void:
	if index < 0 or index >= _filtered_scenes.size():
		return
	open_scene(str(_filtered_scenes[index].get("id", "")))


func open_scene(scene_id: String, mission_id: String = "") -> bool:
	var scene := data.load_scene(scene_id)
	if scene.is_empty():
		return false
	current_scene = scene
	current_mission = {}
	selected_object = {}
	_mask_mesh.mesh = null

	var w := int(scene.get("width", 128))
	var h := int(scene.get("height", 128))
	_setup_ground(w, h)

	_matching_missions = data.missions_for_scene(scene_id)
	_mission_select.clear()
	_mission_select.add_item("任务叠加：无")
	var pick_idx := 0
	for i in _matching_missions.size():
		var m: Dictionary = _matching_missions[i]
		var mid: String = str(m.get("id", ""))
		_mission_select.add_item("任务：%s (%d)" % [mid, int(m.get("objects", 0))])
		if mid == mission_id:
			pick_idx = i + 1
	_mission_select.select(pick_idx)
	if pick_idx > 0:
		current_mission = data.load_mission(mission_id)

	_camera_target = Vector3(w * 0.5, 0.0, h * 0.5)
	_camera_yaw = DEFAULT_YAW
	_camera_pitch = DEFAULT_PITCH
	_camera_size = DEFAULT_SIZE
	_apply_camera()

	_rebuild_objects()
	return true


func _on_mission_selected(index: int) -> void:
	if index <= 0 or index - 1 >= _matching_missions.size():
		current_mission = {}
	else:
		var mid: String = str(_matching_missions[index - 1].get("id", ""))
		current_mission = data.load_mission(mid)
	_rebuild_objects()


func _setup_ground(w: int, h: int) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(float(w), float(h))
	_ground_mesh.mesh = plane
	_ground_mesh.position = Vector3(w * 0.5, 0.0, h * 0.5)

	if _ground_mat == null:
		_ground_mat = ShaderMaterial.new()
		_ground_mat.shader = GROUND_SHADER
		var atlas_info: Dictionary = data.catalog.get("ground_atlas", {})
		var cols := int(atlas_info.get("columns", 96))
		var count := int(atlas_info.get("count", 8704))
		var rows := int(ceili(float(count) / float(cols)))
		_ground_mat.set_shader_parameter("atlas_grid", Vector2(cols, rows))
		_ground_mat.set_shader_parameter("tile_count", count)
		_ground_mat.set_shader_parameter("tile_px", float(atlas_info.get("tile", 32)))
		var atlas_tex := data.get_atlas_texture()
		if atlas_tex != null:
			_ground_mat.set_shader_parameter("ground_atlas", atlas_tex)

	var textures := DataLoader.build_ground_textures(current_scene)
	_ground_mat.set_shader_parameter("cell_tex", textures.cell_tex)
	_ground_mat.set_shader_parameter("walk_tex", textures.walk_tex)
	_ground_mat.set_shader_parameter("map_size", Vector2(float(w), float(h)))
	_ground_mat.set_shader_parameter("show_walkable", 1.0 if show_walkable else 0.0)
	_ground_mat.set_shader_parameter("show_grid", 1.0 if show_grid else 0.0)
	_ground_mesh.material_override = _ground_mat


func _rebuild_objects() -> void:
	for child in _objects_root.get_children():
		_objects_root.remove_child(child)
		child.queue_free()
	current_objects.clear()
	if current_scene.is_empty():
		return

	var sid: String = str(current_scene.get("id", ""))
	var all_records: Array = []
	for obj: Dictionary in current_scene.get("objects", []):
		var copy := obj.duplicate()
		copy["_source"] = "scene"
		all_records.append(copy)

	if not current_mission.is_empty():
		for obj: Dictionary in current_mission.get("objects", []):
			if str(obj.get("scene", "")) == sid:
				var copy := obj.duplicate()
				copy["_source"] = "mission:" + str(current_mission.get("id", ""))
				all_records.append(copy)

	var glb_count := 0
	var placeholder_count := 0
	for rec: Dictionary in all_records:
		var mid: String = str(rec.get("model", ""))
		var mdef: Dictionary = data.models_by_id.get(mid, {})
		var used_glb := (not force_placeholder) and appearance.has_asset(mdef)
		var node := appearance.create_visual(mdef, rec, force_placeholder, show_labels)
		if used_glb:
			glb_count += 1
		else:
			placeholder_count += 1
		var at: Array = rec.get("at", [0.5, 0.5])
		node.position = Vector3(float(at[0]), 0.0, float(at[1]))
		_objects_root.add_child(node)
		current_objects.append(rec)

	var stats: Dictionary = current_scene.get("stats", {})
	var w := int(current_scene.get("width", 0))
	var h := int(current_scene.get("height", 0))
	_status_label.text = "%s (%dx%d)\n可走格：%d / %d  ·  对象：%d（3D：%d，方块：%d）" % [
		sid, w, h, int(stats.get("walkable_cells", 0)), w * h,
		current_objects.size(), glb_count, placeholder_count]


func reset_camera() -> void:
	if not current_scene.is_empty():
		_camera_target = Vector3(int(current_scene.get("width", 128)) * 0.5, 0.0,
			int(current_scene.get("height", 128)) * 0.5)
	_camera_yaw = DEFAULT_YAW
	_camera_pitch = DEFAULT_PITCH
	_camera_size = DEFAULT_SIZE
	_apply_camera()


func _apply_camera() -> void:
	if _camera == null:
		return
	var pitch := deg_to_rad(_camera_pitch)
	var yaw := deg_to_rad(_camera_yaw)
	var backward := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	_camera.size = _camera_size
	_camera.position = _camera_target + backward * 120.0
	_camera.rotation = Vector3(-pitch, yaw, 0.0)


func _process(delta: float) -> void:
	if current_scene.is_empty():
		return
	if _search_input != null and _search_input.has_focus():
		return
	var pan := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))
			- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
			- float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	var rot := float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	if pan != Vector2.ZERO:
		var right := _camera.basis.x
		var forward := _camera.basis.z.slide(Vector3.UP).normalized()
		var speed := 32.0 * (_camera_size / 35.0)
		_camera_target += (right * pan.x + forward * pan.y).normalized() * speed * delta
		_clamp_target()
		_apply_camera()
	if rot != 0.0:
		_camera_yaw = fmod(_camera_yaw + rot * 65.0 * delta, 360.0)
		_apply_camera()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _search_input != null and _search_input.has_focus():
			return
		if event.physical_keycode == KEY_R:
			reset_camera()


func _clamp_target() -> void:
	var w := float(current_scene.get("width", 128))
	var h := float(current_scene.get("height", 128))
	_camera_target.x = clampf(_camera_target.x, 0.0, w)
	_camera_target.z = clampf(_camera_target.z, 0.0, h)


func _on_viewport_input(event: InputEvent) -> void:
	if current_scene.is_empty() or _camera == null:
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_camera_size = clampf(_camera_size * 0.88, 10.0, 160.0)
					_apply_camera()
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_camera_size = clampf(_camera_size / 0.88, 10.0, 160.0)
					_apply_camera()
			MOUSE_BUTTON_MIDDLE:
				_dragging_pan = event.pressed
				_last_mouse = event.position
			MOUSE_BUTTON_RIGHT:
				_dragging_rot = event.pressed
				_last_mouse = event.position
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_pick_at(event.position)
	elif event is InputEventMouseMotion:
		var diff: Vector2 = event.position - _last_mouse
		_last_mouse = event.position
		if _dragging_pan:
			var vp_h := maxf(1.0, _viewport_container.size.y)
			var world_per_px := _camera_size / vp_h
			var right := _camera.basis.x
			var forward := _camera.basis.z.slide(Vector3.UP).normalized()
			_camera_target -= right * diff.x * world_per_px
			_camera_target -= forward * diff.y * world_per_px / maxf(0.2, sin(deg_to_rad(_camera_pitch)))
			_clamp_target()
			_apply_camera()
		elif _dragging_rot:
			_camera_yaw = fmod(_camera_yaw - diff.x * 0.35, 360.0)
			_camera_pitch = clampf(_camera_pitch + diff.y * 0.25, 15.0, 75.0)
			_apply_camera()


func _pick_at(screen_pos: Vector2) -> void:
	var origin := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return
	var t := -origin.y / dir.y
	if t < 0.0:
		return
	var hit := origin + dir * t
	var cell := Vector2i(int(floor(hit.x)), int(floor(hit.z)))
	inspect_cell(cell, hit)


func inspect_cell(cell: Vector2i, hit: Vector3 = Vector3.ZERO) -> void:
	var cinfo := DataLoader.cell_info(current_scene, cell.x, cell.y)
	var picked := _find_object_at(cell, hit)
	selected_object = picked
	_draw_selection_mask(picked)

	var lines: Array[String] = []
	if not cinfo.is_empty():
		lines.append("[b][color=#dfbc76]地格 (%d, %d)[/color][/b]" % [cell.x, cell.y])
		lines.append("底层图块：%d  ·  覆盖图块：%s" % [int(cinfo.base),
			"无" if int(cinfo.cover) == 65535 else str(int(cinfo.cover))])
		lines.append("原始标志：0x%04X  ·  初始可走：%s" % [int(cinfo.flags),
			"[color=#66c27a]是[/color]" if bool(cinfo.walkable) else "[color=#e07060]否[/color]"])
		lines.append("")

	if picked.is_empty():
		lines.append("[color=#999999]此处无对象[/color]")
	else:
		var mid: String = str(picked.get("model", ""))
		var mdef: Dictionary = data.models_by_id.get(mid, {})
		var slot := appearance.resolve_slot(mdef)
		lines.append("[b][color=#dfbc76]%s  (%s)[/color][/b]" % [str(mdef.get("name", "?")), mid])
		lines.append("来源：%s  ·  序号：%d  ·  类别：%d" % [
			str(picked.get("_source", "scene")), int(picked.get("i", 0)), int(picked.get("cls", 0))])
		lines.append("原始坐标：%s (%s) → 世界 (%.2f, %.2f)" % [
			str(picked.get("origin", [])), str(picked.get("unit", "")),
			float(picked.at[0]), float(picked.at[1])])
		lines.append("耐久：%d  ·  费用：%s" % [int(mdef.get("hp", 0)),
			JSON.stringify(mdef.get("cost", {}))])
		if picked.has("capacity"):
			lines.append("木材储量：%d [color=#88b888][ORIGINAL][/color]" % int(picked.capacity))
		if picked.has("record_reserve"):
			lines.append("记录矿量：%d（运行时按分支覆盖）" % int(picked.record_reserve))
		var geom: Variant = mdef.get("geometry")
		if geom is Dictionary:
			lines.append("占地掩模：%dx%d  偏移：%s" % [
				int(geom.width), int(geom.height), str(geom.origin_offset)])
		else:
			lines.append("占地掩模：无（按 1x1 占位）")
		var ph: Dictionary = mdef.get("placeholder", {})
		lines.append("占位尺寸：%.1f × %.1f × %.2f" % [
			float(ph.get("width", 1)), float(ph.get("depth", 1)), float(ph.get("height", 1))])
		lines.append("外观槽：%s" % (str(slot.get("glb", "")) if not slot.is_empty() else "[color=#d8b06a]占位方块[/color]"))
		lines.append("数值来源：%s" % JSON.stringify(mdef.get("provenance", {})))
		lines.append("原始字段：%s" % str(picked.get("words", [])))

	_inspector.text = "\n".join(lines)


func _find_object_at(cell: Vector2i, hit: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := 3.5
	for rec: Dictionary in current_objects:
		var mid: String = str(rec.get("model", ""))
		var mdef: Dictionary = data.models_by_id.get(mid, {})
		var orig: Array = rec.get("origin", [0, 0])
		var geom: Variant = mdef.get("geometry")
		if geom is Dictionary and str(rec.get("unit", "")) == "cell":
			var off: Array = geom.get("origin_offset", [0, 0])
			var lx := cell.x - (int(orig[0]) + int(off[0]))
			var ly := cell.y - (int(orig[1]) + int(off[1]))
			if lx >= 0 and ly >= 0 and lx < int(geom.width) and ly < int(geom.height):
				var ch: String = str(geom.mask_rows[ly])[lx]
				if ch != ".":
					return rec
		var at: Array = rec.get("at", [0.0, 0.0])
		var d := Vector2(float(at[0]) - hit.x, float(at[1]) - hit.z).length()
		if d < best_dist:
			best_dist = d
			best = rec
	return best


func _draw_selection_mask(rec: Dictionary) -> void:
	if rec.is_empty():
		_mask_mesh.mesh = null
		return
	var mid: String = str(rec.get("model", ""))
	var mdef: Dictionary = data.models_by_id.get(mid, {})
	var orig: Array = rec.get("origin", [0, 0])
	var anchor := Vector2i(int(orig[0]), int(orig[1]))
	if str(rec.get("unit", "")) != "cell":
		var at: Array = rec.get("at", [0.0, 0.0])
		anchor = Vector2i(int(floor(float(at[0]))), int(floor(float(at[1]))))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	st.set_material(mat)

	var geom: Variant = mdef.get("geometry")
	if geom is Dictionary:
		var off: Array = geom.get("origin_offset", [0, 0])
		for y in int(geom.height):
			var row: String = geom.mask_rows[y]
			for x in int(geom.width):
				var mark := row[x]
				var color := Color("#e5b54c", 0.72) if mark == "J" else Color("#41b5a0", 0.65) if mark == "M" else Color("#525c68", 0.25)
				_add_cell_quad(st, anchor + Vector2i(int(off[0]) + x, int(off[1]) + y), color)
	else:
		_add_cell_quad(st, anchor, Color("#e5b54c", 0.75))

	_mask_mesh.mesh = st.commit()


static func _add_cell_quad(st: SurfaceTool, cell: Vector2i, color: Color) -> void:
	var x0 := float(cell.x) + 0.05
	var z0 := float(cell.y) + 0.05
	var x1 := float(cell.x) + 0.95
	var z1 := float(cell.y) + 0.95
	var y := 0.08
	for v: Vector3 in [
		Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1),
		Vector3(x0, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1)
	]:
		st.set_color(color)
		st.add_vertex(v)
