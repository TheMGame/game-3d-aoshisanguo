extends Control
## The four offices share a roster. Only confirmation changes assignments.
signal closed

const Art := preload("res://ui/rts/worker_art.gd")
const MenuArt := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const IconBadge := preload("res://ui/rts/icon_badge.gd")
const ICONS := "res://ui/assets/academy/"
const PER_PAGE := 8
const INK := Color("#3a1307")

var game: RtsMatch
var buttons: Array[Button] = []
var confirm: Button
var cancel: Button
var previous_page: Button
var next_page: Button
var role := RtsMatch.Office.SECURITY
var tabs: Array[Button] = []
var _page := 0
var _roster: Array[RtsUnit] = []
var _selected: RtsUnit
var _actions := Control.new()


func command(parent: Control, id: String, at: Vector2, action: Callable, tip: String) -> Button:
	return Art.icon_button(parent, id, load(ICONS + id + ".png"), at, Vector2(35, 35), action, tip, true)


func configure(match_game: RtsMatch) -> void:
	game = match_game
	position = Vector2(258, 24)
	size = Vector2(298, 131)
	hide()
	add_child(_actions)
	var active := Look.flat(Color("#8b2917"), Look.GOLD_BRIGHT, 3, 0, 2)
	for i in RtsMatch.OFFICE_NAMES.size():
		var tab := Button.new()
		tab.focus_mode = FOCUS_NONE
		tab.toggle_mode = true
		tab.text = RtsMatch.OFFICE_NAMES[i] + "官"
		Look.style_button(tab, false, 2, 1)
		tab.add_theme_stylebox_override("pressed", active)
		tab.add_theme_stylebox_override("hover_pressed", active)
		tab.add_theme_font_size_override("font_size", 12)
		tab.position = Vector2(i * 75, -2)
		tab.size = Vector2(71, 25)
		tab.pressed.connect(_switch_role.bind(i))
		add_child(tab)
		tabs.append(tab)
	confirm = command(_actions, "confirm", Vector2.ZERO, _appoint, "确认任命")
	cancel = Art.button(_actions, "back", Vector2(37, 0), Vector2(35, 35), closed.emit, "取消任命并返回", true)
	previous_page = command(_actions, "prev", Vector2(0, 37), _turn.bind(-1), "上一页")
	next_page = command(_actions, "next", Vector2(37, 37), _turn.bind(1), "下一页")
	IconBadge.decorate(confirm, "Y", "确认")
	IconBadge.decorate(cancel, "Esc", "返回")
	IconBadge.decorate(previous_page, "Q", "上页")
	IconBadge.decorate(next_page, "E", "下页")
	for i in PER_PAGE:
		var b := MenuArt.hit(self, Rect2((i % 4) * 75, 28 + floori(i / 4.0) * 32, 71, 28), _choose.bind(i))
		b.toggle_mode = true
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 13)
		for state in ["normal", "hover", "pressed", "hover_pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("#542c16") if state == "normal" else Color("#863718")
			style.border_color = Color("#a96e34") if state == "normal" else Color("#ffda63")
			style.set_border_width_all(1)
			b.add_theme_stylebox_override(state, style)
			b.add_theme_color_override("font_" + ("" if state == "normal" else state + "_") + "color", Color("#ffe3a2"))
		buttons.append(b)


func layout(commands: Vector2) -> void:
	_actions.position = commands - position


func _switch_role(next: RtsMatch.Office) -> void:
	role = next
	_selected = null
	refresh()


func open(initial_role: RtsMatch.Office = role) -> void:
	role = initial_role
	_page = 0
	_selected = null
	show()
	refresh()


func refresh() -> void:
	if game.research == null or game.finished:
		closed.emit()
		return
	var roster := game.units.filter(game.can_hold_office)
	if roster != _roster:
		_roster = roster
		_page = mini(_page, maxi(0, ceili(_roster.size() / float(PER_PAGE)) - 1))
		_selected = null
	var first := _page * PER_PAGE
	for i in PER_PAGE:
		var unit := _roster[first + i] if first + i < _roster.size() else null
		buttons[i].visible = unit != null
		if unit != null:
			buttons[i].text = unit.data.label
			buttons[i].set_pressed_no_signal(unit == _selected)
	previous_page.visible = _roster.size() > PER_PAGE
	next_page.visible = previous_page.visible
	previous_page.disabled = _page == 0
	next_page.disabled = first + PER_PAGE >= _roster.size()
	for i in tabs.size():
		tabs[i].set_pressed_no_signal(i == role)
		var holder := game.appointed(i)
		tabs[i].tooltip_text = "现任" + tabs[i].text + "　" + (str(holder.data.label) if holder != null else "未任命")
	confirm.tooltip_text = "确认任命" + tabs[role].text
	confirm.disabled = game.paused or _selected == null or _selected == game.appointed(role)
	for b in [previous_page, next_page, confirm]:
		b.material = Art.gray() if b.disabled else null
	queue_redraw()


func _turn(step: int) -> void:
	_page += step
	_selected = null
	refresh()


func _choose(index: int) -> void:
	_selected = _roster[_page * PER_PAGE + index]
	refresh()


func _appoint() -> void:
	if not is_visible_in_tree():
		return
	refresh()
	if confirm.disabled or not game.appoint_officer(role, _selected):
		return
	game.notice.emit("%s已出任%s。" % [_selected.data.label, tabs[role].text])
	closed.emit()


func _draw() -> void:
	var font := Look.body_font(0.35)
	draw_texture_rect(preload("res://ui/assets/academy/officer.png"), Rect2(0, 94, 20, 20), false)
	if next_page.visible:
		var pages := ceili(_roster.size() / float(PER_PAGE))
		draw_string(font, Vector2(250, 103), "%d / %d" % [_page + 1, pages], HORIZONTAL_ALIGNMENT_RIGHT, 46, 12, INK)
	var detail := tabs[role].tooltip_text
	var hint := "请选择武将，再点右侧「确认」。"
	if _roster.is_empty():
		hint = "暂无可任命的武将，可前往客栈招募。"
	elif _selected != null:
		var data := _selected.data
		detail = "%s　智力 %d　武力 %d　统帅 %d" % [
			data.label, data.get("intelligence", 0), data.get("strength", 0), data.get("leadership", 0)]
		var previous := PackedStringArray()
		for i in tabs.size():
			if game.appointed(i) == _selected:
				previous.append(tabs[i].text)
		if _selected == game.appointed(role):
			hint = "该武将已担任%s。" % tabs[role].text
		elif not previous.is_empty():
			hint = "改任%s后，%s将空缺。" % [tabs[role].text, "、".join(previous)]
		else:
			hint = "确认任命%s为%s。" % [data.label, tabs[role].text]
	draw_string(font, Vector2(24, 103), detail, HORIZONTAL_ALIGNMENT_LEFT, 224 if next_page.visible else 274, 12, INK)
	draw_string(font, Vector2(24, 119), hint, HORIZONTAL_ALIGNMENT_LEFT, 274, 12, INK)
