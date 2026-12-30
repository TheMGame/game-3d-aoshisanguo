extends Control
## Unit information, relative to the parchment's selection area at (166, 24).
const Glyphs := preload("res://ui/rts/combat_glyphs.gd")
const Portraits := preload("res://ui/rts/officer_portraits.gd")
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
const NOTES := {"盾":"抵御远程攻击", "甲":"抵御近战攻击", "士气":"受粮草和战况影响"}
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
	var lower := RtsCombat.adjusted_attack(u, u.data.get("min_damage", u.data.damage))
	var upper := RtsCombat.adjusted_attack(u, u.data.get("max_damage", u.data.damage))
	return [
		["等级", str(u.combat_level)],
		["法力", "%d/%d" % [u.magic.mana, u.mana_limit()]] if hero else xp,
		xp if hero and u.combat_level < RtsUnit.Progress.max_level(true) else [],
		["攻击", "%d–%d" % [lower, upper]],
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
	var ink := INK
	var note := key + "　" + value
	if key == "攻击":
		# 5BF463 / 5CA7F7 compare the upper endpoint with the base range.
		var lower := int(member.data.get("min_damage", member.data.damage))
		var upper := int(member.data.get("max_damage", member.data.damage))
		var current := RtsCombat.adjusted_attack(member, upper)
		if current != upper:
			ink = Color("#175321") if current > upper else Color("#9b120a")
		note += "\n基础攻击　%d–%d\n含状态加成，未计目标防护与暴击" % [lower, upper]
	elif NOTES.has(key):
		note += "\n" + NOTES[key]
	draw_string(get_theme_default_font(), at + Vector2(21, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if labelled else 13, ink)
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
	var portrait := Portraits.for_unit(u)
	draw_rect(_portrait.grow(2), Color("#602f15"))
	draw_rect(_portrait.grow(1), Color("#bc8849"), false, 1.0)
	draw_texture_rect(panel.art("dusk"), _portrait, false)
	draw_texture_rect(portrait if portrait != null else panel.art(u.kind), _portrait, false)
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


func _general_details(u: RtsUnit, start: Vector2) -> void:
	var stats := readings(u)
	var maxed := u.combat_level == RtsUnit.Progress.max_level(true)
	var points := u.magic.points(u.combat_level)
	var labels := PackedStringArray()
	for id in u.unlocked_skills:
		labels.append(RtsUnit.Skills.label(id))
	var span := size.x - start.x - 38.0
	var font := Look.body_font()
	var wide := span >= 300.0
	var third := floorf(span / 3.0)
	var split := start.x + third
	var right := split + third
	var xp := "经验 %d/%d" % [u.combat_xp, RtsUnit.Progress.limit(true, u.combat_level)]
	var defense := "盾/甲 %s/%s" % [stats[4][1], stats[5][1]]
	var level := [stats[0][0], str(u.combat_level) + ("　满级" if maxed else "")]
	_value(level, Vector2(start.x, 1), false)
	var fields := [
		[xp, split, 1], [defense, right, 1],
		["智力 %d" % u.data.get("intelligence", 0), start.x, 20],
		["武力 %d" % u.data.get("strength", 0), split, 20],
		["统帅 %d" % u.data.get("leadership", 0), right, 20],
		["生命 %d/%d" % [u.health, u.data.hp], start.x, 58],
		["体力 " + stats[6][1], split + (0 if wide else 5), 58],
		["法力 " + stats[1][1], start.x, 77],
		["技能点 %d" % points, split, 77],
		["士气 %d" % u.combat_condition, right, 77],
		[Titles.label(u.military_title), start.x, 96],
		["忠诚 %d" % u.data.get("loyalty", 100), split, 96],
	]
	if is_instance_valid(u.mount):
		fields.append(["%s %d/%d" % ["战马" if u.mount.warhorse else "马", u.mount.health, u.mount.data.hp], right, 58])
	_value(stats[3], Vector2(start.x, 39), false)
	_value(stats[8], Vector2(split, 39), false)
	_value(["射程", u.data.range], Vector2(right, 39), false)
	for item in fields:
		var at := Vector2(item[1], item[2])
		var point_field: bool = item[2] == 77 and item[1] == split and u.side == 0
		var ink := Color("#953409") if point_field and points > 0 else INK
		var pt := 13 if wide else 12
		if font.get_string_size(item[0], HORIZONTAL_ALIGNMENT_LEFT, -1, pt).x > third - 2:
			pt -= 1
		draw_string(font, at + Vector2(0, 14), item[0], HORIZONTAL_ALIGNMENT_LEFT, third - 1, pt, ink)
		if point_field:
			_points = Rect2(at, Vector2(third, 18))
			_tips[_points] = "点击打开武将技"
	var shown := mini(labels.size(), 5 if wide else 4)
	var summary := "、".join(labels.slice(0, shown))
	if labels.size() > shown:
		summary += " 等%d项" % labels.size()
	draw_string(font, Vector2(start.x, 129), summary, HORIZONTAL_ALIGNMENT_LEFT, span + 30, 12, INK)
	_tips[Rect2(start.x, 115, span + 30, 17)] = "、".join(labels)


func _details(u: RtsUnit, at: Vector2, step: float) -> void:
	if u.kind == "general":
		_general_details(u, at)
		return
	_value(["训练度", u.training], at, true)
	var text := "精锐可回营休整，不能解职"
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
