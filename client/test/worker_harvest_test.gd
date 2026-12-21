extends SceneTree
## Exercise the same context orders and time-based loop as a skirmish player.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
var game: Opening
var ui: Control
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func until(condition: Callable, seconds := 90) -> bool:
	for i in seconds * 10:
		if condition.call():
			return true
		game.advance(0.1)
	return condition.call()


func gather(worker: RtsUnit, source: WoodSource) -> void:
	game.maps[worker.map_index].reveal(source.position, 8)
	game.center_camera(source.position)
	ui._choose([worker] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	var point := source.position + Vector3.UP
	if source.mine != null:
		point = source.mine.to_global(Vector3(0, 0.18, 2.5))
	var screen := game.camera().unproject_position(point)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.position = screen
		event.global_position = screen
		event.pressed = pressed
		root.push_input(event, true)
	check(not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.GATHER
			and worker.orders[0].target == source, "Right click " + source.resource_kind)


func _run() -> void:
	root.size = Vector2i(1200, 900)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate()
	setup.preferences = "user://harvest-play-tests.cfg"
	root.add_child(setup)
	setup.lobby.select_map(2)
	setup.lobby._select_terrain("--terrain-3d" in OS.get_cmdline_user_args())
	setup.lobby.options.merge({"cities": 4, "ai": 0}, true)
	ui = setup.configured_match()
	setup.queue_free()
	await process_frame
	root.add_child(ui)
	current_scene = ui
	game = ui.source
	game.set_physics_process(false)
	var worker := game.units[0]
	var city := game.maps[0]
	var stock := game.stocks[0]
	var arch := game.first_building("arch", 0, 0)
	var tree := game.economy._nearest_source(worker, "wood", Vector3(73.5, 0, 14.5))
	var mine := game.economy._nearest_source(worker, "iron")
	var wood := stock.count("wood")
	var iron := stock.count("iron")
	await gather(worker, tree)
	for i in 1400:
		game.advance(game.STEP_SECONDS)
		if worker.swing_steps > 0:
			break
	check(worker.swing_steps == 1 and worker._model.current_action == "chop_tree_2", "Reach the tree before starting")
	game.advance(game.STEP_SECONDS * 17)
	var blade := RtsUnit.Motion.tool_position(worker._model, true)
	check(worker._chips != null and worker._chips.global_position.distance_to(blade) < 0.015
			and blade.distance_to(tree.position + Vector3.UP * 0.36) < 0.25, "Blade contacts the trunk on tick 18 at %s" % (blade - tree.position))
	game.advance(game.STEP_SECONDS * 136)
	check(tree.felling_hits == 1 and not tree.has_node("FelledTree") and worker.cargo_material == 0,
			"Four full cuts and 30 steps toward the fifth do not give wood")
	game.advance(game.STEP_SECONDS)
	check(tree.felling_hits == 0 and tree.has_node("FelledTree") and worker.work_time == 0 and worker.labor_xp == 0,
			"Fifth cut fells the tree without any yield or XP")
	game.advance(game.STEP_SECONDS)
	check(worker.work_time == 0 and not worker.felling, "After the fall switch from cutting to extraction")
	game.advance(game.STEP_SECONDS)
	check(worker.work_time == 40, "Extraction starts after felling")
	game.advance(game.STEP_SECONDS * 24)
	check(worker.work_time == 1000 and worker.cargo_material == 0, "Threshold itself does not yield a log")
	game.advance(game.STEP_SECONDS)
	check(worker.cargo_material == 1 and tree.remaining == tree.capacity - 1 and worker.labor_xp == 1, "First log and experience")
	game.advance(1.5)
	await process_frame
	await process_frame
	check(tree.has_node("FelledTree") and tree.get_node("FelledTree").visible and not tree.get_node("Canopy").visible, "Tree fell and remains harvestable")
	game.advance(0.1)
	check(worker._model.current_action == "chop_tree_2", "Overhead swing on the fallen log")
	check(until(func(): return worker.delivery_target == arch, 25), "Full load returns to arch")
	check(worker.cargo_material == 24 and stock.count("wood") == wood and worker.labor_xp == 24, "No early or duplicate credit")
	check(worker._model.current_action == "carry_walk" and worker._load_visual != null and worker._load_visual.visible
			and not worker._model.props.CarryBasket.visible, "Timber bundle replaces the basket")
	var access := arch.entrance
	var direct := city.route(worker.position, worker.approach_goal)
	check(not direct.is_empty() and worker._goal == worker.approach_goal,
			"Timber from the side heads for the hall without a detour outside the pillars")
	var entered := false
	var clear := true
	for tick in 1800:
		var at := access.world_to_model * worker.position
		if at.x >= -0.18 and at.x < -0.061 and absf(at.z) <= 0.077:
			entered = true
			break
		var previous := worker.position
		game.advance(game.STEP_SECONDS)
		clear = clear and not access.blocks_segment(previous, worker.position)
	check(entered and clear and worker.cargo_material == 24 and stock.count("wood") == wood,
			"Enter the steps with timber, never through the arch walls")
	for i in 450:
		game.advance(game.STEP_SECONDS)
		if worker.unload_time > 0:
			break
	check(worker.unload_time > 0 and worker._model.current_action.contains("logger-shared-dropoff")
			and worker._load_visual.visible and stock.count("wood") == wood, "Timber remains on shoulders at start of unloading")
	var hall := arch.entrance.world_to_model * worker.position
	check(hall.x >= 0 and hall.x <= 0.18 and absf(hall.z) < 0.12 and absf(hall.y - 0.022) < 0.004,
			"Walk up to the inner floor before unloading, local position %s" % hall)
	game.advance(game.STEP_SECONDS)
	check(stock.count("wood") == wood + 24 and worker.cargo_material == 0
			and worker.labor_xp == 24 and not worker._load_visual.visible, "Unload once without extra XP")
	check(until(func(): return worker.cargo_material == 2), "Return for another load without a new order")
	await gather(worker, mine)
	check(worker.cargo_material == 0 and worker.delivery_target == null and stock.count("wood") == wood + 24
			and worker.labor_xp == 26 and not worker._load_visual.visible, "Changing to mining drops partial timber without credit")
	check(until(func(): return worker._model.current_action == "shovel_swing"), "Reach the mine")
	check(mine.mine.platform_cells.has(city.world_to_cell(worker.position) - mine.work_area(city).position)
			and worker.inside_mine() and mine.mine.to_local(worker.mine_position()).z < -1.0,
			"Reserve an accessible plank and walk behind the lintel before mining")
	check(until(func(): return worker.delivery_target == arch) and worker.cargo_material == 24 and worker.labor_xp == 49,
			"Full iron skips final experience point")
	check(until(func(): return worker.mine_position().is_equal_approx(worker.position), 5) and not worker.inside_mine()
			and worker._load_visual.visible and worker._model.props.CarryBasket.visible and stock.count("iron") == iron,
			"Ore rides in a visible basket")
	check(until(func(): return stock.count("iron") == iron + 24) and worker.labor_xp == 49 and mine.remaining == mine.capacity - 24,
			"Iron delivered, mine balance and experience preserved")
	worker.clear_orders()
	tree.harvest(tree.remaining - 3)
	game.command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, 0, tree.position, tree, "wood"))
	check(until(func(): return tree.remaining == 0) and worker.cargo_material == 3, "Depleted source makes a partial load")
	check(tree.get_node("Stump").visible and not tree.get_node("FelledTree").visible and city.is_open(city.world_to_cell(tree.position)),
			"Only stump remains and navigation cell reopens")
	check(until(func(): return stock.count("wood") == wood + 27) and worker.labor_xp == 52, "Last three logs deposited")
	game.advance(0.1)
	check(not worker.orders.is_empty() and worker.orders[0].target != tree and worker.orders[0].option == "wood", "Find another tree")
	worker.clear_orders()
	mine.harvest(mine.remaining - 2)
	check(game.command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, 0, mine.position, mine))
			and worker.orders[0].option == "iron", "Skirmish orders always select real-time extraction")
	check(until(func(): return mine.remaining == 0) and worker.cargo_material == 2 and mine.mine.has_node("Barricade"),
			"The last ore travels with the miner after the portal closes")
	check(until(func(): return worker.orders.is_empty()) and stock.count("iron") == iron + 26,
			"Deposit the final ore and finish the exhausted mine order")
	await _field_round_trip(worker)
	await _check_depots(worker, arch)
	ui.queue_free()
	await process_frame
	print("Worker harvest: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _click_delivery(worker: RtsUnit, depot: RtsStructure, material: String, collect := false) -> void:
	var empty := game.units[1]
	var hand: Control = ui.hand
	hand.set_process(false)
	ui._choose([empty, worker] as Array[RtsUnit], false)
	game.center_camera(depot.position)
	ui._refresh_text()
	await process_frame
	var screen := game.camera().unproject_position(depot.position + Vector3.UP)
	hand.scan(screen, 0.0)
	check(hand.icon() == hand.POINT, "Empty hands over " + depot.kind)
	worker.material_kind = material
	worker.cargo_material = 3
	var before := game.stocks[0].count(material)
	if collect:
		ui._set_mode("collect")
	hand.scan(screen, 0.0)
	check(hand.target == depot and hand.icon() == hand.REACH, "Offer delivery of " + material)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT if collect else MOUSE_BUTTON_RIGHT
		event.position = screen
		event.global_position = screen
		event.pressed = pressed
		root.push_input(event, true)
	hand.scan(screen, 0.01)
	check(hand.icon() == hand.GRIP and ui.order_mode.is_empty(), "Grip on accepted delivery to " + depot.kind)
	check(empty.orders.is_empty() and not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.RETURN_MATERIAL
			and worker.orders[0].target == depot, "Only the loaded worker returns to the clicked " + depot.kind)
	hand.scan(screen, hand.CYCLE)
	if depot.kind == "arch":
		check(until(func():
			var at := depot.entrance.world_to_model * worker.position
			return at.x > -0.62 and at.x < -0.47 and absf(at.z) < 0.09, 5)
				and worker.cargo_material == 3 and game.stocks[0].count(material) == before,
				"From the front, walk between the pillars still carrying wood")
	check(until(func(): return worker.orders.is_empty()) and game.stocks[0].count(material) == before + 3,
			"Deposit " + material + " once")
	hand.scan(screen, 0.0)
	check(hand.icon() == hand.POINT, "Stationary cursor resets after unloading at " + depot.kind)


func _check_depots(worker: RtsUnit, arch: RtsStructure) -> void:
	var city := game.maps[0]
	var stock := game.stocks[0]
	var warehouse: RtsStructure
	var a := city.world_to_cell(arch.position)
	for y in range(35, 55):
		for x in range(65, 85):
			var b := Vector2i(x, y)
			var at := city.cell_center(b)
			if (a.x - x) % 2 == 0 and (a.y - y) % 2 == 0 and game.site_available("warehouse", 0, at):
				warehouse = game.spawn_structure("warehouse", 0, 0, at)
				break
		if warehouse != null:
			break
	check(warehouse != null, "Available warehouse site")
	if warehouse == null:
		return
	await _click_delivery(worker, warehouse, "iron")
	var front := arch.entrance.model_to_world * Vector3(-0.85, 0, 0)
	worker.position = city.cell_center(city.nearest_open(front, front))
	await _click_delivery(worker, arch, "wood")
	await _click_delivery(worker, warehouse, "grain", true)
	var b := city.world_to_cell(warehouse.position)
	var origin := (a + b) / 2
	var da := (a - origin).abs()
	var db := (b - origin).abs()
	check(da.x + da.y == db.x + db.y, "Test cell is equidistant from the two receivers")
	worker.position = city.cell_center(origin)
	check(game.economy._stores(worker).front() == warehouse, "Warehouse wins a Manhattan-distance tie")
	worker.position = city.cell_center(city.nearest_open(warehouse.position + Vector3.BACK * 9, warehouse.position))
	worker.material_kind = "iron"
	worker.cargo_material = 5
	stock.amounts.iron = 65533
	game.command(worker, game.economy.return_order(worker))
	game.advance(0.05)
	check(worker.delivery_target == warehouse, "Auto return routes to closer warehouse")
	game.destroy_structure(warehouse)
	game.advance(0.05)
	check(worker.delivery_target == arch and worker.cargo_material == 5 and stock.count("iron") == 65533,
			"Reroute after warehouse loss, keeping cargo intact")
	check(until(func(): return worker.orders.is_empty()) and worker.cargo_material == 0 and stock.count("iron") == 65535,
			"City stock saturates at 65535")


func _field_round_trip(worker: RtsUnit) -> void:
	var field := game.maps[1]
	var gate := game.city_gate(0)
	var home := game.stocks[0]
	var stock := home.count("wood")
	var exit: Dictionary = game.passages.links.filter(func(link): return link.from == 0 and link.to == 1)[0]
	game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 1, exit.exit))
	check(until(func(): return worker.map_index == 1 and worker.orders.is_empty()), "Walk through home gate")
	if worker.map_index != 1:
		return
	var forest := game.economy._nearest_source(worker, "wood")
	check(forest != null, "Accessible forest outside the city")
	if forest == null:
		return
	game.command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, 1, forest.position, forest, "wood"))
	check(until(func(): return worker.cargo_material > 0), "Worker reaches the exterior forest before locking")
	game.toggle_city_gate(0)
	check(until(func(): return worker.intent == "等待开门") and worker.cargo_material == 24
			and home.count("wood") == stock and gate.locked and not gate.is_open, "Retain timber at a locked gate")
	game.toggle_city_gate(0)
	check(not gate.locked, "Unlocking allows the loaded worker to resume the original order")
	check(until(func(): return home.count("wood") == stock + 24) and worker.map_index == 0
			and game.stocks[1].count("wood") == 0, "Field timber belongs to the home city")
	check(until(func(): return worker.map_index == 1 and worker.cargo_material == 1)
			and worker.get_parent() == field and worker.orders.front().target == forest, "Resume at exterior source")
	var manual := game.economy.return_order(worker)
	# The loaded worker now walks from the border to the gate before reaching the arch.
	check(manual != null and game.command(worker, manual) and until(func(): return worker.orders.is_empty(), 120)
			and worker.map_index == 0 and home.count("wood") == stock + 25, "Manual return from exterior stops after deposit")
