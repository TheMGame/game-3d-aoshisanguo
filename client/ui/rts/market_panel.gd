extends Control
## Original 5B8F9E grid: three columns at 80 px and two rows at 20 px.
const Market := preload("res://scripts/rts/economy/market.gd")
const Visit := preload("res://scripts/rts/map/merchant_visit.gd")
const INK := Color("#651e0f")
const DARK := Color("#41200b")
enum { OVERVIEW, BUY, SELL }
var mode := OVERVIEW
var site: RtsStructure
var visit: Visit
var selected := 0
var draft := []
var baseline := []
var controller: Control
var game
var icons := {}


func configure(ui: Control) -> void:
	controller = ui
	game = ui.match_game
	position = Vector2(260, 25)
	size = Vector2(322, 130)
	mouse_filter = MOUSE_FILTER_STOP
	for key in Market.GOODS + ["visitor", "buying", "selling", "price", "total", "plus", "minus"]:
		icons[key] = load("res://ui/assets/market/%s.png" % key)
	hide()


func sync(building: RtsStructure) -> void:
	if site != building:
		mode = OVERVIEW
		site = building
		visit = game._visits.get(site) if site != null else null
	visible = is_instance_valid(visit) and site != null
	if not visible:
		return
	if mode != OVERVIEW:
		# Never resubmit the filled part of a standing order while editing.
		var pending: Array = visit.buy if mode == BUY else visit.sell
		for i in Market.GOODS.size():
			draft[i] = maxi(0, draft[i] - baseline[i] + pending[i])
		baseline = pending.duplicate()
	queue_redraw()


func open(buying: bool) -> void:
	if not visible or game.paused or game.finished:
		return
	mode = BUY if buying else SELL
	selected = 0
	baseline = (visit.buy if buying else visit.sell).duplicate()
	draft = baseline.duplicate()
	controller._refresh_text()


func finish(confirm: bool) -> void:
	if not visible or mode == OVERVIEW or game.paused or game.finished:
		return
	sync(site)
	if confirm and not game.exchange.submit(game, site, mode == BUY, draft):
		return
	mode = OVERVIEW
	controller._refresh_text()


func adjust(i: int, lots: int) -> void:
	if mode == OVERVIEW or game.paused or game.finished:
		return
	selected = i
	draft[i] = clampi(draft[i] + lots * Market.LOT, 0, Market.LIMIT)
	queue_redraw()


func _slot(i: int) -> Vector2:
	return Vector2(3 + (i % 3) * 80, 63 + floori(i / 3.0) * 20)


func _gui_input(event: InputEvent) -> void:
	if mode == OVERVIEW or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		finish(false)
		accept_event()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	for i in 6:
		var offset: Vector2 = event.position - _slot(i)
		if Rect2(0, 0, 76, 20).has_point(offset):
			adjust(i, -1 if offset.x >= 60 else (1 if offset.x >= 47 else 0))
			accept_event()
			return


func _get_tooltip(at: Vector2) -> String:
	if mode != OVERVIEW and is_instance_valid(site):
		for i in 6:
			if Rect2(_slot(i), Vector2(76, 20)).has_point(at):
				return "%s　库存 %d　每百份 %d 金钱\n点击加减 100，最多 9000。" % [Market.NAMES[i],
						game.stocks[site.map_index].count(Market.GOODS[i]), game.exchange.quote(i, mode == BUY)]
	return ""


func _text(value: String, x: int, y: int, width := 100, color := INK) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, width, 12, color)


func _sum(a: int, b: int) -> int:
	return a + b


func _draw() -> void:
	if not is_instance_valid(visit) or not is_instance_valid(site):
		return
	var status: String = ["商队进场", "商队驻留", "商队离场", "等待商队"][visit.phase]
	if visit.phase == Visit.Phase.AWAY:
		status = "%d 日后派商队" % game.exchange.days_to_dispatch(game, site.map_index)
	if mode == OVERVIEW:
		if visit.present():
			draw_texture_rect(icons.visitor, Rect2(3, 3, 40, 40), false)
		_text(status, 49, 18, 105)
		_text("金钱 %d" % game.treasury, 160, 18, 130)
		_text("每百份买价 / 卖价", 49, 37, 164)
		for i in 6:
			var point := _slot(i) + Vector2(0, -11)
			draw_texture_rect(icons[Market.GOODS[i]], Rect2(point, Vector2(15, 15)), false)
			_text("%d/%d" % [game.exchange.quote(i, true), game.exchange.quote(i, false)], int(point.x)+18, int(point.y)+13, 62)
		if visit.buy != Market.EMPTY or visit.sell != Market.EMPTY:
			_text("待买入 %d　待卖出 %d" % [visit.buy.reduce(_sum, 0), visit.sell.reduce(_sum, 0)], 3, 117, 290)
		else:
			_text("点击右侧买入或卖出，商队到场后成交", 3, 117, 280)
		return
	var buying := mode == BUY
	draw_texture_rect(icons.buying if buying else icons.selling, Rect2(3, 3, 40, 40), false)
	var total := 0
	for i in 6:
		var p := _slot(i)
		var price: int = game.exchange.quote(i, buying)
		total += floori(price * draft[i] / 100.0)
		if i == selected:
			draw_rect(Rect2(p - Vector2(1, 1), Vector2(76, 19)), Color("#facb6088"))
			draw_rect(Rect2(p - Vector2(1, 1), Vector2(76, 19)), INK, false)
		draw_texture_rect(icons[Market.GOODS[i]], Rect2(p + Vector2(0, 1), Vector2(15, 15)), false)
		_text(str(draft[i]), int(p.x)+16, int(p.y)+13, 32, DARK)
		draw_texture_rect(icons.plus, Rect2(p + Vector2(47, 2), Vector2(13, 13)), false)
		draw_texture_rect(icons.minus, Rect2(p + Vector2(60, 2), Vector2(13, 13)), false)
	_text("百份", 47, 15)
	_text("合计", 107, 15)
	draw_texture_rect(icons.price, Rect2(46, 23, 16, 11), false)
	draw_texture_rect(icons.total, Rect2(106, 23, 19, 15), false)
	_text(str(game.exchange.quote(selected, buying)), 64, 35, 41)
	_text(str(total), 128, 35, 60)
	_text(status, 192, 15)
	_text("金钱 %d" % game.treasury, 192, 35, 125)
	_text("%s%s　库存 %d" % ["买入" if buying else "卖出", Market.NAMES[selected],
			game.stocks[site.map_index].count(Market.GOODS[selected])], 3, 55, 245)
	var warning: bool = buying and total > game.treasury
	if not buying:
		for i in 6:
			if draft[i] > game.stocks[site.map_index].count(Market.GOODS[i]):
				warning = true
				break
	if warning:
		_text("金钱或库存不足，可分批成交", 3, 121, 270, Color("#a42413"))
	else:
		_text("确认登记订单，右键取消本次修改", 3, 121, 263)
