extends Control
## Keep the essential details within the 800 x 600 HUD. On wider screens
## the extra parchment can hold the ability bars and a treasury preview.
const Inn := preload("res://scripts/rts/economy/inn_recruitment.gd")
const Portraits := preload("res://ui/rts/officer_portraits.gd")
const Art := preload("res://ui/rts/worker_art.gd")
const INK := Color("#5b210d")
const RED := Color("#9a210b")
const GOLD := Color("#ffdb72")
const DIVIDER := Color("#83462080")

var game: RtsMatch
var site: RtsStructure
var selected := -1
var _ids: Array[int] = []
var _cards: Array[Button] = []
var _confirm: Button
var _pressed_id := -1
var _wide := false


func configure(match_game: RtsMatch) -> void:
	game = match_game
	position = Vector2(258, 24)
	size = Vector2(298, 131)
	mouse_filter = MOUSE_FILTER_STOP
	for i in Inn.CAPACITY:
		var card := _button("Guest%d" % i, Rect2(54 * i, 5, 49, 76), _choose.bind(i))
		card.toggle_mode = true
		card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.expand_icon = true
		card.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_cards.append(card)
	_confirm = _button("Recruit", Rect2(172, 95, 119, 29), hire)
	_confirm.button_down.connect(press_recruit)
	hide()


func layout(command_x: float) -> void:
	size.x = clampf(command_x - position.x - 15, 298, 600)
	_wide = size.x >= 496
	for i in _cards.size():
		var card := _cards[i]
		card.position.x = i * (69 if _wide else 54)
		card.size = Vector2(62, 96) if _wide else Vector2(49, 76)
	_confirm.position.x = size.x - 134 if _wide else 172.0
	queue_redraw()


func _button(id: String, rect: Rect2, callback: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = FOCUS_NONE
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 13)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var frame := StyleBoxFlat.new()
		frame.set_content_margin_all(2)
		frame.set_border_width_all(2)
		frame.border_color = Color("#674027") if state in ["normal", "disabled"] else GOLD
		frame.bg_color = Color("#7d2c13") if state != "disabled" else Color("#544337")
		button.add_theme_stylebox_override(state, frame)
		button.add_theme_color_override("font_" + ("" if state == "normal" else state + "_") + "color", Color("#ffe29a"))
	button.pressed.connect(callback)
	add_child(button)
	return button


func sync(building: RtsStructure) -> void:
	visible = building != null
	if site != building:
		site = building
		selected = -1
		_pressed_id = -1
		_ids.clear()
	if not visible:
		return
	if _ids != site.inn_guests:
		_ids.assign(site.inn_guests)
		selected = _ids[0] if not _ids.is_empty() else -1
		for i in _ids.size():
			var stats: Dictionary = game.config.generals[_ids[i]]
			_cards[i].icon = Portraits.texture(_ids[i], stats.model)
			_cards[i].tooltip_text = "%s　%s" % [stats.label, game.config.profiles[stats.model_id].label]
	for i in _cards.size():
		var card := _cards[i]
		card.visible = not site.inn_hired and i < _ids.size()
		if card.visible:
			card.set_pressed_no_signal(selected == _ids[i])
	_confirm.visible = not site.inn_hired and selected >= 0
	if _confirm.visible:
		var stats: Dictionary = game.config.generals[selected]
		var missing := Inn.fee(stats, game.city_morale(site.map_index)) - game.treasury
		_confirm.disabled = game.paused or game.finished
		_confirm.text = "还差 %d 金钱" % missing if missing > 0 else "招募" + str(stats.label)
		_confirm.tooltip_text = "支付招募费，武将将前往本店集结点。"
	queue_redraw()


func _choose(index: int) -> void:
	if visible and not game.paused and not game.finished and index < _ids.size():
		selected = _ids[index]
		sync(site)


func press_recruit() -> void:
	_pressed_id = selected


func hire() -> void:
	# A refresh between mouse down and up can auto-select a different guest.
	if not visible or site == null or selected < 0 or selected != _pressed_id or _confirm.disabled:
		return
	game.inns.recruit(site, selected)
	sync(site)


func _text(value: String, x: int, y: int, width: int, color := INK, centered := false) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), value,
			HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT, width, 12, color)


func _draw() -> void:
	if not is_instance_valid(site):
		return
	var timing := "%d 秒后更新名单" % game.inns.seconds_left()
	if site.inn_hired or _ids.is_empty():
		_text("没有在野武将。" if _ids.is_empty() else "本月不能再招募武将了。", 5, 31, 288)
		_text(timing, 5, 57, 288, RED)
		_text("门灯亮起时可招募，每家客栈每轮限一人。", 5, 91, 288)
		_text("右键地面可设置武将集结点。", 5, 114, 288)
		return
	for i in _ids.size():
		var id := _ids[i]
		var card := _cards[i]
		_text(game.config.generals[id].label, int(card.position.x), int(card.size.y) + 21, int(card.size.x),
				RED if id == selected else INK, true)
	if _wide:
		_draw_wide(timing)
		return
	_text(timing, 0, 119, 160)
	draw_line(Vector2(164, 5), Vector2(164, 124), DIVIDER)
	var stats: Dictionary = game.config.generals[selected]
	_text("%s　%d 级" % [game.config.profiles[stats.model_id].label, stats.level], 173, 16, 123)
	_text("智力 %d　武力 %d" % [stats.intelligence, stats.strength], 173, 38, 123)
	_text("统帅 %d　经验 %d" % [stats.leadership, stats.experience], 173, 58, 123)
	var price := Inn.fee(stats, game.city_morale(site.map_index))
	draw_texture_rect(Art.texture("gold"), Rect2(173, 70, 16, 16), false)
	_text("招募费 %d" % price, 194, 83, 99, RED if price > game.treasury else INK)


func _draw_wide(timing: String) -> void:
	var x := int(_confirm.position.x)
	draw_line(Vector2(209, 5), Vector2(209, 124), DIVIDER)
	_text(timing, x, 18, 126, INK, true)
	var stats: Dictionary = game.config.generals[selected]
	var price := Inn.fee(stats, game.city_morale(site.map_index))
	draw_line(Vector2(x - 13, 5), Vector2(x - 13, 124), DIVIDER)
	_text("%s　%d 级" % [game.config.profiles[stats.model_id].label, stats.level], 221, 18, 115)
	_text("经验 %d" % stats.experience, x - 74, 18, 60)
	var values := [stats.intelligence, stats.strength, stats.leadership]
	for i in 3:
		var y := 50 + i * 30
		_text(["智力", "武力", "统帅"][i], 221, y, 36)
		var meter := Rect2(257, y - 10, x - 312, 8)
		draw_rect(meter, Color("#50321c"))
		meter = meter.grow(-1)
		meter.size.x *= values[i] / 100.0
		draw_rect(meter, [Color("#387574"), Color("#b54422"), Color("#997018")][i])
		_text(str(values[i]), x - 49, y, 32, INK, true)
	draw_texture_rect(Art.texture("gold"), Rect2(x + 8, 36, 16, 16), false)
	_text("招募费 %d" % price, x + 30, 49, 98, RED if price > game.treasury else INK)
	var after := game.treasury - price
	_text("招募后剩余 %d" % after if after >= 0 else "现有金钱 %d" % game.treasury, x, 76, 126, INK, true)
