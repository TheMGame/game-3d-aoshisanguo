extends Control
## The town minimap can preview a different city while the main camera stays outside.

const Art := preload("res://ui/rts/worker_art.gd")
const GATE_SHADER := preload("res://ui/rts/city_gate_icon.gdshader")
## 57D9F0..57DBFA, 57E6A6..57E718. Use the HUD's native 800-wide grid.
const GATE_SIZE := Vector2(16, 17)
const STRIDE := 17
const WIDTH := 135
const CAPTION_WIDTH := 32

var buttons: Dictionary[int, Button] = {}
var slots: Array[int] = [0]
var caption := Label.new()
var _current := -1


func configure(ui: Control) -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	position = Vector2(8, 8)
	size = Vector2(WIDTH, GATE_SIZE.y)
	# The order of the landmarks on the field differs from the playable slots.
	for index in ui.match_game.config.maps.size():
		if index == RtsMatch.CityConnections.FIELD:
			continue
		var gate := Art.icon_button(self, "city_%d" % index, Art.texture("city"),
				Vector2.ZERO, GATE_SIZE, ui._switch_from_hud.bind(index), "")
		var paint := ShaderMaterial.new()
		paint.shader = GATE_SHADER
		gate.material = paint
		gate.hide()
		buttons[index] = gate
	caption.mouse_filter = MOUSE_FILTER_IGNORE
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 10)
	caption.add_theme_color_override("font_outline_color", Color("#160d08"))
	caption.add_theme_constant_override("outline_size", 2)
	add_child(caption)


func restore_slots(game: RtsMatch, saved: Variant) -> void:
	# 57E570 / 57E600. Slot order persists, but a slot never grants vision.
	slots = [0]
	if saved is Array:
		for index in saved:
			if index is int and buttons.has(index) and index not in slots and game.can_select_map(index):
				slots.append(index)
	_current = -1


func refresh(game: RtsMatch, preview: int) -> void:
	var changed := false
	for index in buttons:
		var gate := buttons[index]
		var known := game.can_select_map(index)
		if not known:
			if gate.visible:
				gate.hide()
				slots.erase(index)
				changed = true
			continue
		# 57DF60..57DFAF appends new contacts without moving earlier gates.
		if index not in slots:
			slots.append(index)
			changed = true
		if not gate.visible:
			gate.show()
		var color := game.city_color(index)
		var paint := gate.material as ShaderMaterial
		if paint.get_shader_parameter("team") != color:
			paint.set_shader_parameter("team", color)
			var owner := game.city_owner(index)
			var title := "君主　%s" % (game.player_name if owner == 0 else "无")
			if owner > 0:
				title = "所属势力　%s" % game.diplomacy.name_for(game, owner)
			gate.tooltip_text = "%s\n%s" % [game.config.maps[index].label, title]
			changed = true
	if not buttons.has(preview) or not buttons[preview].visible:
		preview = 0
	if not changed and _current == preview:
		return
	_current = preview
	caption.text = game.config.maps[preview].label
	caption.add_theme_color_override("font_color", game.city_color(preview).lightened(0.55))
	_layout()


func _layout() -> void:
	for slot in slots.size():
		buttons[slots[slot]].position.x = slot * STRIDE
	# Retain the project's caption without covering another button or intercepting map clicks.
	var x := slots.size() * STRIDE + 1
	if x + CAPTION_WIDTH > WIDTH:
		var center := buttons[_current].get_rect().get_center().x
		caption.position = Vector2(clampf(center - CAPTION_WIDTH * 0.5, 0, WIDTH - CAPTION_WIDTH), 18)
		caption.size = Vector2(CAPTION_WIDTH, 13)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		caption.position = Vector2(x, 0)
		caption.size = Vector2(WIDTH - x, GATE_SIZE.y)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	queue_redraw()


func _draw() -> void:
	if _current < 0:
		return
	var box := buttons[_current].get_rect()
	draw_rect(box.grow(0.5), Color("#ffdf81"), false, 1.0)
	var top := Vector2(box.get_center().x, box.position.y)
	draw_colored_polygon(PackedVector2Array([top, top + Vector2(-3, -4), top + Vector2(3, -4)]), Color("#ffdf81"))
