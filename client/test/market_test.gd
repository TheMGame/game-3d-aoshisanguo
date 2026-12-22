extends SceneTree
## Godot --headless --path client --script res://test/market_test.gd

const Market := preload("res://scripts/rts/economy/market.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")

var ui: Control
var game: Opening
var site: RtsStructure
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _freeze() -> void:
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)


func _run() -> void:
	root.size = Vector2i(1440, 810)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"tech": 2, "map": 2, "cities": 4, "ai": 0, "fog": false,
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	_freeze()
	await process_frame
	await _play()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Market: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _place(kind: String, near: Vector2i, complete := true) -> RtsStructure:
	var region := game.maps[0]
	for radius in 36:
		for z in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var cell := near + Vector2i(x, z)
				if maxi(absi(x), absi(z)) != radius or not region.playable_cells.has_point(cell):
					continue
				var point := region.cell_center(cell)
				var plan := game.placement_info(kind, 0, point)
				if plan.site_available and plan.exits.is_empty():
					return game.spawn_structure(kind, 0, 0, point, complete)
	return null


func _button(label: String) -> Button:
	for button: Button in ui._command_row.get_children():
		if button.tooltip_text.begins_with(label):
			return button
	return null


func _click(card: Control) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = card.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, true)


func _resume() -> bool:
	var store := Store.new()
	store.directory = "user://market_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var saved := store.write(ui, "市场交易")
	if not check(not saved.is_empty(), "Save production orders " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load production orders " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	site = game.first_building("market", 0, 0)
	return check(site != null, "Restore the same market")



func _change(i: int, plus: bool) -> void:
	var panel = ui.worker_hud.opening.market
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = panel.get_global_transform_with_canvas() * (panel._slot(i) + Vector2(53 if plus else 66, 8))
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, true)


func _preview(key: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/market_" + key + ".png")


func _play() -> void:
	for entry in [["farm", Vector2i(75, 38)], ["workshop", Vector2i(78, 22)], ["market", Vector2i(96, 20)]]:
		site = _place(entry[0], entry[1])
		if not check(site != null, "Place " + str(entry[0])):
			return
	ui._choose([] as Array[RtsUnit], false)
	ui.selected_building = site
	game.center_camera(site.position)
	game.treasury = 3000
	ui._refresh_text()
	await process_frame
	var panel = ui.worker_hud.opening.market
	var visit = game._visits[site]
	var exchange = game.exchange
	check(exchange.prices == [52, 45, 48, 90, 67, 60], "Initial prices")
	if not check(panel.is_visible_in_tree() and _button("买入") != null and _button("卖出") != null, "Market commands"):
		return
	_click(_button("买入"))
	await process_frame
	for i in 6:
		_change(i, true)
	_change(1, false)
	for i in 4:
		_change(2, true)
	check(panel.draft == [100, 0, 500, 100, 100, 100], "Six cells, plus and minus")
	await _preview("buy")
	if not check(_button("确定") != null, "Confirm action"):
		return
	_click(_button("确定"))
	await process_frame
	check(visit.buy == [100, 0, 500, 100, 100, 100] and game.treasury == 3000, "Pending order before arrival")
	_click(_button("卖出"))
	await process_frame
	_change(3, true)
	_click(_button("取消"))
	await process_frame
	check(visit.sell == Market.EMPTY, "Discard edit")
	var stock := game.stocks[0]
	var wood := stock.count("wood")
	check(not visit.visible and exchange.days_to_dispatch(game) == 7, "Wait for second week")
	game.elapsed = (game.Market.WEEK - 1) * game.STEP_SECONDS
	for i in 500:
		game._advance_step(game.STEP_SECONDS)
		if visit.present():
			break
	check(visit.present() and visit.buy == Market.EMPTY, "Visitor fills pending order")
	check(stock.count("wood") == wood + 500 and game.treasury == 1982, "Debit at quoted prices")
	check(exchange.prices[2] == 49, "500 wood raises sale price by one")
	ui._refresh_text()
	await _preview("visit")
	_click(_button("卖出"))
	await process_frame
	for i in 5:
		_change(2, true)
	_click(_button("确定"))
	await process_frame
	check(game.treasury == 2227 and exchange.prices[2] == 48 and stock.count("wood") == wood, "Sell at changed price")
	game.treasury = 199
	exchange.submit(game, site, true, [0, 0, 500, 0, 0, 0])
	check(game.treasury == 7 and visit.buy[2] == 300 and exchange.prices[2] == 48, "Partial fill")
	exchange.submit(game, site, false, [0, 0, 500, 0, 0, 0])
	check(visit.sell[2] == 500 and game.treasury == 7, "Unfilled buy blocks sale")
	check(not exchange.submit(game, site, false, [0, 0, 99, 0, 0, 0]), "Reject odd lots")
	check(not exchange.submit(game, site, true, [0, 0, 9100, 0, 0, 0]), "Reject out of range")
	game.paused = true
	check(not exchange.submit(game, site, false, Market.EMPTY), "Pause")
	game.paused = false
	stock.amounts.iron = 50000
	for i in 6:
		exchange.submit(game, site, false, [0, 0, 0, 9000, 0, 0])
	check(exchange.prices[3] == 60 and visit.sell[3] == 4000, "Floor and partial sale")
	check(exchange.submit(game, site, false, Market.EMPTY) and visit.sell == Market.EMPTY, "Cancel unfilled sale")
	game.treasury = 1000000
	for i in 7:
		exchange.submit(game, site, true, [0, 0, 0, 9000, 0, 0])
	check(exchange.prices[3] == 120, "Ceiling")
	stock.amounts.wine = 65500
	exchange.submit(game, site, true, [0, 0, 0, 0, 0, 100])
	check(stock.count("wine") == 65535, "Stock stays within 16-bit limit")
	game.treasury = 0
	exchange.submit(game, site, true, [0, 0, 900, 0, 0, 0])
	var state := Snapshot.new().capture(ui)
	check(Snapshot.valid(state), "Valid save")
	state.prices[3] = 121
	check(not Snapshot.valid(state) and exchange.prices[3] == 120, "Reject forged prices")
	state.prices[3] = 120
	state.structures[game.structures.find(site)].visit.buy[0] = -100
	check(not Snapshot.valid(state) and visit.buy[0] == 0, "Reject forged orders")
	var ticks: int = visit.ticks
	if not await _resume():
		return
	visit = game._visits[site]
	check(visit.present() and visit.buy[2] == 900 and visit.ticks == ticks and game.exchange.prices[3] == 120, "Restore visitor, orders and prices")
	for i in 4500:
		visit.step(game.STEP_SECONDS)
	check(not visit.present() and not visit.visible, "Departure")
	game.treasury = 2000
	game._advance_step(game.STEP_SECONDS)
	check(visit.buy[2] == 900 and game.treasury == 2000, "No fill during absence")
	game.elapsed = (game.Market.MONTH + game.Market.WEEK - 1) * game.STEP_SECONDS
	game._advance_step(game.STEP_SECONDS)
	for i in 500:
		visit.step(game.STEP_SECONDS)
		if visit.present():
			break
	game._advance_step(game.STEP_SECONDS)
	check(visit.present() and visit.buy[2] == 0 and game.treasury == 1136, "Fill on next visit")

	var second := _place("market", Vector2i(58, 40))
	if not check(second != null, "Second market"):
		return
	game.exchange.dispatch(game, game.Market.WEEK)
	check(not game._visits[second].visible, "One caravan per city")
	var soldier := game.spawn_unit("archer", 0, 0, visit.location() + Vector3.RIGHT * 4)
	var before := game.morale
	visit.health = 1
	check(game.command(soldier, RtsOrder.new(RtsOrder.Kind.ATTACK, 0, visit.location(), visit)), "Target merchant explicitly")
	for i in 250:
		game._advance_step(game.STEP_SECONDS)
		if not visit.visible:
			break
	check(not visit.visible and game.morale == before - floori(before / 3.0), "Attack reduces morale once")
	game.exchange.dispatch(game, game.Market.WEEK + game.Market.MONTH * 2)
	check(not visit.visible and game.exchange.days_to_dispatch(game) == 112, "Avoid city after attack")
	game.exchange.dispatch(game, game.Market.WEEK + game.Market.MONTH * 5)
	check(visit.visible and not game._visits[second].visible, "Resume after 100 days")
