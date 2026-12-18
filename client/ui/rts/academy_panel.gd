extends Control
## The academy uses the same 800 x 600 logical coordinates as the worker HUD.
const Rules := preload("res://scripts/rts/buildings/construction_rules.gd")
const Research := preload("res://scripts/rts/economy/academy_research.gd")
const Art := preload("res://ui/rts/worker_art.gd")
const GROUPS := ["", "生产能力", "作战人员能力", "战备能力", "高级战备"]
const UPGRADE := 5
const OFFICER := 6
const INK := Color("#5a210c")
const RED := Color("#99260e")
const EFFECTS := {
	0: "民夫移动速度", 1: "民夫负重", 2: "民夫生命", 3: "每块田的谷物产量",
	4: "每圈生肉产量", 5: "作坊生产速度", 8: "建筑视野", 9: "建筑耐久",
	11: "军队移动速度", 12: "军队攻击", 13: "盾防护力", 14: "甲防护力", 15: "军队视野与弓兵射程",
}
var game: RtsMatch
var site: RtsStructure
var research: Research
var category := 1
var selected := {}
var _revision := -1
var _buttons: Array[Button] = []
var _tabs: Array[Button] = []
var _action: Button
var _hint := ""


func configure(match_game: RtsMatch) -> void:
	game = match_game
	research = game.research
	position = Vector2(258, 24)
	size = Vector2(298, 131)
	mouse_filter = MOUSE_FILTER_STOP
	var icons := ["farm", "barracks", "arsenal", "shipyard"]
	for i in 6:
		var tab := _button("", Rect2(0, 0, 35, 35), _change.bind(i + 1))
		if i < 4:
			tab.icon = load("res://ui/assets/construction/%s.png" % icons[i])
			tab.expand_icon = true
			tab.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			tab.tooltip_text = GROUPS[i + 1]
		else:
			tab.text = "升级" if i == 4 else "任命"
			tab.tooltip_text = "升级翰林院" if i == 4 else "任命科技官"
		_tabs.append(tab)
	_action = _button("研究", Rect2(223, 94, 72, 29), _confirm)
	_action.name = "Confirm"
	hide()


func layout(commands: Vector2) -> void:
	for i in _tabs.size():
		_tabs[i].position = commands - position + Vector2(37 * (i % 2), 37 * floori(i / 2.0))


func _button(caption: String, rect: Rect2, callback: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.focus_mode = FOCUS_NONE
	b.position = rect.position
	b.size = rect.size
	b.clip_text = true
	b.toggle_mode = true
	b.add_theme_font_size_override("font_size", 12)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var skin := StyleBoxFlat.new()
		skin.set_content_margin_all(1)
		skin.set_border_width_all(1)
		skin.bg_color = Color("#542c16") if state == "normal" else Color("#863718")
		skin.border_color = Color("#a96e34") if state == "normal" else Color("#ffda63")
		b.add_theme_stylebox_override(state, skin)
		b.add_theme_color_override("font_" + ("color" if state == "normal" else state + "_color"), Color("#ffe3a2"))
	b.pressed.connect(callback)
	add_child(b)
	return b


func sync(building: RtsStructure) -> void:
	visible = building != null
	if site != building:
		site = building
		category = 1
		_revision = -1
	if not visible:
		return
	if _revision != research.revision:
		_rebuild()
	if not research.current(site).is_empty():
		queue_redraw()


func _change(next: int) -> void:
	if game.paused or game.finished:
		return
	category = next
	_rebuild()


func _rebuild() -> void:
	_revision = research.revision
	_hint = ""
	selected = {}
	for b in _buttons:
		remove_child(b)
		b.queue_free()
	_buttons.clear()
	var task := research.current(site)
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(task.is_empty() and i == category - 1)
		_tabs[i].disabled = not task.is_empty()
	_tabs[4].material = null if research.can_upgrade() else Art.gray()
	_action.show()
	_action.set_pressed_no_signal(false)
	if not task.is_empty():
		_action.text = "取消"
		_action.tooltip_text = "中止当前课题并退回全部费用"
		queue_redraw()
		return
	if category == OFFICER:
		_action.text = "返回"
		_action.tooltip_text = "返回生产能力"
		for unit in game.units:
			if unit.side == 0 and unit.alive and unit.kind == "general":
				var b := _choice(unit.data.label, _appoint.bind(unit))
				b.set_pressed_no_signal(unit == research.officer)
		_hint = "点击武将任命科技官，主持中、高级研究。" if not _buttons.is_empty() else "当前没有可以任命的武将。"
	elif category == UPGRADE:
		if research.level == Research.MAX_LEVEL:
			_hint = "翰林院已达最高等级。"
		else:
			selected = research.upgrade_option()
			_hint = "本级研究满四项后可以升级。"
			if research.can_upgrade():
				_hint = "可建枪兵营、弓兵营、精锐兵营等。" if research.level == 0 else "建成作坊后可开设市场。"
			elif research.tier_count() >= Research.REQUIRED:
				_hint = "其他翰林院正在升级。"
		_action.visible = research.can_upgrade()
		_action.text = "升级"
		_action.tooltip_text = "提升全势力的科技等级"
	else:
		for item in research.options():
			if item.group != category:
				continue
			var b := _choice(item.label, _select.bind(item, _buttons.size()))
			b.name = "Topic%d" % item.family
			b.tooltip_text = _effect(item)
			if selected.is_empty():
				_select(item, 0)
		if _buttons.is_empty():
			_hint = "暂无可研究的课题，请查看其他领域。"
			if research.level > 0 and not research.has_officer():
				_hint = "请在右侧任命科技官，开展高阶研究。"
			elif research.can_upgrade():
				_hint = "本级已研满四项，可以升级翰林院。"
			_action.hide()
		_action.text = "研究"
		_action.tooltip_text = "支付费用并开始研究"
	queue_redraw()


func _choice(label: String, callback: Callable) -> Button:
	var slot := _buttons.size()
	var b := _button(label, Rect2((slot % 4) * 75, 21 + floori(slot / 4.0) * 25, 72, 23), callback)
	b.set_pressed_no_signal(false)
	_buttons.append(b)
	return b


func _select(item: Dictionary, index: int) -> void:
	selected = item
	for i in _buttons.size():
		_buttons[i].set_pressed_no_signal(i == index)
	queue_redraw()


func _appoint(person: RtsUnit) -> void:
	if not game.paused and not game.finished and is_instance_valid(person) and person.alive and person.side == 0:
		research.officer = person
		game.notice.emit("%s已出任科技官。" % person.data.label)
		_change(1)


func _confirm() -> void:
	_action.set_pressed_no_signal(false)
	if site == null or not visible or game.paused or game.finished:
		return
	if not research.current(site).is_empty():
		research.cancel(site)
	elif category == OFFICER:
		category = 1
	elif not selected.is_empty():
		if not research.start(site, selected.family):
			return
	_rebuild()


func _effect(item: Dictionary) -> String:
	if item.family == Research.UPGRADE:
		return "科技提升至" + Rules.LEVELS[item.slot + 1]
	if EFFECTS.has(item.family):
		var unit := "%" if item.family in [5, 13, 14] else ""
		return "%s ＋%d%s" % [EFFECTS[item.family], item.amount, unit]
	return "计入科研进度，相关装备功能尚未开放。"


func _line(value: String, x: int, y: int, width: int, color := INK) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, width, 12, color)


func _draw() -> void:
	if not visible or not is_instance_valid(site):
		return
	var task := research.current(site)
	var heading: String = "升级翰林院" if category == UPGRADE else ("科技官" if category == OFFICER else GROUPS[category])
	if not task.is_empty():
		heading = task.label
	_line("%s · %s" % [Rules.LEVELS[research.level], heading], 1, 13, 204)
	var count := "本级 %d/4" % research.tier_count() if research.level < 2 else "已研 %d" % research.completed_count()
	_line(count, 220, 13, 77, RED)
	if not task.is_empty():
		_line(_effect(task), 0, 40, 294)
		draw_rect(Rect2(0, 52, 294, 10), Color("#422410"))
		draw_rect(Rect2(2, 54, 290 * task.progress, 6), Color("#65821a"))
		_line("进度 %d%%　剩余 %.1f 秒" % [task.progress * 100, (task.ticks - task.elapsed_ticks) * Research.STEP], 0, 84, 295)
		_line("取消后退回全部费用", 0, 113, 213)
		return
	if not _hint.is_empty():
		_line(_hint, 0, 84 if category == OFFICER else 41, 298)
	if not selected.is_empty():
		_line(_effect(selected), 0, 85, 297)
		var x := 0
		for id: String in selected.cost:
			var amount: int = selected.cost[id]
			var stock := game.treasury if id == "gold" else game.stocks[site.map_index].count(id)
			draw_texture_rect(Art.texture(id), Rect2(x, 102, 15, 15), false)
			_line(str(amount), x + 17, 114, 33, RED if amount > stock else INK)
			x += 51
		_line("%.1f 秒" % (selected.ticks * Research.STEP), x + 3, 114, 62)
	var name_label: String = research.officer.data.label if research.has_officer() else "未任命"
	var corner := _tabs[0].position
	_line("科技官", int(corner.x) + 16, int(corner.y) + 125, 72, Color("#ffdc92"))
	_line(name_label, int(corner.x) + 12, int(corner.y) + 142, 72, Color("#ffdc92"))
