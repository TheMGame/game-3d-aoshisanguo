extends Control
const Events := preload("res://scripts/rts/economy/temple_disasters.gd")
const Art := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const INK := Color("#6f240d")

var game: RtsMatch
var city := -1
var selected := -1
var rows: Array[Button] = []
var confirm: Button
var cancel: Button


func configure(owner_game: RtsMatch) -> void:
	game = owner_game
	size = Vector2(416, 384)
	for index in Events.NAMES.size():
		rows.append(Art.hit(self, Rect2(40, 96 + index * 23, 336, 23), _choose.bind(index)))
	confirm = Art.hit(self, Rect2(142, 298, 60, 32), _confirm)
	cancel = Art.hit(self, Rect2(214, 298, 60, 32), hide)
	confirm.tooltip_text = "按现有谷物和金钱赈济，每次灾害限一次"
	cancel.tooltip_text = "取消"
	Art.link(self, "返回", 208, 365, hide)
	hide()


func toggle() -> void:
	if visible:
		hide()
		return
	city = game.local_city()
	selected = -1
	show()
	refresh()


func _choose(index: int) -> void:
	selected = index
	refresh()


func _confirm() -> void:
	if city == game.local_city() and selected >= 0:
		if not Events.contribute(game, city, selected):
			game.notice.emit("无法赈济，请检查本城谷物和金钱。")
	refresh()


func refresh() -> void:
	if city != game.local_city() or not game.owns_city(city):
		hide()
		return
	var active: Dictionary = game.temples.disasters.get(city, {})
	if not active.has(selected):
		selected = -1
	for i in rows.size():
		rows[i].visible = active.has(i)
		if rows[i].visible and selected < 0:
			selected = i
	confirm.visible = selected >= 0 and Events.quote(game, city, selected)[2] == 0
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		hide()
		accept_event()


func _draw() -> void:
	draw_texture_rect(preload("res://ui/assets/opening/ledger.png"), Rect2(0, 0, 416, 384), false)
	var font := get_theme_default_font()
	draw_string(Look.heading_font(0.25), Vector2(0, 67), "%s　灾情与赈济" % game.config.maps[city].label, HORIZONTAL_ALIGNMENT_CENTER, 416, 20, INK)
	draw_string(font, Vector2(47, 90), "灾情　　 剩余　　 谷物　　 金钱　　 减免", HORIZONTAL_ALIGNMENT_LEFT, 330, 13, INK)
	var active: Dictionary = game.temples.disasters.get(city, {})
	if active.is_empty():
		draw_string(font, Vector2(0, 182), "本城无灾情", HORIZONTAL_ALIGNMENT_CENTER, 416, 16, INK)
	for i in active:
		var y: int = 96 + i * 23
		if selected == i:
			draw_rect(Rect2(40, y, 336, 23), Color(0.6, 0.27, 0.1, 0.16))
		var row := Events.quote(game, city, i)
		draw_texture_rect(preload("res://ui/assets/market/grain.png"), Rect2(166, y + 3, 16, 16), false)
		draw_texture_rect(preload("res://ui/assets/relief/coin.png"), Rect2(232, y + 3, 16, 16), false)
		var values := [Events.NAMES[i], "%d日" % active[i], row[0], row[1], "%d%%" % row[2] if row[2] else "未赈济"]
		for k in values.size():
			draw_string(font, Vector2([47, 108, 184, 250, 306][k], y + 16), str(values[k]), HORIZONTAL_ALIGNMENT_LEFT, 62, 13, INK)
	if confirm.visible:
		draw_texture_rect(preload("res://ui/assets/relief/confirm.png"), Rect2(162, 306, 21, 16), false)
		draw_string(font, Vector2(0, 294), "物资不足时按实际支付比例减免，限一次", HORIZONTAL_ALIGNMENT_CENTER, 416, 13, INK)
	draw_texture_rect(preload("res://ui/assets/relief/cancel.png"), Rect2(234, 306, 21, 16), false)
