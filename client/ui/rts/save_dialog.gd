extends ColorRect
## The same progress list opens over the title screen and a suspended match.

signal dismissed(saved_name: String)

const Art := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
const BRASS := Color("#bb9752")
const GOLD := Color("#f4cf72")
const WARN := Color("#ffb68b")
const SHEET := Vector2(800, 600)

var saving := false
var busy := false
var pending := ""
var selected_id := ""
var rows: Array[Button] = []
var title_edit: LineEdit
var new_button: Button
var delete_button: Button
var confirm_button: Button
var cancel_button: Button
var confirm_box := ColorRect.new()
var yes_button: Button
var no_button: Button
var _store: Store
var _canvas := Control.new()
var _edges := ShaderMaterial.new()
var _list := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _picture := TextureRect.new()
var _details: Array[Label] = []
var _status: Label
var _empty: Label
var _missing: Label
var _popup := Frame.new()
var _prompt: Label
var _prompt_name: Label
var _slot := ""
var _entries: Array[Dictionary] = []
var _record: Dictionary


# Procedural bronze key pattern. The same corners fit both the long name
# field and the taller preview without distorting the line width.
class Frame extends Control:
	var fill := Color("#140e0ad6")

	func _draw() -> void:
		var body := StyleBoxFlat.new()
		body.bg_color = fill
		body.border_color = Color("#a5834c")
		body.set_border_width_all(1)
		body.set_corner_radius_all(4)
		body.shadow_color = Color(0, 0, 0, 0.45)
		body.shadow_size = 6
		body.shadow_offset = Vector2(0, 2)
		draw_style_box(body, Rect2(Vector2.ZERO, size))
		var trim := StyleBoxFlat.new()
		trim.bg_color = Color(0, 0, 0, 0)
		trim.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.22)
		trim.set_border_width_all(1)
		trim.set_corner_radius_all(2)
		draw_style_box(trim, Rect2(3, 3, size.x - 6, size.y - 6))
		for side in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
			var corner: Vector2 = (Vector2.ONE - side) * size * 0.5
			var path := PackedVector2Array()
			for point in [Vector2(0, 16), Vector2(0, 0), Vector2(16, 0), Vector2(16, 3),
					Vector2(4, 3), Vector2(4, 8), Vector2(8, 8), Vector2(8, 3)]:
				path.append(corner + side * point)
			draw_polyline(path, GOLD, 1.0)


func _ready() -> void:
	name = "SaveDialog"
	_store = get_parent().saves
	color = Color.BLACK
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var backdrop := Art.picture(self, "options_hd", Rect2())
	_edges.shader = preload("res://ui/rts/menu_edges.gdshader")
	backdrop.material = _edges
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Art.place(self, _canvas, Rect2(Vector2.ZERO, SHEET))
	Art.picture(_canvas, "options_hd", Rect2(Vector2.ZERO, SHEET))
	resized.connect(_fit)
	_fit()
	_build_list()
	_build_details()
	_build_actions()
	_build_confirmation()
	_reload()
	Look.crisp_text(self)


func _fit() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	_canvas.scale = Vector2.ONE * minf(size.x / SHEET.x, size.y / SHEET.y)
	var scaled := SHEET * _canvas.scale
	_canvas.position = ((size - scaled) * 0.5).round()
	_popup.scale = _canvas.scale
	_edges.set_shader_parameter("overscan", size / scaled)


func _build_list() -> void:
	Look.style_heading(Art.caption(_canvas, "保存进度" if saving else "载入进度", Rect2(270, 86, 260, 42), GOLD, true, 25), GOLD, 0.25)
	Art.caption(_canvas, "进度名称", Rect2(124, 128, 190, 20), Art.IVORY)
	Art.caption(_canvas, "存档日期", Rect2(319, 128, 84, 20), Art.IVORY, true)
	Art.place(_canvas, Frame.new(), Rect2(115, 155, 300, 222))
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Art.place(_canvas, _scroll, Rect2(120, 161, 290, 210))
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	_scroll.add_child(_list)
	_empty = Art.caption(_canvas, "暂无保存的进度", Rect2(125, 242, 280, 36), Art.SILVER, true, 15)


func _build_details() -> void:
	Art.caption(_canvas, "进度预览", Rect2(440, 128, 200, 20), Art.IVORY)
	Art.place(_canvas, Frame.new(), Rect2(430, 155, 253, 222))
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	Art.place(_canvas, _picture, Rect2(436, 161, 241, 135))
	_missing = Art.caption(_canvas, "暂无预览", Rect2(436, 207, 241, 36), Art.SILVER, true)
	for i in 3:
		var line := Art.caption(_canvas, "", Rect2(442, 302 + i * 22, 229, 22), GOLD if i == 0 else Art.IVORY)
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_details.append(line)


func _build_actions() -> void:
	if saving:
		Art.caption(_canvas, "进度名称", Rect2(120, 390, 70, 28), Art.IVORY)
		Art.place(_canvas, Frame.new(), Rect2(192, 388, 490, 32))
		title_edit = LineEdit.new()
		title_edit.max_length = 40
		title_edit.select_all_on_focus = true
		title_edit.caret_blink = true
		title_edit.flat = true
		title_edit.placeholder_text = "请填写进度名称"
		title_edit.add_theme_font_size_override("font_size", 14)
		title_edit.add_theme_color_override("font_color", GOLD)
		title_edit.add_theme_color_override("caret_color", GOLD)
		title_edit.add_theme_color_override("selection_color", Color("#6b3416"))
		title_edit.add_theme_color_override("font_selected_color", Color("#fff2bf"))
		title_edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		title_edit.text_submitted.connect(func(_text): accept())
		title_edit.text_changed.connect(_edited)
		Art.place(_canvas, title_edit, Rect2(205, 390, 464, 28))
	_status = Art.caption(_canvas, "", Rect2(115, 422 if saving else 392, 568, 24), Art.IVORY, true)
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.add_theme_color_override("font_outline_color", Color("#170e09"))
	_status.add_theme_constant_override("outline_size", 5)
	delete_button = _action(_canvas, "删除", 175, 465, _delete)
	confirm_button = _action(_canvas, "确定", 515, 465, accept)
	cancel_button = _action(_canvas, "取消", 622, 465, cancel)


func _action(parent: Node, text: String, x: int, y: int, action: Callable) -> Button:
	var button := Art.link(parent, text, x, y, action)
	(button.get_child(1) as Label).add_theme_font_size_override("font_size", 15)
	return button


func _build_confirmation() -> void:
	confirm_box.color = Color(0, 0, 0, 0.68)
	add_child(confirm_box)
	confirm_box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_popup.fill = Color("#1b0e08")
	Art.place(confirm_box, _popup, Rect2(0, 0, 384, 178))
	_popup.pivot_offset = _popup.size * 0.5
	_popup.set_anchors_and_offsets_preset(PRESET_CENTER, PRESET_MODE_KEEP_SIZE)
	_prompt_name = Art.caption(_popup, "", Rect2(19, 18, 346, 28), GOLD, true, 17)
	_prompt_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_prompt = Art.caption(_popup, "", Rect2(16, 56, 352, 38), Art.IVORY, true, 15)
	yes_button = _action(_popup, "是", 131, 132, confirm_action)
	no_button = _action(_popup, "否", 253, 132, cancel)
	confirm_box.hide()


func _reload() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	rows.clear()
	_entries = _store.entries()
	var error := _store.error
	_empty.visible = not saving and _entries.is_empty()
	if saving:
		new_button = _row("", "另存为一个新进度", "")
	for entry in _entries:
		var time := _local_time(entry.timestamp)
		var date := "%04d-%02d-%02d" % [time.year, time.month, time.day]
		rows.append(_row(entry.id, entry.name, date if entry.valid else "无法读取"))
	select_entry("" if saving or _entries.is_empty() else _entries[0].id)
	if not error.is_empty():
		_error(error)


func _row(id: String, title: String, date: String) -> Button:
	var button := Button.new()
	button.name = "NewSave" if id.is_empty() else "Entry_" + id
	button.set_meta("id", id)
	button.custom_minimum_size.y = 30
	button.focus_mode = FOCUS_NONE
	button.toggle_mode = true
	button.tooltip_text = title
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#7a341dee") if state.contains("pressed") else (
			Color("#87472181") if state == "hover" else Color.TRANSPARENT)
		button.add_theme_stylebox_override(state, style)
	_list.add_child(button)
	var label := Art.caption(button, title, Rect2(8, 0, 171, 30), GOLD if id.is_empty() else Art.IVORY)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	Art.caption(button, date, Rect2(193, 0, 93, 30), Art.SILVER, true, 12)
	button.pressed.connect(select_entry.bind(id))
	button.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.double_click and event.button_index == MOUSE_BUTTON_LEFT:
			select_entry(id)
			if not id.is_empty():
				accept())
	return button


func _local_time(timestamp: int) -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(timestamp + int(Time.get_time_zone_from_system().bias) * 60)


func _suggestion() -> String:
	var t := Time.get_datetime_dict_from_system()
	var stamp := "%d_%d_%d_%d_%02d" % [t.year, t.month, t.day, t.hour, t.minute]
	var title := stamp
	var suffix := 1
	while not _matching_id(title).is_empty():
		suffix += 1
		title = "%s_%d" % [stamp, suffix]
	return title


func _matching_id(title: String) -> String:
	for entry in _entries:
		if entry.valid and title.nocasecmp_to(entry.name) == 0:
			return entry.id
	return ""


func _highlight(id: String) -> void:
	selected_id = id
	_record = {}
	var selected := new_button
	for i in rows.size():
		rows[i].set_pressed_no_signal(_entries[i].id == id)
		if rows[i].button_pressed:
			selected = rows[i]
			_record = _entries[i]
	if saving:
		new_button.set_pressed_no_signal(_record.is_empty())
	if selected != null:
		_scroll.ensure_control_visible.call_deferred(selected)


func select_entry(id: String) -> void:
	if busy or not pending.is_empty():
		return
	_highlight(id)
	if saving:
		title_edit.text = _record.name if _record.get("valid", false) else _suggestion()
		title_edit.grab_focus()
		title_edit.select_all()
	_show_details()
	_status.modulate = Color.WHITE
	_status.text = ""
	if saving:
		_edited(title_edit.text)
	else:
		_disabled(confirm_button, not _record.get("valid", false))
		_status.text = "对局中按 F2 保存进度，按 F3 载入进度。" if _entries.is_empty() else "双击进度名称，或选中后按「确定」载入。"
	_disabled(delete_button, _record.is_empty())
	if not _record.is_empty() and not _record.valid:
		_status.text = _record.error
		_status.modulate = WARN


func _show_details() -> void:
	_picture.texture = null
	for line in _details:
		line.text = ""
	var info := _record
	if info.is_empty() and saving:
		var game: RtsMatch = get_parent().get_node("Match")
		info = {"player": game.player_name, "scenario": game.config.scenario_name,
				"city": game.config.maps[game.active_map].label, "elapsed": game.elapsed}
		if DisplayServer.get_name() != "headless":
			_picture.texture = game.views[game.active_map].get_node("Viewport").get_texture()
	elif info.get("valid", false):
		_picture.texture = _store.preview(info.id)
	_missing.visible = _picture.texture == null
	if info.is_empty() or not info.get("valid", true):
		return
	var seconds := int(info.elapsed)
	_details[0].text = "%s　·　%s" % [info.scenario, info.city]
	_details[1].text = "主公　%s" % info.player
	_details[2].text = "用时　%02d:%02d:%02d" % [seconds / 3600, seconds / 60 % 60, seconds % 60]
	if info.has("timestamp"):
		var time := _local_time(info.timestamp)
		_details[2].text += "　　 %02d:%02d 保存" % [time.hour, time.minute]


func _disabled(button: Button, disabled: bool) -> void:
	button.disabled = disabled
	button.modulate = Color(0.5, 0.5, 0.5) if disabled else Color.WHITE


func _edited(title: String) -> void:
	var id := _matching_id(title.strip_edges())
	if id != selected_id and _record.get("valid", true):
		_highlight(id)
		_show_details()
		_disabled(delete_button, _record.is_empty())
	_status.modulate = Color.WHITE
	_status.text = "存在同名文件。" if not id.is_empty() else ""
	_disabled(confirm_button, title.strip_edges().is_empty())


func _error(message: String) -> void:
	_status.text = message
	_status.modulate = WARN
	get_parent().sounds.reject()


func accept() -> void:
	if busy or not pending.is_empty():
		return
	if saving:
		var title := title_edit.text.strip_edges()
		if title.is_empty():
			_error("请输入进度名称。")
			return
		var match_id := _matching_id(title)
		if match_id.is_empty():
			_write("")
		else:
			_ask("overwrite", match_id, title, "是否覆盖同名的进度文件？")
	elif _record.get("valid", false):
		if get_parent().has_node("Match"):
			_ask("load", _record.id, _record.name, "载入后将结束当前对局，是否继续？")
		else:
			_load_game(_record.id)


func _delete() -> void:
	if busy or _record.is_empty() or not pending.is_empty():
		return
	_ask("delete", _record.id, _record.name, "是否删除该进度文件？")


func _ask(action: String, id: String, title: String, prompt: String) -> void:
	if saving:
		title_edit.release_focus()
	pending = action
	_slot = id
	_prompt_name.text = title
	_prompt.text = prompt
	confirm_box.show()


func confirm_action() -> void:
	if busy:
		return
	var action := pending
	pending = ""
	confirm_box.hide()
	match action:
		"overwrite":
			_write(_slot)
		"load":
			_load_game(_slot)
		"delete":
			if _store.remove(_slot):
				_reload()
			else:
				_error(_store.error)


func _write(id: String) -> void:
	_status.text = "正在存档 …"
	busy = true
	var result := _store.write(get_parent(), title_edit.text, id)
	busy = false
	if result.is_empty():
		_error(_store.error)
	else:
		_close(result.name)


func _load_game(id: String) -> void:
	busy = true
	_disabled(confirm_button, true)
	_disabled(cancel_button, true)
	_disabled(delete_button, true)
	_status.modulate = Color.WHITE
	_status.text = "进度读取中 …"
	await get_tree().process_frame
	if await _store.load_game(get_parent(), id, _progress):
		return
	busy = false
	_disabled(cancel_button, false)
	var error := _store.error
	_reload()
	_error(error)


func _progress(count: int, total: int) -> void:
	_status.text = "进度读取中 …　%d%%" % roundi(count * 100.0 / total)
	await get_tree().process_frame


func cancel() -> void:
	if busy:
		return
	if not pending.is_empty():
		pending = ""
		confirm_box.hide()
		return
	_close("")


func _close(saved_name: String) -> void:
	hide()
	set_process_input(false)
	dismissed.emit(saved_name)
	queue_free()


func _input(event: InputEvent) -> void:
	if busy:
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	if key == KEY_ESCAPE:
		cancel()
	elif key in [KEY_ENTER, KEY_KP_ENTER]:
		if not pending.is_empty():
			confirm_action()
		elif saving and title_edit.has_focus():
			return # LineEdit emits text_submitted after IME input is committed.
		else:
			accept()
	elif key in [KEY_DOWN, KEY_UP] and pending.is_empty() and not rows.is_empty():
		var index := _entries.find(_record) + (1 if key == KEY_DOWN else -1)
		index = clampi(index, -1 if saving else 0, rows.size() - 1)
		select_entry("" if index < 0 else _entries[index].id)
	elif key == KEY_DELETE and not saving:
		_delete()
	else:
		return
	get_viewport().set_input_as_handled()
