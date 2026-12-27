extends Control
## Worker manifest. The draft is UI-only until a valid destination is picked.
const Art := preload("res://ui/rts/worker_art.gd")
const IconBadge := preload("res://ui/rts/icon_badge.gd")
const Market := preload("res://scripts/rts/economy/market.gd")
const INK := Color("#651e0f")
var worker: RtsUnit
var depot: RtsStructure
var draft: Array
var continuous := false
var controller: Control
var icons := {}


func configure(ui: Control) -> void:
	controller = ui
	position = Vector2(170, 25)
	size = Vector2(340, 128)
	for key in Market.GOODS + ["plus", "minus"]:
		icons[key] = load("res://ui/assets/market/%s.png" % key)
	var once := Art.icon_button(self, "once", preload("res://ui/assets/logistics/once.png"),
			Vector2.ZERO, Vector2(35, 35), _target.bind(false), "运输", true)
	var repeat := Art.icon_button(self, "repeat", preload("res://ui/assets/logistics/repeat.png"),
			Vector2.ZERO, Vector2(35, 35), _target.bind(true), "持续运输", true)
	var cancel := Art.icon_button(self, "cancel", preload("res://ui/assets/market/cancel.png"),
			Vector2.ZERO, Vector2(35, 35), ui._set_mode.bind(""), "取消", true)
	for entry: Array in [[once, "T", "运输"], [repeat, "G", "持续"], [cancel, "Esc", "取消"]]:
		IconBadge.decorate(entry[0], entry[1], entry[2], Rect2(0, 35, 35, 11), 9, false)
	hide()


func sync(mode: String, commands: Vector2) -> void:
	visible = mode in ["manifest", "haul"] and is_instance_valid(worker) and is_instance_valid(depot)
	if not visible:
		return
	$once.position = commands - position
	$repeat.position = $once.position + Vector2(37, 0)
	$cancel.position = $once.position + Vector2(37, 111)
	queue_redraw()


func _target(repeating: bool) -> void:
	continuous = repeating
	controller._set_mode("haul")
	controller._announce("可切换地图，左键选择其他城市的仓库、辎重车或行营，右键取消。")


func _slot(i: int) -> Vector2:
	return Vector2(4 + (i % 3) * 107, 50 + floori(i / 3.0) * 24)


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	for i in 6:
		var offset: Vector2 = event.position - _slot(i)
		if Rect2(63, 0, 36, 20).has_point(offset):
			var step := 100 if event.button_index == MOUSE_BUTTON_LEFT else 1
			draft[i] = clampi(draft[i] + (step if offset.x < 81 else -step), 0, 1100)
			accept_event()
			queue_redraw()
			return


func _text(value: String, point: Vector2, width := 275) -> void:
	draw_string(get_theme_default_font(), point, value, HORIZONTAL_ALIGNMENT_LEFT, width, 12, INK)


func _draw() -> void:
	if not is_instance_valid(depot):
		return
	var targeting: bool = controller.order_mode == "haul"
	draw_texture_rect(preload("res://ui/assets/logistics/target.png") if targeting else preload("res://ui/assets/logistics/title.png"),
			Rect2(4, 0, 40, 40), false)
	_text(("持续运输" if continuous else "运输") if targeting else "选定物资", Vector2(52, 15))
	_text("请选择目的仓库、行营或辎重车" if targeting else "左键增减 100，右键增减 1", Vector2(52, 35))
	for i in 6:
		var p := _slot(i)
		draw_texture_rect(icons[Market.GOODS[i]], Rect2(p, Vector2(15, 15)), false)
		_text(str(draft[i]), p + Vector2(21, 13), 40)
		draw_texture_rect(icons.plus, Rect2(p + Vector2(65, 2), Vector2(13, 13)), false)
		draw_texture_rect(icons.minus, Rect2(p + Vector2(83, 2), Vector2(13, 13)), false)
	_text("不选物资时，自动补足行营或辎重车的食物和酒。", Vector2(4, 115), 336)


func _get_tooltip(at: Vector2) -> String:
	if is_instance_valid(depot):
		for i in 6:
			if Rect2(_slot(i), Vector2(100, 22)).has_point(at):
				return "%s　库存 %d" % [Market.NAMES[i], controller.match_game.stocks[depot.map_index].count(Market.GOODS[i])]
	return ""
