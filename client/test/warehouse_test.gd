extends SceneTree
## Godot --headless --path client --script res://test/warehouse_test.gd

const Warehouse := preload("res://scripts/rts/economy/warehouse_transport.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
const State := preload("res://scripts/rts/save/unit_state.gd")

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


func _settings() -> Dictionary:
	return {"tech": 2, "map": 2, "cities": 2, "ai": 0, "fog": false,
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}


func _run() -> void:
	root.size = Vector2i(1440, 810)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge(_settings(), true)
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
	print("%s: %d/%d checks passed" % [get_script().resource_path.get_file(), checks - failures, checks])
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


func _click(card: Control) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = card.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, true)


func _preview(key: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/warehouse_" + key + ".png")


func _until(worker: RtsUnit, loaded: bool) -> void:
	for i in 160:
		if worker.orders.is_empty() or (worker.cargo_material > 0) == loaded:
			return
		game._advance_step(game.STEP_SECONDS)


func _reload() -> bool:
	var store := Store.new()
	store.directory = "user://warehouse_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var saved := store.write(ui, "仓库运输")
	if not check(not saved.is_empty(), "Write transport save " + store.error):
		return false
	# Keep only one live world on machines with limited memory.
	ui.queue_free()
	await process_frame
	await process_frame
	ui = Control.new()
	root.add_child(ui)
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Read transport save " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	game.auto_economy = false
	_freeze()
	site = game.first_building("warehouse", 0, 0)
	return true


func _play() -> void:
	# Set the transport fixture's inventory after the opening military ration debit.
	game._advance_step(game.STEP_SECONDS)
	site = _place("warehouse", Vector2i(96, 20))
	if not check(site != null, "Warehouse"):
		return
	var region := game.maps[0]
	var origin := game.units[0].position
	var access := region.reachable_contact(site.occupied, origin, [], site.areas)
	var route := region.route(origin, access)
	if not check(route.size() >= 6, "Open road"):
		return
	var w := game.spawn_unit("worker", 0, 0, region.cell_center(access))
	var cart := game.spawn_unit("supply_cart", 0, 0, region.cell_center(route[-6]))
	cart.cargo_food = cart.supply_limit() - 7
	cart.cargo_wine = cart.supply_limit() - 3
	var stock := game.stocks[0]
	stock.amounts.food = 150
	stock.amounts.wine = 140
	game.center_camera(w.position)
	ui._choose([w] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	var panel = ui.worker_hud.transport
	_click(ui.worker_hud.commands.get_node("haul"))
	await process_frame
	if not check(panel.visible, "Open manifest"):
		return
	for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		for offset in [70, 87]:
			var event := InputEventMouseButton.new()
			event.position = panel.get_global_transform() * (panel._slot(4) + Vector2(offset, 8))
			event.global_position = event.position
			event.button_index = button
			event.pressed = true
			root.push_input(event, true)
			event.pressed = false
			root.push_input(event, true)
			check(panel.draft[4] == (0 if offset == 87 else (100 if button == MOUSE_BUTTON_LEFT else 1)), "Adjust quantity")
	await _preview("cargo")
	_click(panel.get_node("once"))
	check(ui.order_mode == "haul", "Click once")
	ui._switch(1)
	ui._refresh_text()
	ui._switch(0)
	check(ui.order_mode == "haul" and panel.worker == w, "Keep order across views")
	check(not Warehouse.dispatch(game, w, site, cart, [100,0,0,0,0,0], false), "Reject grain to cart")
	check(not Warehouse.dispatch(game, w, site, site, [0,0,1,0,0,0], false), "Same stock")
	game.center_camera(cart.position)
	await process_frame
	ui._use_mode(game.camera().unproject_position(cart.position), false)
	if not check(not w.orders.is_empty(), "Choose cart"):
		return
	check(stock.count("food") == 150, "No prepayment")
	_until(w, true)
	if not check(w.cargo_material == 7 and stock.count("food") == 143, "Load deficit"):
		return
	var refs := [site, cart]
	var row := State.capture(w, func(node): return refs.find(node))
	check(State.valid(row, game.maps.size()), "Valid manifest")
	var invalid := row.duplicate(true)
	invalid.orders[0].remaining[0] = -1
	check(not State.valid(invalid, game.maps.size()), "Reject corrupt save")
	var worker_id := game.units.find(w)
	var cart_id := game.units.find(cart)
	if not await _reload():
		return
	w = game.units[worker_id]
	cart = game.units[cart_id]
	stock = game.stocks[0]
	if not check(not w.orders.is_empty() and w.cargo_material == 7 and cart.cargo_wine == cart.supply_limit() - 3, "Restore loaded worker and cart"):
		return
	check(w.orders[0].recipient == cart and w.orders[0].pickup == site, "Restore both endpoints")
	_until(w, false)
	check(cart.cargo_food == cart.supply_limit() and stock.count("food") == 143, "Unload once")
	_until(w, true)
	_until(w, false)
	check(cart.cargo_wine == cart.supply_limit() and w.orders.is_empty() and stock.count("wine") == 137, "Finish wine")
	RtsMatch.Siege.deploy(game, cart)
	check(cart.deployed, "Deploy camp")
	ui._choose([w] as Array[RtsUnit], false)
	game.center_camera(site.position)
	await process_frame
	var screen := game.camera().unproject_position(site.position + Vector3.UP * 3.0)
	var point := game.ground_point(screen)
	check(ui._work_at(screen, point) == site, "Hover depot")
	ui._context(screen, point, 0, false)
	if not check(ui.order_mode == "manifest", "Right-click depot"):
		return
	ui.worker_hud.transport.draft[4] = 2
	_click(ui.worker_hud.transport.get_node("repeat"))
	game.center_camera(cart.position)
	await process_frame
	ui._use_mode(game.camera().unproject_position(cart.position), false)
	if not check(not w.orders.is_empty() and w.orders[0].option == "repeat", "Continuous"):
		return
	cart.cargo_food -= 4
	for i in 2:
		_until(w, true)
		_until(w, false)
	check(not w.orders.is_empty() and stock.count("food") == 139 and cart.cargo_food == cart.supply_limit(), "Repeat")
	cart.cargo_food -= 2
	_until(w, true)
	cart.cargo_food += 1
	for i in 160:
		if w.cargo_material == 1:
			break
		game._advance_step(game.STEP_SECONDS)
	check(w.cargo_material == 1 and cart.cargo_food == cart.supply_limit(), "Partial unload")
	cart.side = 1
	game._advance_step(game.STEP_SECONDS)
	check(w.orders.is_empty() and w.cargo_material == 1, "Retain cargo on ownership change")
	w.discard_load()
	cart.side = 0
	stock.amounts.wine = 0
	cart.cargo_wine -= 1
	check(Warehouse.dispatch(game, w, site, cart, [0,0,0,0,0,1], true), "Accept delayed order")
	for step in 160:
		if w.intent == "等待装货":
			break
		game._advance_step(game.STEP_SECONDS)
	check(w.intent == "等待装货" and stock.count("wine") == 0, "Wait for goods")
	stock.add("wine", 1)
	_until(w, true)
	check(w.cargo_material == 1 and stock.count("wine") == 0, "Resume after restock")
	w.clear_orders()
	check(w.cargo_material == 1, "Stopping does not refund or discard")
	w.discard_load()
	var court := game.first_building("office", 2, -1)
	var post := game._gate_posts[2]
	var soldier := game.spawn_unit("swordsman", 0, 2, post.approach)
	check(game.command(soldier, RtsOrder.new(RtsOrder.Kind.ATTACK, 2, court.position, court)), "Claim neutral court")
	for step in 180:
		game._advance_step(game.STEP_SECONDS)
		if not post.wall.is_exterior(soldier.position) and not soldier.orders.is_empty() and not soldier.orders[0].passing_gate:
			break
	check(not post.wall.is_exterior(soldier.position), "Neutral gate opens for occupation")
	soldier.position = game._spawn_point(court)
	soldier.reset_path()
	for step in 420:
		game._advance_step(game.STEP_SECONDS)
		if court.side == 0:
			break
	if not check(game.owns_city(2) and post.gate.side == 0 and not game.finished, "Neutral city joins without victory " + str([court.side, court.capture, post.gate.side, game.finished, soldier.intent, soldier.position, court.position, soldier.orders.size()])):
		return
	var other := game.spawn_structure("warehouse", 0, 2, game.maps[2].cell_center(Vector2i(96, 20)))
	stock.amounts.wood = 80
	var before := game.stocks[2].count("wood")
	if not check(Warehouse.dispatch(game, w, site, other, [0,0,8,0,0,0], false), "Cross-city order"):
		return
	_until(w, true)
	if not check(w.cargo_material == 8 and stock.count("wood") == 72, "Cross-city pickup"):
		return
	var order := w.orders[0]
	game._advance_step(game.STEP_SECONDS)
	check(not order.travel_link.is_empty(), "Gate route set")
	game._cross_gate(w, order, 1, game._gate_posts[2].outside)
	game._advance_step(game.STEP_SECONDS)
	check(w.map_index == 2 and w.cargo_material == 8, "Field to city")
	w.position = game._spawn_point(other)
	w.reset_path()
	_until(w, false)
	check(game.stocks[2].count("wood") == before + 8 and w.orders.is_empty(), "Other city credited")
