extends Control
## Unit information, relative to the parchment's selection area at (166, 24).
const Glyphs := preload("res://ui/rts/combat_glyphs.gd")
const Titles := preload("res://scripts/rts/units/general_titles.gd")
const Battle := preload("res://ui/rts/battle_panel.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const INK := Color("#531808")
const GOLD := Color("#ffdb64")
const STANCE_ORDER := [RtsUnit.Stance.REST, RtsUnit.Stance.MANUAL, RtsUnit.Stance.GUARD, RtsUnit.Stance.ATTACK]
static var _stance_art := [
	preload("res://ui/assets/orders/attack.png"),
	Glyphs.texture("盾"),
	preload("res://ui/assets/worker/hand.png"),
	preload("res://ui/assets/opening/resting.png"),
]
const NOTES := {"盾":"抵御远程攻击", "甲":"抵御近战攻击", "攻击":"基础伤害范围", "士气":"受粮草和战况影响"}
var panel: Control
var member: RtsUnit
var details := false
var stances: Array[Button] = []
var _tips := {}
var _portrait := Rect2()
var _points := Rect2()


func setup(parent: Control) -> void:
	panel = parent
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()
	for stance: int in STANCE_ORDER:
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		b.icon = _stance_art[stance]
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = true
		b.toggle_mode = true
		b.tooltip_text = Battle.STANCES[stance] + "　" + Battle.HINTS[stance]
		for state in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
			var active: bool = state in ["pressed", "hover_pressed"]
			var edge := GOLD if state.begins_with("hover") else Color("#703911")
			var box := Look.flat(Color("#744322") if active else Color("#312217"), GOLD if active else edge, 0, 1, 1)
			b.add_theme_stylebox_override(state, box)
		b.add_theme_color_override("icon_normal_color", Color("#e4d0b1"))
		b.pressed.connect(_set_stance.bind(stance))
		add_child(b)
		stances.append(b)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	for i in stances.size():
		stances[i].position = Vector2(size.x - 34, 7 + i * 22)
		stances[i].size = Vector2(25, 18)
	queue_redraw()


func sync(unit: RtsUnit) -> void:
	visible = unit != null
	if unit != member or unit == null:
		details = false
	member = unit
	if not visible:
		return
	for i in stances.size():
		stances[i].visible = member.side == 0
		stances[i].disabled = panel.game.paused or panel.game.finished or member.in_training \
				or member.magic.locked() or member.magic.controlled() or member.magic.anchored()
		stances[i].set_pressed_no_signal(member.stance == STANCE_ORDER[i])
	queue_redraw()


func _set_stance(value: int) -> void:
	if not is_instance_valid(member) or member not in panel.controller.selected_units:
		return
	panel.controller.battle_panel.choose_stance(value)
	sync(member)


func toggle_details() -> void:
	if is_visible_in_tree() and is_instance_valid(member):
		details = not details
		queue_redraw()
		panel.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if _portrait.has_point(event.position):
		toggle_details()
		accept_event()
	elif _points.has_point(event.position) and is_instance_valid(member) and member.side == 0 and member.alive \
			and member.kind == "general" and not panel.game.paused and not panel.game.finished:
		panel.controller.battle_panel.open_skills(member)
		accept_event()


func _get_tooltip(at: Vector2) -> String:
	if _portrait.has_point(at):
		return ("点击返回战况" if details else "点击查看人物详情") + "\n" + get_parent().tooltip_text
	for rect: Rect2 in _tips:
		if rect.has_point(at):
			return _tips[rect]
	return get_parent().tooltip_text


## Slot order is significant. Max-level generals leave the experience slot blank.
static func readings(u: RtsUnit) -> Array:
	var hero := u.kind == "general"
	var xp := ["经验", "%d/%d" % [u.combat_xp, RtsUnit.Progress.limit(hero, u.combat_level)]]
	return [
		["等级", str(u.combat_level)],
		["法力", "%d/%d" % [u.magic.mana, u.mana_limit()]] if hero else xp,
		xp if hero and u.combat_level < RtsUnit.Progress.max_level(true) else [],
		["攻击", "%d–%d" % [u.data.get("min_damage", u.data.damage), u.data.get("max_damage", u.data.damage)]],
		["盾", str(u.defense(true))], ["甲", str(u.defense(false))],
		["体力", "%d/%d" % [u.stamina_points(), u.stamina_limit()]],
		["士气", "%d/100" % u.combat_condition], ["速度", str(u.travel_speed())],
	]


func _value(entry: Array, at: Vector2, labelled: bool) -> void:
	if entry.is_empty():
		return
	var key: String = entry[0]
	var value: String = str(entry[1])
	draw_texture_rect(Glyphs.texture(key), Rect2(at, Vector2(18, 18)), false)
	var text := (key + " " if labelled else "") + value
	draw_string(get_theme_default_font(), at + Vector2(21, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if labelled else 13, INK)
	var note := key + "　" + value
	if NOTES.has(key):
		note += "\n" + NOTES[key]
	_tips[Rect2(at, Vector2(78, 20))] = note


func _draw() -> void:
	_tips.clear()
	_points = Rect2()
	if not is_instance_valid(member):
		return
	var u := member
	var extra := maxf(0, size.x - 389)
	var inset := roundf(extra * 0.15)
	_portrait = Rect2(12 + inset, 3, 70, 110)
	var art_id := "inn/" + str(u.data.model) if u.kind == "general" else u.kind
	if u.data.label == "皇甫嵩":
		art_id = "huangfu"
	draw_rect(_portrait.grow(2), Color("#602f15"))
	draw_rect(_portrait.grow(1), Color("#bc8849"), false, 1.0)
	draw_texture_rect(panel.art("dusk"), _portrait, false)
	draw_texture_rect(panel.art(art_id), _portrait, false)
	var hp := "%d/%d" % [u.health, u.data.hp]
	draw_string(get_theme_default_font(), Vector2(4 + inset, 128), hp, HORIZONTAL_ALIGNMENT_CENTER, 86, 12, INK)
	var origin := Vector2(94 + roundf(extra * 0.24), 14)
	var step := roundf(extra * 0.24)
	if details:
		_details(u, origin, 88 + step)
		return
	var entries := readings(u)
	for i in entries.size():
		var offset := Vector2([0, 86, 176][i % 3] + step * (i % 3), 25 * floori(i / 3.0))
		_value(entries[i], origin + offset, false)
	var x := origin.x
	for effect: Dictionary in u.magic.ordered():
		var icon: String = Battle.Art.SKILL_ICON.get(effect.id, "")
		if icon.is_empty():
			continue
		var box := Rect2(x, 101, 20, 20)
		draw_texture_rect(Battle.Art.texture(icon, Battle.tone(effect)), box, false)
		var timer := "剩余 %d 步" % effect.left if effect.left >= 0 else "长期"
		if effect.id == 38:
			timer += "，可抵挡 %d" % effect.absorb
		_tips[box] = "%s %d 级　%s" % [RtsUnit.Skills.label(effect.id), effect.rank + 1, timer]
		x += 22
	if u.lacks_rations:
		draw_string(Look.body_font(), Vector2(x, 116), "缺粮", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	if u.kind == "general" and u.side == 0 and u.magic.points(u.combat_level) > 0:
		var at := Vector2(size.x - 76, 101)
		_value(["技能点", "+%d" % u.magic.points(u.combat_level)], at, false)
		_points = Rect2(at, Vector2(65, 20))
		_tips[Rect2(at, Vector2(78, 20))] = "点击分配剩余技能点"


func _details(u: RtsUnit, at: Vector2, step: float) -> void:
	var text := ""
	if u.kind == "general":
		_value(["智力", u.data.get("intelligence", 0)], at, true)
		_value(["武力", u.data.get("strength", 0)], at + Vector2(step, 0), true)
		_value(["统帅", u.data.get("leadership", 0)], at + Vector2(2 * step, 0), true)
		_value(["忠诚", u.data.get("loyalty", 100)], at + Vector2(0, 26), true)
		_value(["技能点", u.magic.points(u.combat_level)], at + Vector2(step, 26), true)
		text = Titles.label(u.military_title)
	else:
		_value(["训练度", u.training], at, true)
		text = "精锐可回营休整，不能解职"
		if u.kind in RtsUnit.REGULARS:
			var promoted: String = panel.game.barracks.PROMOTIONS[u.kind]
			text = "精锐兵营可升%s（%d 金）" % [panel.game.config.units[promoted].label, panel.game.barracks.UPGRADE_GOLD[promoted]]
		var action := "右键己方兵营可回营休整" if u.kind in RtsUnit.ELITES else "右键己方兵营可回营休整或解职"
		draw_string(Look.body_font(), at + Vector2(0, 40), action, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	_value(["射程", u.data.range], at + Vector2(2 * step, 26), true)
	draw_string(Look.body_font(), at + Vector2(0, 66), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	if is_instance_valid(u.mount):
		var mount := "%s %d/%d" % ["战马" if u.mount.warhorse else "马", u.mount.health, u.mount.data.hp]
		draw_string(Look.body_font(), at + Vector2(0, 84), mount, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	draw_string(Look.body_font(), at + Vector2(0, 101), "点击头像返回战况", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
