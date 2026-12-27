extends Control
## Uses the same integer tax calculation as the simulation. Viewing the ledger never collects it.
const Art := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const INK := Color("#6f240d")
const ROWS := 11

var controller: Control
var game: RtsMatch
var entries: Array[Dictionary] = []
var first := 0
var _town: Texture2D
var _village: Texture2D
var _rate: Texture2D
var _coin: Texture2D


func configure(ui: Control, panel: Control) -> void:
	controller = ui
	game = ui.match_game
	size = Vector2(416, 384)
	_town = panel.art("stat_house")
	_village = panel.art("stat_village_residents")
	_rate = panel.art("stat_village_rate")
	_coin = panel.art("stat_gold")
	Art.hit(self, Rect2(18, 346, 36, 34), _page.bind(-1))
	Art.hit(self, Rect2(362, 346, 36, 34), _page.bind(1))
	Art.link(self, "返回", 208, 365, hide)
	hide()


func toggle() -> void:
	if visible:
		hide()
		return
	first = 0
	refresh()
	show()


func _page(direction: int) -> void:
	first = clampi(first + ROWS * direction, 0, maxi(0, entries.size() - ROWS))
	queue_redraw()


func refresh() -> void:
	entries = game.tax_ledger()
	first = mini(first, maxi(0, entries.size() - ROWS))
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed:
		return
	accept_event()
	if event.button_index == MOUSE_BUTTON_RIGHT:
		hide()
	var index := floori((event.position.y - 100.0) / 22.0) + first
	if event.button_index == MOUSE_BUTTON_LEFT and index >= first and index < mini(entries.size(), first + ROWS):
		var item: RtsStructure = entries[index].item
		hide()
		controller._switch(item.map_index)
		controller._choose([] as Array[RtsUnit], false)
		controller.selected_building = item
		game.center_camera(item.position)


func _draw() -> void:
	draw_texture_rect(preload("res://ui/assets/opening/ledger.png"), Rect2(0, 0, 416, 384), false)
	var font := get_theme_default_font()
	draw_string(Look.heading_font(0.25), Vector2(0, 72), "税收清单", HORIZONTAL_ALIGNMENT_CENTER, 416, 20, INK)
	draw_texture_rect(preload("res://ui/assets/worker/residents.png"), Rect2(257, 77, 18, 18), false)
	draw_texture_rect(_rate, Rect2(313, 77, 18, 18), false)
	draw_texture_rect(_coin, Rect2(349, 77, 18, 18), false)
	for i in range(first, mini(first + ROWS, entries.size())):
		var row := entries[i]
		var y := 100 + (i - first) * 22
		if Rect2(28, y, 360, 22).has_point(get_local_mouse_position()):
			draw_rect(Rect2(28, y, 360, 22), Color(0.6, 0.27, 0.1, 0.14))
		draw_texture_rect(_town if entries[i].item.kind == "office" else _village, Rect2(42, y, 20, 20), false)
		draw_string(font, Vector2(68, y + 15), row.name, HORIZONTAL_ALIGNMENT_LEFT, 170, 13, INK)
		for j in 3:
			var text := str([row.population, row.rate, row.amount][j])
			draw_string(font, Vector2([237, 295, 331][j], y + 15), text, HORIZONTAL_ALIGNMENT_CENTER, 53, 13, INK)
