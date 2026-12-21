extends Control
## Keep the training queue and the garrison on separate pages. The simulation
## stores both in arrival order, so select by unit rather than by queue offset.
const CARDS := {
	"worker": preload("res://ui/assets/worker/portrait.png"),
	"swordsman": preload("res://ui/assets/opening/blade.png"),
	"spearman": preload("res://ui/assets/opening/spear.png"),
	"archer": preload("res://ui/assets/opening/bow.png"),
	"axeman": preload("res://ui/assets/opening/axeman_card.png"),
	"gold_spearman": preload("res://ui/assets/opening/gold_spearman_card.png"),
	"crossbowman": preload("res://ui/assets/opening/crossbowman_card.png"),
}
const PORTRAITS := {
	"swordsman": preload("res://ui/assets/opening/swordsman.png"),
	"spearman": preload("res://ui/assets/opening/spearman.png"),
	"archer": preload("res://ui/assets/opening/archer.png"),
	"axeman": preload("res://ui/assets/opening/axeman.png"),
	"gold_spearman": preload("res://ui/assets/opening/gold_spearman.png"),
	"crossbowman": preload("res://ui/assets/opening/crossbowman.png"),
}
const SKY := preload("res://ui/assets/opening/dusk.png")
const RESOURCES := {
	"gold": {"label": "金钱", "icon": preload("res://ui/assets/worker/gold.png")},
	"wood": {"label": "木材", "icon": preload("res://ui/assets/worker/wood.png")},
	"iron": {"label": "铁", "icon": preload("res://ui/assets/worker/iron.png")},
}
const INK := Color("#57210d")
const RED := Color("#99220d")
const GOLD := Color("#ffe58c")
const JADE := Color("#35796b")
const BRONZE := Color("#b56b17")
const RULE := Color("#7d421b9e")
const COLUMNS := 5

var game: RtsMatch
var site: RtsStructure
var selected: RtsUnit
var members: Array[RtsUnit] = []
var _pressed: Array[RtsUnit] = []
var _garrison := false
var _promotion := false
var _jobs: Array[Dictionary] = []
var _tabs: Array[Button] = []
var _cards: Array[Control] = []
var _release: Button
var _dismiss: Button
var _list_width := 0
var _detail_x := 0
var _wide := false


func configure(match_game: RtsMatch) -> void:
	game = match_game
	position = Vector2(258, 24)
	size = Vector2(298, 131)
	mouse_filter = MOUSE_FILTER_STOP
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for i in 2:
		var tab := _button("Garrison" if i else "Training", _switch.bind(i == 1))
		tab.toggle_mode = true
		tab.tooltip_text = "查看回营休整的军士" if i else "查看正在训练和候训的民夫"
		_tabs.append(tab)
	for i in game.barracks.CAPACITY:
		var card := Control.new()
		card.name = "Member%d" % i
		card.gui_input.connect(_click.bind(i))
		card.mouse_entered.connect(queue_redraw)
		card.mouse_exited.connect(queue_redraw)
		card.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		add_child(card)
		_cards.append(card)
	_release = _button("Release", _confirm.bind(false))
	_dismiss = _button("Dismiss", _confirm.bind(true))
	for button in [_release, _dismiss]:
		button.button_down.connect(func(): _pressed.assign(members))
	hide()


func _button(id: String, action: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.focus_mode = FOCUS_NONE
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 12)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var frame := StyleBoxFlat.new()
		frame.set_content_margin_all(2)
		frame.set_border_width_all(1)
		frame.bg_color = Color("#582f19") if state == "normal" else Color("#842d12")
		frame.border_color = Color("#9a642e") if state == "normal" else GOLD
		if state == "disabled":
			frame.bg_color = Color("#65472e")
			frame.border_color = RULE
		button.add_theme_stylebox_override(state, frame)
		var key: String = "font_color" if state == "normal" else "font_%s_color" % state
		button.add_theme_color_override(key, Color("#cab08c") if state == "disabled" else GOLD)
	button.pressed.connect(action)
	add_child(button)
	return button


func layout(command_x: float) -> void:
	size.x = clampf(command_x - position.x - 15, 298, 560)
	_wide = size.x >= 472
	_list_width = mini(220, floori(size.x * 0.51))
	_detail_x = _list_width + 20 + (85 if _wide else 0)
	var tab_width := floori((_list_width - 4) / 2.0)
	for i in _tabs.size():
		_tabs[i].position = Vector2(i * (tab_width + 4), 3)
		_tabs[i].size = Vector2(tab_width, 24)
	var step := floori(float(_list_width + 4) / COLUMNS)
	var edge := mini(step - 4, 36)
	for i in _cards.size():
		_cards[i].position = Vector2(step * (i % COLUMNS), 51 - floori(edge / 2.0) + 40 * floori(float(i) / COLUMNS))
		_cards[i].size = Vector2(edge, edge)
	_layout_actions()
	queue_redraw()


func _layout_actions() -> void:
	var width := int(size.x) - _detail_x
	var half := floori((width - 5) / 2.0)
	_release.position = Vector2(_detail_x, 97)
	_release.size = Vector2(half if _garrison else width, 27)
	_dismiss.position = Vector2(_detail_x + half + 5, 97)
	_dismiss.size = Vector2(half, 27)


func sync(building: RtsStructure) -> void:
	if building != site:
		site = building
		_garrison = false
		_promotion = is_instance_valid(site) and site.kind == "elite_barracks"
		selected = null
		members.clear()
		_pressed.clear()
	visible = is_instance_valid(site)
	_jobs.clear()
	if not visible:
		return
	var soldiers := game.barracks.count(site, true)
	var recruits := site.queue.size() - soldiers
	if (recruits == 0 or soldiers == 0) and _garrison != (soldiers > 0):
		_garrison = soldiers > 0
		members.clear()
		_pressed.clear()
	for i in 2:
		var count := soldiers if i else recruits
		_tabs[i].visible = not _promotion and not site.queue.is_empty()
		_tabs[i].text = "%s %d/%d" % ["驻营" if i else "训练", count, game.barracks.CAPACITY]
		_tabs[i].disabled = count == 0
		_tabs[i].set_pressed_no_signal(_garrison == (i == 1))
	var roster: Array[RtsUnit] = []
	for job in site.queue:
		if job.get("recovery", false) == _garrison:
			_jobs.append(job)
			roster.append(job.unit)
	for i in range(members.size() - 1, -1, -1):
		if members[i] not in roster:
			members.remove_at(i)
	if members.is_empty() and not _jobs.is_empty():
		members.append(_jobs[0].unit)
	selected = null if members.is_empty() else members.back()
	for i in _cards.size():
		var card := _cards[i]
		card.visible = i < _jobs.size()
		if card.visible:
			card.tooltip_text = _hint(_jobs[i], i)
	_release.visible = selected != null
	_dismiss.visible = _release.visible and _garrison
	_release.disabled = game.paused or game.finished
	var elite := _garrison and members.any(func(member): return member.kind in RtsUnit.ELITES)
	_dismiss.disabled = _release.disabled or elite
	var suffix := " ×%d" % members.size() if members.size() > 1 else ""
	_release.text = "离营" + suffix if _garrison else "退训"
	_dismiss.text = "解职" + suffix
	_release.tooltip_text = "所选军士离营，前往集结点" if _garrison else "民夫离营，退回已付的训练费"
	_dismiss.tooltip_text = "所选军士解除军职，转回民夫，训练度减少 %d 点" % game.barracks.DISMISS_LOSS
	if elite:
		_dismiss.tooltip_text = "精锐不能解职。请只选择普通军士。"
	if _promotion:
		_release.text = "取消升级"
		_release.tooltip_text = "军士以原兵种离营，退回已付的升级费。"
	_layout_actions()
	queue_redraw()


func _hint(job: Dictionary, index: int) -> String:
	if _garrison:
		var note := "　精锐不能解职" if job.unit.kind in RtsUnit.ELITES else ""
		return "%s · %s%s\n左键查看，Ctrl 或 Shift 加左键多选\n右键让这名军士离营" % [
			job.unit.data.label, _status(job, index), note]
	var cost := PackedStringArray()
	for key: String in job.cost:
		cost.append("%s %d" % [RESOURCES[key].label, job.cost[key]])
	return "%s转%s · %s\n%s　%s\n用时 %.1f 秒　左键查看，右键%s" % [
		job.unit.data.label, game.config.units[job.kind].label, _status(job, index),
		"已付" if job.get("started", true) else "所需", "　".join(cost),
		job.get("duration", game.config.units[job.kind].seconds), "取消升级" if _promotion else "退训"]


func _switch(garrison: bool) -> void:
	_garrison = garrison
	sync(site)


func _click(event: InputEvent, index: int) -> void:
	if not event is InputEventMouseButton or not event.pressed or index >= _jobs.size():
		return
	if not is_instance_valid(site) or _jobs[index] not in site.queue:
		return
	var member: RtsUnit = _jobs[index].unit
	if event.button_index == MOUSE_BUTTON_LEFT:
		if not _garrison or not (event.ctrl_pressed or event.shift_pressed):
			members.clear()
		if member not in members:
			members.append(member)
		elif members.size() > 1:
			members.erase(member)
	elif event.button_index == MOUSE_BUTTON_RIGHT and not game.paused and not game.finished:
		game.barracks.release(site, member)
	else:
		return
	accept_event()
	sync(site)


func _confirm(dismiss: bool) -> void:
	# A completion between press and release can select the next trainee.
	if not visible or game.paused or game.finished or not is_instance_valid(site) or _pressed != members:
		return
	for member in _pressed:
		if not is_instance_valid(member) or not site.queue.any(func(job): return job.unit == member):
			return
		if dismiss and member.kind in RtsUnit.ELITES:
			return
	for member in _pressed:
		game.barracks.release(site, member, dismiss)
	_pressed.clear()
	sync(site)


func _status(job: Dictionary, index: int) -> String:
	if job.get("recovery", false):
		return "待命" if job.unit.stamina >= 100 and job.unit.training >= 100 else "休整中"
	if index > 0:
		return "候训"
	if _promotion:
		if job.started:
			return "升级中"
		return "缺金" if game.treasury < job.cost.gold else "待升级"
	return "训练中" if job.get("started", true) else "等待物资"


func _progress(job: Dictionary) -> float:
	if job.get("recovery", false):
		return minf(job.unit.stamina, job.unit.training) / 100.0
	var duration := float(job.get("duration", game.config.units[job.kind].seconds))
	return clampf(1.0 - float(job.remaining) / maxf(duration, 0.001), 0, 1)


func _text(value: String, x: int, y: int, width: int, tint := INK, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), value, align, width, 12, tint)


func _meter(rect: Rect2, ratio: float, color: Color) -> void:
	draw_rect(rect, Color("#482711"))
	rect = rect.grow(-1)
	rect.size.x *= clampf(ratio, 0, 1)
	draw_rect(rect, color)


func _portrait(kind: String, x: int) -> void:
	var box := Rect2(x, 8, 70, 110)
	draw_rect(box.grow(2), Color("#70451f"))
	draw_texture_rect(SKY, box, false)
	draw_texture_rect(PORTRAITS[kind], box, false)


func _cost(price: Dictionary, x: int, y: int, width: int, paid: bool) -> void:
	var step := floori(float(width) / 3)
	for key: String in price:
		var available := game.treasury if key == "gold" else game.stocks[site.map_index].count(key)
		draw_texture_rect(RESOURCES[key].icon, Rect2(x, y - 13, 16, 16), false)
		_text("%d" % price[key], x + 18, y, step - 18, RED if not paid and price[key] > available else INK)
		x += step


func _empty() -> void:
	if _promotion:
		_draw_routes()
		return
	var kind: String = site.data.trains
	var stats: Dictionary = game.config.units[kind]
	var width := floori((size.x - 107) / 2.0) if _wide else int(size.x) - 86
	_portrait(kind, 3)
	_text("训练%s" % stats.label, 86, 19, width, RED)
	_text("新兵 %.1f 秒" % stats.seconds, 86, 19, width, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	_cost(stats.cost, 86, 44, width, false)
	draw_line(Vector2(86, 56), Vector2(86 + width, 56), RULE)
	var x := 86
	if _wide:
		_text("训练名额", 86, 81, width)
		_text("驻营名额", 86, 110, width)
		for i in 2:
			_text("0 / %d" % game.barracks.CAPACITY, 86, 81 + i * 29, width, INK, HORIZONTAL_ALIGNMENT_RIGHT)
		x += width + 21
		draw_line(Vector2(x - 12, 6), Vector2(x - 12, 121), RULE)
		_text("保留训练度可缩短再训时间。", x, 83, width)
	_text("选中民夫，右键兵营入营训练。", x, 19 if _wide else 76, width)
	_text("军士回营可恢复体力和训练度。", x, 51 if _wide else 99, width)
	var rally := "已设自动升级，右键地面取消。" if is_instance_valid(site.rally_target) else "右键精锐兵营可自动升级新兵。"
	_text(rally, x, 115 if _wide else 122, width)


func _draw_routes() -> void:
	var routes: Dictionary = game.barracks.PROMOTIONS
	var width := floori(size.x / routes.size())
	var x := 0
	for source: String in routes:
		var kind: String = routes[source]
		var target: Dictionary = game.config.units[kind]
		var label := "%s → %s" % [game.config.units[source].label, target.label]
		var gold: int = target.cost.gold
		var tint := RED if gold > game.treasury else INK
		if x > 0:
			draw_line(Vector2(x, 6), Vector2(x, 94), RULE)
		if _wide:
			var portrait := Rect2(x + 8, 9, 52, 82)
			draw_rect(portrait.grow(1), INK)
			draw_texture_rect(PORTRAITS[kind], portrait, false)
			_text(label, x + 69, 25, width - 70)
			draw_texture_rect(RESOURCES.gold.icon, Rect2(x + 69, 42, 16, 16), false)
			_text("%d 金" % gold, x + 89, 55, width - 90, tint)
			_text("用时 %d 秒" % target.seconds, x + 69, 83, width - 70)
		else:
			var center := x + floori(width / 2.0)
			var box := Rect2(center - 23, 5, 46, 46)
			draw_rect(box.grow(1), INK)
			draw_texture_rect(CARDS[kind], box, false)
			_text(label, x, 68, width, INK, HORIZONTAL_ALIGNMENT_CENTER)
			draw_texture_rect(RESOURCES.gold.icon, Rect2(center - 36, 76, 16, 16), false)
			_text("%d" % gold, center - 17, 89, 22, tint)
			_text("%d 秒" % target.seconds, center + 9, 89, 36)
		x += width
	draw_line(Vector2(0, 100), Vector2(size.x, 100), RULE)
	var note := "选中军士，右键本营升级。精锐不能解职。"
	if _wide:
		note = "选中军士，右键本营升级。精锐可回普通兵营休整，不能解职。"
	_text(note, 0, 122, int(size.x), INK, HORIZONTAL_ALIGNMENT_CENTER)


func _draw() -> void:
	if not is_instance_valid(site):
		return
	if _jobs.is_empty():
		_empty()
		return
	var index := -1
	for i in _cards.size():
		var box := _cards[i].get_rect()
		if i >= _jobs.size():
			draw_rect(box, Color("#7a421c20"))
			draw_rect(box, Color("#82482450"), false, 1)
			continue
		var job := _jobs[i]
		if not is_instance_valid(job.unit):
			continue
		if job.unit == selected:
			index = i
		var chosen: bool = job.unit in members
		draw_rect(box.grow(2), Color("#713219") if chosen else Color("#502e19a8"))
		draw_texture_rect(CARDS[job.unit.kind], box, false)
		if chosen or box.has_point(get_local_mouse_position()):
			draw_rect(box.grow(1), GOLD, false, 2 if chosen else 1)
		if chosen:
			var corner := box.position + Vector2(box.size.x - 10, 0)
			draw_rect(Rect2(corner, Vector2(10, 10)), RED)
			draw_line(corner + Vector2(2, 5), corner + Vector2(4, 8), GOLD, 2, true)
			draw_line(corner + Vector2(4, 8), corner + Vector2(8, 2), GOLD, 2, true)
		_meter(Rect2(box.position.x + 2, box.end.y - 7, box.size.x - 4, 5), _progress(job),
				JADE if _garrison else BRONZE)
	var hint := "Ctrl 多选，右键离营" if _garrison else "左键查看，右键退训"
	if _promotion:
		_text("升级 %d/%d" % [_jobs.size(), game.barracks.CAPACITY], 0, 19, _list_width)
		_text("精锐不能解职", 0, 19, _list_width, RED, HORIZONTAL_ALIGNMENT_RIGHT)
		draw_line(Vector2(0, 26), Vector2(_list_width, 26), RULE)
		hint = "左键查看，右键取消升级"
	_text(hint, 0, 124, _list_width, INK, HORIZONTAL_ALIGNMENT_CENTER)
	draw_line(Vector2(_list_width + 9, 4), Vector2(_list_width + 9, 124), RULE)
	if index < 0:
		return
	var job := _jobs[index]
	var x := _detail_x
	var width := int(size.x) - x
	if _wide:
		_portrait(selected.kind if _garrison else job.kind, x - 83)
	var label: String = selected.data.label
	if not _garrison:
		label += " → " + str(game.config.units[job.kind].label)
	_text(label, x, 19, width)
	var status := _status(job, index)
	if _garrison and job.remaining > 0.0:
		status = "休整 %.1f 秒" % job.remaining
	_text(status, x, 19, width, RED, HORIZONTAL_ALIGNMENT_RIGHT)
	if _garrison:
		for i in 2:
			var ratio := selected.training if i else selected.stamina
			var y := 49 + i * 30
			_text("训练度" if i else "体力", x, y, 39)
			_meter(Rect2(x + 42, y - 10, width - 81, 9), ratio / 100.0, BRONZE if i else JADE)
			_text("%d%%" % ratio, x, y, width, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		var ratio := _progress(job)
		_meter(Rect2(x, 30, width, 9), ratio, BRONZE)
		var timing := "剩余 %.1f 秒" % job.remaining if index == 0 else "前有 %d 人" % index
		if _promotion and index == 0 and not job.started and game.treasury < job.cost.gold:
			timing = "补齐后自动升级"
		_text(timing, x, 58, width)
		_text("%d%%" % (ratio * 100), x, 58, width, INK, HORIZONTAL_ALIGNMENT_RIGHT)
		if _promotion:
			draw_texture_rect(RESOURCES.gold.icon, Rect2(x, 69, 16, 16), false)
			var shortage: int = job.cost.gold - game.treasury
			_text("%s %d 金" % ["已付" if job.started else "所需", job.cost.gold], x + 19, 82, width - 19)
			if not job.started and shortage > 0:
				_text("缺 %d 金" % shortage, x, 82, width, RED, HORIZONTAL_ALIGNMENT_RIGHT)
		else:
			_cost(job.cost, x, 82, width, job.get("started", true))
