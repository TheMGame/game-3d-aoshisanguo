extends SceneTree
## Godot --headless --path client --script res://test/shipyard_test.gd

const Shipyard := preload("res://scripts/rts/economy/shipyard.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
const FUNDS := 3000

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
	game.skirmish.merge({"map": 4 if "--yidao" in OS.get_cmdline_user_args() else 3, "tech": 1, "cities": 4, "ai": 0, "fog": false,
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
	print("Shipyard: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _place(kind: String, near: Vector2i, complete := true) -> RtsStructure:
	var region := game.maps[0]
	for radius in 90:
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


func _click(card: Control, offset := Vector2.INF) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = card.get_global_rect().get_center() if offset == Vector2.INF else card.get_global_transform() * offset
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, true)


func _resume() -> bool:
	var store := Store.new()
	store.directory = "user://shipyard_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var saved := store.write(ui, "造船厂")
	if not check(not saved.is_empty(), "Save shipyard jobs " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load shipyard jobs " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	site = game.first_building("shipyard", 0, 0)
	return check(site != null, "Restore the same shipyard")


func _preview(key: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/shipyard_" + key + ".png")


func _play() -> void:
	for kind in ["farm", "workshop", "academy", "arsenal"]:
		if not check(_place(kind, Vector2i(78, 23)) != null, kind):
			return
	site = _place("shipyard", Vector2i(74, 35))
	if not check(site != null, "Shipyard"):
		return
	var stock := game.stocks[0]
	stock.amounts.wood = 3000
	stock.amounts.iron = 3000
	game.treasury = FUNDS
	var worker := game.spawn_unit("worker", 0, 0, game._spawn_point(site))
	game.center_camera(site.position)
	ui._choose([worker] as Array[RtsUnit], false)
	await process_frame
	ui._context(game.camera().unproject_position(site.position), site.position, 0, false)
	if not check(worker.assigned == site and ui.selected_building == site, "Assign"):
		return
	for i in 400:
		game._advance_step(game.STEP_SECONDS)
		if worker.indoors:
			break
	check(worker.indoors, "Worker in yard")
	ui._refresh_text()
	await process_frame
	var panel: Control = ui.worker_hud.opening
	check(not game.navy.enqueue(site, "reed_ship"), "Dock required")
	_click(panel._orders.get_child(0))
	await process_frame
	if not check(ui.order_mode == "dock" and game.active_map == 1, "Dock command"):
		return
	var field := game.maps[1]
	var near := game.navy.shore(site, game.navy.home(), 32)
	check(near != Shipyard.NONE and not game.navy.water(near), "Coast")
	await _preview("dock")
	ui._use_mode(game.camera().unproject_position(field.cell_center(near)), false)
	if not check(site.dock_cell == near and game.active_map == 0, "Confirm dock"):
		return
	check(game.treasury == FUNDS-30 and stock.amounts.wood == 2970 and stock.amounts.iron == 2980, "Dock price")
	check(not game.navy.enqueue(site, "tower_ship"), "Tower research locked")
	ui._refresh_text()
	await process_frame
	_click(panel._orders.get_child(2))
	if not check(site.queue.size() == 1, "Build reed ship"):
		return
	game.navy.advance(site)
	check(site.queue[0].paid and stock.amounts.wood == 2860 and stock.amounts.iron == 2920, "Charge head")
	game.navy.cancel(site, 0)
	check(stock.amounts.wood == 2970 and stock.amounts.iron == 2980, "Refund")
	for item in game.research._projects:
		if item.family == 28:
			game.research._complete(item)
	check(game.navy.enqueue(site, "tower_ship"), "Unlock tower ship")
	for i in 9:
		check(game.navy.enqueue(site, "reed_ship"), "Queue")
	check(not game.navy.enqueue(site, "reed_ship"), "Queue full")
	for i in 300:
		game.navy.advance(site)
	ui._refresh_text()
	await process_frame
	await _preview("queue")
	var done: int = site.queue[0].work
	if not await _resume():
		return
	field = game.maps[1]
	check(site.dock_cell == near and is_instance_valid(site.pier) and site.queue[0].work == done, "Restore pier and work")
	for i in 1000:
		game.navy.advance(site)
		if site.queue.size() == 9:
			break
	var ship := game.units.back() as RtsUnit
	if not check(ship.kind == "tower_ship" and ship.data.hp == 600 and ship.data.berths == 23, "Launch tower ship"):
		return
	game.navy.advance(site)
	check(game.navy.berth_blocked(site) and not site.queue[0].paid, "Occupied berth")
	check(ship.travel_speed() == 5.0 + game.research.modifier(16), "Equipment speed")
	check(ship.research_defense(true) == game.research.modifier(18), "Shield")
	check(ship.research_defense(false) == game.research.modifier(19), "Armour")
	check(ship.sight_radius() == 10 + game.research.modifier(20), "Sight")
	ui._switch(1)
	game.center_camera(Vector3(clampf(ship.position.x, 22, 106), 0, ship.position.z))
	var start := field.world_to_cell(ship.position)
	var exit := Vector3.INF
	for link: Dictionary in game.passages.links:
		if link.from == 0 and link.to == 1:
			exit = link.exit
	var archer := game.spawn_unit("archer", 0, 1, exit)
	ui._choose([archer] as Array[RtsUnit], false)
	await process_frame
	ui._context(game.camera().unproject_position(ship.position + Vector3.UP), ship.position, 1, false)
	for i in 1200:
		game._advance_step(game.STEP_SECONDS)
		if archer.aboard == ship:
			break
	if not check(archer.aboard == ship and not archer.visible, "Board archer"):
		return
	ui._refresh_text()
	await process_frame
	await _preview("ship")
	var destination := Shipyard.NONE
	for y in range(-6, 7):
		for x in range(-6, 7):
			var goal := start + Vector2i(x,y)
			if start.distance_to(goal) >= 5 and start.distance_to(goal) <= 7 and not game.navy.route(start, goal).is_empty():
				destination = goal
				break
		if destination != Shipyard.NONE:
			break
	check(destination != Shipyard.NONE and destination != start, "Waterway")
	check(game.command(ship, RtsOrder.new(RtsOrder.Kind.MOVE, 1, field.cell_center(destination))), "Move")
	game._advance_step(game.STEP_SECONDS)
	if not await _resume():
		return
	field = game.maps[1]
	archer = game.units.back()
	ship = archer.aboard
	if not check(ship != null and ship.passengers == [archer], "Restore passenger"):
		return
	var wet := true
	for i in 400:
		game._advance_step(game.STEP_SECONDS)
		wet = wet and game.navy.water(field.world_to_cell(ship.position))
		if ship.orders.is_empty():
			break
	check(wet and field.world_to_cell(ship.position) == destination, "Water only")
	check(not game.navy.berth_blocked(site) and site.queue[0].paid, "Production resumes after departure")
	var enemy := game.spawn_unit("reed_ship", 1, 1, field.cell_center(start))
	check(game.command(ship, RtsOrder.new(RtsOrder.Kind.ATTACK, 1, enemy.position, enemy)), "Attack")
	for i in 120:
		game._advance_step(game.STEP_SECONDS)
		if enemy.health < enemy.data.hp:
			break
	check(enemy.health < enemy.data.hp, "Arrow hits enemy")
	game.combat._hit(enemy, 1000)
	game.command(ship, RtsOrder.new(RtsOrder.Kind.MOVE, 1, field.cell_center(start)))
	for i in 300:
		game._advance_step(game.STEP_SECONDS)
		if ship.orders.is_empty():
			break
	ui._switch(1)
	ui._choose([ship] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	_click(ui.worker_hud.opening._orders.get_child(2))
	check(archer.aboard == null and archer.visible and field.is_open(field.world_to_cell(archer.position)), "Disembark")
