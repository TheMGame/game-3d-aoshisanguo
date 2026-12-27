extends Control
## Both appointments use the same roster and confirmation controls.
signal closed

const Art := preload("res://ui/rts/worker_art.gd")
const MenuArt := preload("res://ui/rts/skirmish_art.gd")
const IconBadge := preload("res://ui/rts/icon_badge.gd")
const ICONS := "res://ui/assets/academy/"
const PER_PAGE := 8
const INK := Color("#60230f")

var game: RtsMatch
var buttons: Array[Button] = []
var confirm: Button
var cancel: Button
var previous_page: Button
var next_page: Button
var ritual := false
var switch_role: Button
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
	switch_role = Button.new()
	switch_role.focus_mode = FOCUS_NONE
	switch_role.add_theme_font_size_override("font_size", 12)
	switch_role.position = Vector2(140, -2)
	switch_role.size = Vector2(79, 25)
	switch_role.pressed.connect(_switch_role)
	add_child(switch_role)
	confirm = command(_actions, "confirm", Vector2.ZERO, _appoint, "确认任命科技官")
	cancel = Art.button(_actions, "back", Vector2(37, 0), Vector2(35, 35), closed.emit, "取消任命并返回", true)
	previous_page = command(_actions, "prev", Vector2(0, 47), _turn.bind(-1), "上一页")
	next_page = command(_actions, "next", Vector2(37, 47), _turn.bind(1), "下一页")
	IconBadge.decorate(confirm, "Y", "确认", Rect2(0, 35, 35, 11), 9, false)
	IconBadge.decorate(cancel, "Esc", "返回", Rect2(0, 35, 35, 11), 9, false)
	IconBadge.decorate(previous_page, "Q", "上页", Rect2(0, 35, 35, 11), 9, false)
	IconBadge.decorate(next_page, "E", "下页", Rect2(0, 35, 35, 11), 9, false)
	for i in PER_PAGE:
		var b := MenuArt.hit(self, Rect2((i % 4) * 75, 28 + floori(i / 4.0) * 35, 71, 31), _choose.bind(i))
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


func _switch_role() -> void:
	ritual = not ritual
	_selected = null
	refresh()


func open() -> void:
	ritual = false
	_page = 0
	_selected = null
	show()
	refresh()


func refresh() -> void:
	if game.research == null or game.finished:
		closed.emit()
		return
	var roster := game.units.filter(func(u: RtsUnit): return u.side == 0 and u.kind == "general" and u.alive)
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
	switch_role.text = "选科技官" if ritual else "选祭祀官"
	confirm.tooltip_text = "确认任命祭祀官" if ritual else "确认任命科技官"
	confirm.disabled = game.paused or _selected == null or _selected == (game.temples.officer if ritual else game.research.officer)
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
	if not is_visible_in_tree() or game.paused or game.finished or game.research == null:
		return
	refresh()
	if confirm.disabled:
		return
	if ritual:
		game.temples.officer = _selected
		game.notice.emit("%s已出任祭祀官。" % _selected.data.label)
	else:
		game.research.officer = _selected
		game.notice.emit("%s已出任科技官。" % _selected.data.label)
	closed.emit()


func _draw() -> void:
	var font := get_theme_default_font()
	var current := str(game.research.officer.data.label) if game.research.has_officer() else "未任命"
	if ritual:
		current = str(game.temples.officer.data.label) if game.temples.has_officer() else "未任命"
	draw_texture(preload("res://ui/assets/academy/officer.png"), Vector2.ZERO)
	draw_string(font, Vector2(24, 16), ("祭祀官员 " if ritual else "科技官员 ") + current, HORIZONTAL_ALIGNMENT_LEFT, 114, 13, INK)
	if next_page.visible:
		var pages := ceili(_roster.size() / float(PER_PAGE))
		draw_string(font, Vector2(222, 16), "%d / %d" % [_page + 1, pages], HORIZONTAL_ALIGNMENT_RIGHT, 72, 12, INK)
	var detail := "请选择一名武将，再点右侧确认任命。"
	if _roster.is_empty():
		detail = "暂无可任命的武将。"
	elif _selected != null:
		var data := _selected.data
		detail = "%s　智力 %d　武力 %d　统帅 %d" % [
			data.label, data.get("intelligence", 0), data.get("strength", 0), data.get("leadership", 0)]
	draw_string(font, Vector2(0, 117), detail, HORIZONTAL_ALIGNMENT_LEFT, 298, 12, INK)
