extends GridContainer

signal picked(kind: String)

const Art := preload("res://ui/rts/worker_art.gd")
const Rules := preload("res://scripts/rts/buildings/construction_rules.gd")
var buttons: Dictionary[String, Button] = {}
var hotkeys: Dictionary[int, String] = {}
var expanded := false
var unlocked_count := 0
var available := 0
var _requirements := {}
var _tips := {}
var _game: RtsMatch


func configure(game: RtsMatch, cost_text: Callable) -> void:
	_game = game
	columns = 8
	add_theme_constant_override("h_separation", 3)
	add_theme_constant_override("v_separation", 3)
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
		var button := Art.button(self, kind, Vector2.ZERO, Vector2(40, 40), func(): picked.emit(kind), tip)
		button.icon = load("res://ui/assets/construction/%s.png" % kind)
		button.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var badge := Control.new()
		badge.mouse_filter = MOUSE_FILTER_IGNORE
		button.add_child(badge)
		badge.draw.connect(_draw_badge.bind(badge, kind, letter))
		var shadow := StyleBoxFlat.new()
		shadow.bg_color = Color.BLACK
		shadow.shadow_color = Color(0, 0, 0, 0.88)
		shadow.shadow_offset = Vector2(3, 3)
		shadow.shadow_size = 1
		button.add_theme_stylebox_override("normal", shadow)
		var border := StyleBoxFlat.new()
		border.border_color = Color.WHITE
		border.set_border_width_all(1)
		border.set_content_margin_all(1)
		for state in ["hover", "pressed", "hover_pressed"]:
			button.add_theme_stylebox_override(state, border)
		button.add_theme_color_override("icon_pressed_color", Color.WHITE)
		button.toggle_mode = true
		buttons[kind] = button
	show_all_plans(false)


func show_all_plans(value: bool) -> void:
	expanded = value
	refresh(_game, "")
	reset_size()


func _draw_badge(badge: Control, kind: String, letter: String) -> void:
	var font := get_theme_default_font()
	badge.draw_string_outline(font, Vector2(23, 39), letter, HORIZONTAL_ALIGNMENT_RIGHT, 16, 13, 3, Color("#260f00"))
	badge.draw_string(font, Vector2(23, 39), letter, HORIZONTAL_ALIGNMENT_RIGHT, 16, 13, Color("#ffe749"))
	if not _requirements.get(kind, "").is_empty():
		badge.draw_rect(Rect2(1, 1, 14, 15), Color("#201204"))
		badge.draw_arc(Vector2(8, 7), 3, PI, TAU, 12, Color("#eac78c"), 1.6, true)
		badge.draw_rect(Rect2(3, 7, 10, 7), Color("#eac78c"))
		badge.draw_rect(Rect2(7, 9, 2, 3), Color("#432c18"))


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
			button.get_child(0).queue_redraw()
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
