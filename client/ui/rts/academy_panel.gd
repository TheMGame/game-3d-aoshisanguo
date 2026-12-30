extends Control
## Academy paper and commands are positioned in the 800 × 600 HUD space.
const Rules := preload("res://scripts/rts/buildings/construction_rules.gd")
const Research := preload("res://scripts/rts/economy/academy_research.gd")
const Art := preload("res://ui/rts/worker_art.gd")
const DIR := "res://ui/assets/academy/"
const OVERVIEW := 0
const DEMOLISH := 5
const INK := Color("#69210d")
const COMMAND := Vector2(35, 35)
const CARD := Vector2(40, 40)

var game: RtsMatch
var site: RtsStructure
var research: Research
var category := OVERVIEW
var selected := {}
var detail := preload("res://ui/rts/academy_detail.gd").new()
var hint := preload("res://ui/rts/academy_hint.gd").new()
var _revision := -1
var _tabs: Array[Button] = []
var _buttons: Array[Button] = []
var _choices: Array[Dictionary] = []
var _action: Button
var _back: Button
var _stop: Button
var _demolish: Button
var _upgrade_price := {}
var _anchor: Vector2
var _columns := 5
var _page := 0
var _images := {}


func _image(id: String) -> Texture2D:
	if not _images.has(id):
		_images[id] = load(DIR + id + ".png")
	return _images[id]


func _topic(item: Dictionary) -> Texture2D:
	return _image("topic_%02d" % research.topic_id(item))


func configure(match_game: RtsMatch, hud: Control) -> void:
	game = match_game
	research = game.research
	position = Vector2(260, 25)
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	add_child(hint)
	hint.z_index = 1
	hud.add_child(detail)
	detail.configure()
	if research == null:
		return
	for i in range(1, 5):
		_tabs.append(_command("group_%d" % i, _open.bind(i)))
	_tabs.append(_command("upgrade", _upgrade, _upgrade_price))
	_tabs[4].gui_input.connect(_blocked_upgrade)
	_action = _command("confirm", _confirm)
	_back = Art.button(self, "back", Vector2.ZERO, COMMAND, _open.bind(OVERVIEW), "", true)
	_stop = Art.button(self, "stop", Vector2.ZERO, COMMAND, _cancel, "", true)
	_demolish = Art.icon_button(self, "demolish", _image("demolish"), Vector2.ZERO, Vector2(20, 20),
			_open.bind(DEMOLISH), "")
	hint.watch(_back, "取消")
	hint.watch(_stop, research.messages.stop)
	hint.watch(_demolish, "拆除")


func _command(id: String, callback: Callable, price := {}) -> Button:
	var button := Art.icon_button(self, id, _image(id), Vector2.ZERO, COMMAND, callback, "", true)
	hint.watch(button, research.messages[id], price)
	return button


func layout(commands: Vector2) -> void:
	if research == null:
		return
	size = Vector2(maxf(300, commands.x - position.x - 10), 133)
	_anchor = commands - position + Vector2(1, 0)
	for i in _tabs.size():
		_tabs[i].position = _anchor + Vector2(37 * (i % 2), 37 * floori(i / 2.0))
	_action.position = _anchor
	_stop.position = _anchor
	_demolish.position = Vector2(_anchor.x - 36, 103)
	_position_back()
	var columns := maxi(5, floori((size.x - 75) / 45.0))
	if columns != _columns:
		_columns = columns
		_page = 0
		_revision = -1


func _position_back() -> void:
	_back.position = _anchor + Vector2(37 if _action.visible else 0, 0)


func sync(building: RtsStructure) -> void:
	visible = building != null and research != null
	if site != building:
		hint.clear()
		detail.hide()
		site = building
		category = OVERVIEW
		_page = 0
		_revision = -1
	if not visible:
		return
	if _revision != research.revision:
		_rebuild()
	if not _choices.is_empty():
		_check_funds()
	if not research.current(site).is_empty():
		queue_redraw()


func _idle() -> bool:
	return visible and not detail.visible and not game.paused and not game.finished \
			and is_instance_valid(site) and site.side == 0 and site.is_complete() and research.current(site).is_empty()


func _open(group: int) -> void:
	if not _idle():
		return
	category = group
	_page = 0
	_rebuild()


func _rebuild() -> void:
	_revision = research.revision
	hint.clear()
	var prior := selected
	selected = {}
	_choices.clear()
	for b in _buttons:
		remove_child(b)
		b.queue_free()
	_buttons.clear()
	var busy := not research.current(site).is_empty()
	if busy:
		category = OVERVIEW
		_page = 0
	var overview := category == OVERVIEW and not busy
	for tab in _tabs:
		tab.visible = overview
	_tabs[4].visible = overview and research.level < Research.MAX_LEVEL
	_tabs[4].disabled = not research.can_upgrade()
	_tabs[4].material = Art.gray() if _tabs[4].disabled else null
	if _tabs[4].visible:
		_upgrade_price.gold = research.upgrade_option().cost.gold
	_demolish.visible = overview
	_stop.visible = busy
	_action.visible = category == DEMOLISH
	_back.visible = category != OVERVIEW
	if overview:
		_completed()
	elif not busy and category != DEMOLISH:
		_topics(prior)
	_position_back()
	queue_redraw()


func _card(id: String, icon: Texture2D, at: Vector2, caption: String, callback: Callable, cost := {}) -> Button:
	var button := Art.icon_button(self, id, icon, at, CARD, callback, "")
	hint.watch(button, caption, cost)
	_buttons.append(button)
	return button


func _completed() -> void:
	var items := research.completed_projects()
	var count := _columns * 2
	# A full last slot is replaced by the arrow. The displaced item opens the next page.
	var first := _page * (count - 2)
	var more := items.size() >= first + count
	if _page > 0:
		_card("previous", _image("prev"), Vector2(3, 0), "上一页", _turn.bind(-1))
		first += 1
	var capacity := count - _buttons.size() - int(more)
	for item in items.slice(first, first + capacity):
		_card("Completed%d" % research.topic_id(item), _topic(item), _slot(), item.label, _inspect.bind(item))
	if more:
		_card("next", _image("next"), _slot(), "下一页", _turn.bind(1))


func _slot() -> Vector2:
	return Vector2(3 + 45 * (_buttons.size() % _columns), 45 * floori(_buttons.size() / float(_columns)))


func _turn(delta: int) -> void:
	if _idle():
		_page += delta
		_rebuild()


func _inspect(item: Dictionary) -> void:
	if _idle():
		hint.clear()
		detail.open(research.describe(item), _topic(item))


func _topics(prior: Dictionary) -> void:
	_choices = research.options().filter(func(item): return item.group == category)
	var top := 79 if category == 1 else 75
	for item in _choices:
		var index := _buttons.size()
		var button := _card("Topic%d" % item.family, _topic(item), Vector2(3 + 45 * index, top),
				item.label, _select.bind(index), item.cost)
		button.gui_input.connect(_blocked_topic.bind(index))
		# The outline must stay white when the underlying project becomes unavailable.
		button.draw.connect(_selection_border.bind(button, index))
	if not _choices.is_empty():
		_select(maxi(_choices.find(prior), 0))
		_action.show()
		_check_funds()


func _selection_border(button: Button, index: int) -> void:
	if _choices[index] == selected:
		button.draw_rect(Rect2(Vector2.ZERO, CARD), Color.WHITE, false, 1)


func _check_funds() -> void:
	for i in _choices.size():
		var blocked := not game.can_pay(site.map_index, _choices[i].cost)
		if _buttons[i].disabled != blocked:
			_buttons[i].disabled = blocked
			_buttons[i].material = Art.gray() if blocked else null


func _select(index: int) -> void:
	selected = _choices[index]
	for b in _buttons:
		b.queue_redraw()
	queue_redraw()


func _blocked_upgrade(event: InputEvent) -> void:
	if _tabs[4].disabled and _idle() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		game.notice.emit(Rules.research_hint(game))


func _blocked_topic(event: InputEvent, index: int) -> void:
	if _buttons[index].disabled and _idle() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var item := _choices[index]
		game.notice.emit("%s所需资源不足，%s。" % [item.label, game._missing_materials(site.map_index, item.cost)])


func _confirm() -> void:
	if not _idle():
		return
	if category == DEMOLISH:
		game.destroy_structure(site)
		sync(null)
	elif not selected.is_empty() and research.start(site, selected.family):
		_rebuild()


func _upgrade() -> void:
	if _idle() and research.start(site, Research.UPGRADE):
		_rebuild()


func _cancel() -> void:
	if _stop.visible and is_instance_valid(site) and research.cancel(site):
		_rebuild()


func _line(value: String, x: int, y: int, width: int) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, width, 12, INK)


func _draw() -> void:
	if not visible or not is_instance_valid(site):
		return
	var task := research.current(site)
	if not task.is_empty():
		_draw_task(task)
		return
	for b in _buttons:
		draw_rect(Rect2(b.position + Vector2(3, 3), b.size), Color.BLACK)
	if category == OVERVIEW:
		_draw_officer()
	elif category == DEMOLISH:
		_line("您确定吗？", 3, 23, 290)
	elif selected.is_empty():
		_line(research.messages.empty, 3, 13, 290)
	else:
		var item := research.describe(selected)
		_line(item.name, 0, 13, 290)
		# Original descriptions wrap after twenty full-width Chinese characters.
		var y := 20 if category == 1 else 16
		draw_multiline_string(get_theme_default_font(), Vector2(0, y + 13), item.effect,
				HORIZONTAL_ALIGNMENT_LEFT, 241, 12, 3, INK)


func _draw_officer() -> void:
	if research.has_officer():
		draw_texture_rect(_image("officer"), Rect2(3, 95, 20, 20), false)
		_line(research.officer.data.label, 28, 110, 160)
		draw_texture_rect(_image("intellect"), Rect2(3, 115, 23, 16), false)
		_line(str(research.officer_rating()), 28, 128, 128)
	elif research.level > 0:
		_line(research.messages.officer_required, 3, 109, 285)


func _draw_task(task: Dictionary) -> void:
	var upgrading: bool = task.family == Research.UPGRADE
	var y := 35 if upgrading else 46
	if upgrading:
		_line(research.messages.upgrading, 3, 28, 290)
	else:
		draw_texture_rect(_topic(task), Rect2(3, 0, 40, 40), false)
		_line(task.label, 46, 13, 245)
	draw_rect(Rect2(3, y, 120, 10), Color("#080c08"))
	draw_rect(Rect2(4, y + 1, 118, 8), Color("#00046b"))
	draw_rect(Rect2(4, y + 1, floori(118 * task.progress), 8), Color("#087908"))
