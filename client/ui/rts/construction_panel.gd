extends GridContainer

signal picked(kind: String)

const Art := preload("res://ui/rts/worker_art.gd")
const IconBadge := preload("res://ui/rts/icon_badge.gd")
const Rules := preload("res://scripts/rts/buildings/construction_rules.gd")
const CELL := Vector2(48, 74)
const ICON_EDGE := 40.0
const CAPTION_Y := 42.0
const COST_Y := 53.0
const RESOURCE_ORDER := ["gold", "wood", "iron", "grain"]
const RESOURCE_COLORS := {
	"gold": Color("#ffd95a"),
	"wood": Color("#e0a15c"),
	"iron": Color("#c8d4e0"),
	"grain": Color("#f3d264"),
}
var buttons: Dictionary[String, Button] = {}
var hotkeys: Dictionary[int, String] = {}
var expanded := false
var unlocked_count := 0
var available := 0
var _requirements := {}
var _tips := {}
var _costs := {}
var _locks := {}
var _game: RtsMatch


func configure(game: RtsMatch, cost_text: Callable) -> void:
	_game = game
	columns = 8
	add_theme_constant_override("h_separation", 2)
	add_theme_constant_override("v_separation", 4)
	var kinds := Rules.PLANS.keys()
	if game.research == null:
		kinds.append("house_alt") # Model inspection only. Both houses use class 5.
	for kind: String in kinds:
		var key: int = KEY_J if kind == "house_alt" else Rules.PLANS[kind][0]
		hotkeys[key] = kind
		var plan: Dictionary = game.config.buildings[kind]
		var letter := OS.get_keycode_string(key)
		var tip := "%s [%s]　占地 %d 格\n%s" % [
			plan.label, letter, RtsStructure.footprint_count(plan.foundation_runs), cost_text.call(plan.cost)]
		_tips[kind] = tip
		_costs[kind] = _cost_groups(plan.get("cost", {}))
		var button := Art.button(self, kind, Vector2.ZERO, CELL, func(): picked.emit(kind), tip)
		button.icon = load("res://ui/assets/construction/%s.png" % kind)
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		button.add_theme_constant_override("icon_max_width", int(ICON_EDGE))
		button.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		button.add_theme_color_override("icon_pressed_color", Color.WHITE)
		button.add_theme_color_override("icon_hover_color", Color(1.2, 1.2, 1.2))
		button.add_theme_color_override("icon_disabled_color", Color.WHITE)
		button.add_theme_stylebox_override("normal", _card_style(Color("#1c120c"), Color("#8a6a3e")))
		button.add_theme_stylebox_override("hover", _card_style(Color("#2a1a10"), Color("#ffe480")))
		button.add_theme_stylebox_override("pressed", _card_style(Color("#3a2414"), Color("#ffe480")))
		button.add_theme_stylebox_override("hover_pressed", _card_style(Color("#3a2414"), Color("#ffe480")))
		button.add_theme_stylebox_override("disabled", _card_style(Color("#16100c"), Color("#4a3a2a")))
		button.toggle_mode = true
		IconBadge.badge(button, letter, Vector2(2, 2), 12.0, 9)
		IconBadge.caption(button, str(plan.label), Rect2(0, CAPTION_Y, CELL.x, 11), 10,
				IconBadge.CAPTION_LIGHT, IconBadge.OUTLINE_DARK)
		var lock := Control.new()
		lock.layout_direction = LAYOUT_DIRECTION_LTR
		lock.mouse_filter = MOUSE_FILTER_IGNORE
		lock.position = Vector2(CELL.x - 14, 2)
		lock.size = Vector2(12, 13)
		lock.draw.connect(_draw_lock.bind(lock, kind))
		button.add_child(lock)
		_locks[kind] = lock
		var cost := Control.new()
		cost.name = "CostLabel"
		cost.layout_direction = LAYOUT_DIRECTION_LTR
		cost.mouse_filter = MOUSE_FILTER_IGNORE
		cost.position = Vector2(2, COST_Y)
		cost.size = Vector2(CELL.x - 4, CELL.y - COST_Y)
		cost.draw.connect(_draw_cost.bind(cost, kind))
		button.add_child(cost)
		buttons[kind] = button
	show_all_plans(false)


func _card_style(bg: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 2
	style.content_margin_bottom = 29
	style.shadow_color = Color(0, 0, 0, 0.72)
	style.shadow_offset = Vector2(2, 2)
	style.shadow_size = 1
	return style


func _cost_groups(cost: Dictionary) -> Array:
	var groups := []
	for key: String in RESOURCE_ORDER:
		if cost.has(key) and int(cost[key]) > 0:
			groups.append({"key": key, "amount": int(cost[key])})
	return groups


func show_all_plans(value: bool) -> void:
	expanded = value
	refresh(_game, "")
	reset_size()


func _draw_lock(lock: Control, kind: String) -> void:
	if str(_requirements.get(kind, "")).is_empty():
		return
	lock.draw_rect(Rect2(0, 0, 12, 13), Color("#1c1008"))
	lock.draw_arc(Vector2(6, 5), 2.8, PI, TAU, 10, Color("#eac78c"), 1.5, true)
	lock.draw_rect(Rect2(2.5, 5, 7, 6), Color("#eac78c"))
	lock.draw_rect(Rect2(5.2, 7, 1.6, 2.4), Color("#432c18"))


func _draw_cost(cost: Control, kind: String) -> void:
	var groups: Array = _costs.get(kind, [])
	if groups.is_empty():
		return
	var font := cost.get_theme_default_font()
	var size := 8
	var rows: Array = [groups] if groups.size() <= 2 else [groups.slice(0, 2), groups.slice(2)]
	var y := 0.0
	for row: Array in rows:
		var widths := []
		var total := 0.0
		for group: Dictionary in row:
			var width := 10.5 + font.get_string_size(str(group.amount), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			widths.append(width)
			total += width
		total += 3.0 * maxf(0.0, row.size() - 1)
		var x := (cost.size.x - total) * 0.5
		for i in row.size():
			var group: Dictionary = row[i]
			var color: Color = RESOURCE_COLORS.get(group.key, Color.WHITE)
			_draw_resource(cost, str(group.key), Vector2(x, y + 1.0), color)
			var baseline := y + (10.5 - font.get_height(size)) * 0.5 + font.get_ascent(size)
			cost.draw_string(font, Vector2(x + 10.5, baseline), str(group.amount),
					HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
			x += float(widths[i]) + 3.0
		y += 10.5


func _draw_resource(canvas: CanvasItem, key: String, at: Vector2, color: Color) -> void:
	var center := at + Vector2(4.5, 4.5)
	match key:
		"gold":
			canvas.draw_circle(center, 4.2, color)
			canvas.draw_rect(Rect2(at.x + 3.0, at.y + 3.0, 3.0, 3.0), Color("#3a2408"))
			canvas.draw_arc(center, 3.1, -2.6, -0.7, 6, Color("#fff3b0"), 1.0, true)
		"wood":
			canvas.draw_rect(Rect2(at.x + 0.5, at.y + 2.0, 7.0, 5.0), color)
			canvas.draw_rect(Rect2(at.x + 0.5, at.y + 2.0, 7.0, 5.0), Color("#4a2a12"), false, 1.0)
			canvas.draw_circle(Vector2(at.x + 7.5, at.y + 4.5), 2.5, Color("#f0c58a"))
			canvas.draw_circle(Vector2(at.x + 7.5, at.y + 4.5), 1.0, Color("#7a4a20"))
		"iron":
			canvas.draw_colored_polygon(PackedVector2Array([
				at + Vector2(1.0, 6.8), at + Vector2(2.4, 2.6), at + Vector2(6.6, 2.6), at + Vector2(8.0, 6.8)]), color)
			canvas.draw_line(at + Vector2(2.8, 3.4), at + Vector2(6.2, 3.4), Color("#f4f8fc"), 1.0)
			canvas.draw_polyline(PackedVector2Array([
				at + Vector2(1.0, 6.8), at + Vector2(2.4, 2.6), at + Vector2(6.6, 2.6), at + Vector2(8.0, 6.8),
				at + Vector2(1.0, 6.8)]), Color("#3c4650"), 0.8)
		"grain":
			canvas.draw_line(at + Vector2(4.5, 3.0), at + Vector2(4.5, 9.0), Color("#8a5a1c"), 1.0)
			for offset: Vector2 in [Vector2(2.8, 2.4), Vector2(6.2, 2.4), Vector2(4.5, 4.2),
					Vector2(2.8, 6.2), Vector2(6.2, 6.2)]:
				canvas.draw_circle(at + offset, 1.5, color)
		_:
			canvas.draw_circle(center, 3.5, color)


func refresh(game: RtsMatch, choice: String) -> void:
	available = 0
	unlocked_count = 0
	for kind in buttons:
		var button := buttons[kind]
		var reason := Rules.requirement(game, kind)
		var unlocked := reason.is_empty()
		var blocked := Rules.explain(game, kind, reason)
		if _requirements.get(kind) != reason:
			_requirements[kind] = reason
			_locks[kind].queue_redraw()
		var tip: String = _tips[kind]
		if not blocked.is_empty():
			tip += "\n" + blocked
		if not unlocked:
			var hint := Rules.research_hint(game, kind)
			if not hint.is_empty():
				tip += "\n" + hint
		button.tooltip_text = tip
		if unlocked:
			unlocked_count += 1
		if blocked.is_empty():
			available += 1
		var listed := unlocked if game.research != null else kind in ["barracks", "warehouse", "house", "farm"]
		button.visible = expanded or listed
		button.disabled = not blocked.is_empty()
		button.material = Art.gray() if button.disabled else null
		button.set_pressed_no_signal(kind == choice and not button.disabled)
