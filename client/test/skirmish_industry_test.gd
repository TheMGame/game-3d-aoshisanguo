extends "res://test/skirmish_economy_test.gd"
## Godot --headless --path client --script res://test/skirmish_industry_test.gd


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 3, "cities": 4, "ai": 1, "tech": 1, "fog": true, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	_production()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish industry: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _construct(arch: RtsStructure, state: Dictionary, kind: String) -> RtsStructure:
	var stock := game.stocks[2]
	var before := stock.amounts.duplicate()
	game.opponents._industry(game, arch, state, [])
	if not check(state.requests.get(kind) == 2, "Missing building request " + kind):
		return null
	game.opponents._build(game, arch, state)
	var site: RtsStructure = game.structures.back()
	if not check(site.kind == kind and site.side == 1 and not site.is_complete(), "Start construction " + kind):
		return null
	for key in site.data.cost:
		check(stock.count(key) == before[key] - site.data.cost[key], "Charge site " + key)
	for i in 5000:
		game._advance_step(STEP)
		if site.is_complete():
			game._advance_step(STEP)
			return site
	check(false, "Finish construction with actual workers " + kind)
	return null


func _production() -> void:
	var arch := game.first_building("arch", 2, 1)
	var state: Dictionary = game.opponents.cities[2]
	var stock := game.stocks[2]
	var player_gold := game.treasury
	if _building("academy", 1, 2) == null:
		return
	stock.amounts.wood = 0
	game.opponents._industry(game, arch, state, [])
	check(not state.requests.has("arsenal"), "Budget before requesting factory")
	for key in stock.amounts:
		stock.amounts[key] = 10000
	var factory := _construct(arch, state, "arsenal")
	if factory == null:
		return
	var yard := _construct(arch, state, "shipyard")
	if yard == null:
		return
	# Make spare hands available to the ordinary labor pass.
	for unit in game.units:
		if unit.kind == "worker" and unit.side == 1:
			unit.clear_orders()
			unit.discard_load()
	game.opponents.advance(game, 156)
	if not check(factory.reserved_jobs.size() == 1 and yard.reserved_jobs.size() == 1, "Assign independent shifts"):
		return
	for i in 1200:
		game._advance_step(STEP)
		if game.Arsenal.staffed(yard) and game.Arsenal.staffed(factory):
			break
	if not check(game.Arsenal.staffed(yard) and game.Arsenal.staffed(factory), "Workers enter both factories"):
		return
	check(not game.Arsenal.enqueue(game, factory, "catapult") and not game.navy.ready(yard), "No player control")
	stock.amounts.iron = 0
	game.opponents.advance(game, 156)
	check(factory.queue.is_empty() and yard.queue.is_empty() and yard.dock_cell == game.navy.NONE, "Wait for iron")
	stock.amounts.iron = 10000
	var before := stock.amounts.duplicate()
	game.opponents.advance(game, 156)
	if not check(factory.queue.size() == 1 and yard.queue.size() == 1 and yard.dock_cell != game.navy.NONE,
			"Place dock, enqueue machine and hull"):
		return
	check(factory.queue[0].kind == "catapult" and yard.queue[0].kind == "reed_ship", "Respect technology locks")
	check(not game.navy.enqueue(yard, "tower_ship", 1) and not game.Arsenal.enqueue(game, factory, "ballista", 1),
			"Cannot order advanced types without research")
	# Tick only production to isolate charges from gatherers.
	for i in 30:
		game._tick_structures(STEP, true)
	game.opponents.advance(game, 156)
	check(factory.queue.size() == 1 and yard.queue.size() == 1 and factory.queue[0].paid and yard.queue[0].paid,
			"No duplicate orders while busy")
	for key in ["gold", "wood", "iron"]:
		var paid: int = game.navy.DOCK_COST.get(key, 0) + game.config.units.catapult.cost.get(key, 0) \
				+ game.config.units.reed_ship.cost.get(key, 0)
		check(before[key] - stock.count(key) == paid, "Computer pays dock, factory and hull exactly once " + key)
	var paid_stock := stock.amounts.duplicate()
	var dock := yard.dock_cell
	var data: Dictionary = bytes_to_var(var_to_bytes(State.new().capture(ui)))
	var bad := data.duplicate(true)
	bad.structures[game.structures.find(factory)].side = 2
	check(not State.valid(bad), "Reject invalid production owner")
	bad = data.duplicate(true)
	bad.structures[game.structures.find(yard)].side = 0
	check(not State.valid(bad), "Reject player order in rival city")
	bad = data.duplicate(true)
	bad.structures[game.structures.find(yard)].dock = game.navy.NONE
	check(not State.valid(bad), "Reject a ship without a berth")
	if not check(State.valid(data) and State.new().restore(ui, data), "Restore paid rival orders"):
		return
	factory = game.first_building("arsenal", 2, 1)
	yard = game.first_building("shipyard", 2, 1)
	check(yard.dock_cell == dock and is_instance_valid(yard.pier) and game.Arsenal.staffed(factory)
			and game.Arsenal.staffed(yard) and yard.queue[0].work > 0 and game.Arsenal.progress(factory) > 0,
			"Restore two shifts, work and berth")
	for i in 1100:
		game._tick_structures(STEP, true)
	var products := game.units.filter(func(u): return u.kind in ["catapult", "reed_ship"])
	check(products.size() == 2 and products.all(func(u): return u.side == 1 and u.home_city == 2 \
			and u.research == game.research_for(1) and u.map_index == (1 if u.is_ship() else 2)),
			"Deliver field ship and city machine to the original faction")
	game.opponents.advance(game, 156)
	check(game.treasury == player_gold and game.stocks[2].amounts == paid_stock and factory.queue.is_empty()
			and yard.queue.is_empty(), "No second charge after restore or duplicate production")
	data = State.new().capture(ui)
	check(State.valid(data) and State.new().restore(ui, data), "Restore the launched ship and machine")
	for site in game.structures:
		if site.kind == "village":
			game.set_village_owner(site, 1)
	for unit in game.units:
		if unit.side == 1 and unit.kind in RtsUnit.SOLDIERS:
			unit.clear_orders()
	game.elapsed = 10000.0
	game.config.opponent_scout_seconds = 1.0
	game.opponents._campaign(game, 2, game.opponents.cities[2], false)
	var engine: RtsUnit = game.units.filter(func(u): return u.kind == "catapult")[0]
	check(not engine.orders.is_empty() and engine.orders[0].map_index == 0 and engine.orders[0].kind == RtsOrder.Kind.MOVE,
			"Computer artillery accompanies an assault without claiming a village")
