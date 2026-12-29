extends SceneTree
## Godot --headless --path client --script res://test/worker_job_change_test.gd
## Dispatch actual skirmish orders and inspect cargo before the next work tick.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
var game: Opening
var stock: RtsStock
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


func _until(condition: Callable, ticks := 9000) -> bool:
	for i in ticks:
		if condition.call():
			return true
		game.advance(game.STEP_SECONDS)
	return condition.call()


func _run() -> void:
	root.size = Vector2i(1440, 810)
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.opening_seed = 794
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 4, "ai": 0, "fog": false,
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	stock = game.stocks[0]
	stock.amounts.merge({"wood": 500, "grain": 300, "meat": 100}, true)
	_mining_to_construction(game.units[0])
	_movement_and_queue(game.units[1])
	_gate_repair(game.units[2])
	_facilities(game.units[3])
	ui.queue_free()
	await process_frame
	await process_frame
	print("Worker job changes: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _site(kind: String, near: Vector3, builder: RtsUnit = null) -> RtsStructure:
	var region := game.maps[0]
	var origin := region.world_to_cell(near)
	for radius in 36:
		for z in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if maxi(absi(x), absi(z)) != radius:
					continue
				var cell := origin + Vector2i(x, z)
				if not region.playable_cells.has_point(cell):
					continue
				var point := region.cell_center(cell)
				var info := game.placement_info(kind, 0, point)
				if not info.site_available or not info.exits.is_empty():
					continue
				if builder == null:
					return game.spawn_structure(kind, 0, 0, point)
				var site := game.build(kind, 0, point, [builder])
				if site != null:
					return site
	return null


func _empty(worker: RtsUnit, material: String, before: int, label: String) -> void:
	check(worker.cargo_material == 0 and worker.delivery_target == null and worker.unload_time == 0
			and stock.count(material) == before, label + " discards cargo without credit")
	check((worker._load_visual == null or not worker._load_visual.visible)
			and not worker._model.props.CarryBasket.visible, label + " clears the carried model")


func _mining_to_construction(worker: RtsUnit) -> void:
	var mine := game.economy._nearest_source(worker, "iron")
	if not check(mine != null, "Find an accessible mine"):
		return
	var before := stock.count("iron")
	var order := RtsOrder.new(RtsOrder.Kind.GATHER, 0, mine.position, mine)
	if not check(game.command(worker, order) and _until(func(): return worker.cargo_material > 0)
			and worker.material_kind == "iron", "Mine ore before changing jobs"):
		return
	var xp := worker.labor_xp
	var home := game.first_building("arch", 0, 0)
	check(game.build("house", 0, home.position, [worker]) == null and worker.orders.front() == order
			and worker.cargo_material > 0, "Rejected placement leaves the miner and ore intact")
	var site := _site("house", game.home.position, worker)
	if not check(site != null, "Place a reachable construction site"):
		return
	_empty(worker, "iron", before, "Construction")
	check(not worker.orders.is_empty() and worker.orders.front().target == site and worker._shaft == null and worker.labor_xp == xp,
			"Construction releases the mine without reversing experience")
	game.cancel_structure(site)
	worker.clear_orders()


func _movement_and_queue(worker: RtsUnit) -> void:
	var tree := game.economy._nearest_source(worker, "wood")
	var mine := game.economy._nearest_source(worker, "iron")
	var slot := game.rally_slot(worker, worker.position)
	if not check(tree != null and mine != null and game.maps[0].is_open(slot), "Find resources and a local waypoint"):
		return
	var before := stock.count("wood")
	worker.material_kind = "wood"
	worker.cargo_material = 7
	worker.play("carry_walk")
	check(game.command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, 0, tree.position, tree))
			and worker.cargo_material == 7, "Gathering the same resource keeps the load")
	var move := RtsOrder.new(RtsOrder.Kind.MOVE, 0, game.maps[0].cell_center(slot))
	var next := RtsOrder.new(RtsOrder.Kind.GATHER, 0, mine.position, mine)
	check(game.command(worker, move) and worker.cargo_material == 7, "A move keeps cargo")
	check(game.command(worker, next, true) and worker.orders.front() == move and worker.cargo_material == 7,
			"Shift queues the new trade without dropping timber")
	game.advance(game.STEP_SECONDS)
	check(worker.orders.front() == move and worker.cargo_material == 7 and worker._load_visual.visible,
			"Timber remains visible while the preceding move is running")
	check(_until(func(): return not worker.orders.is_empty() and worker.orders.front() == next, 500),
			"Queued mining becomes the active order")
	game.advance(game.STEP_SECONDS)
	_empty(worker, "wood", before, "Queued mining")
	worker.clear_orders()


func _gate_repair(worker: RtsUnit) -> void:
	var gate := game.city_gate(0)
	var before := stock.count("iron")
	worker.material_kind = "iron"
	worker.cargo_material = 3
	worker.play("carry_walk")
	var order := RtsOrder.new(RtsOrder.Kind.REPAIR, 0, gate.global_position, gate)
	check(not game.command(worker, order) and worker.cargo_material == 3, "Refused repair retains ore")
	game.damage_gate(0, 40)
	check(game.command(worker, order), "Dispatch a worker to the damaged gate")
	_empty(worker, "iron", before, "Gate repair")
	worker.clear_orders()
	worker.material_kind = "iron"
	worker.cargo_material = 3
	var move := RtsOrder.new(RtsOrder.Kind.MOVE, 0, worker.position)
	check(game.command(worker, move) and game.command(worker, order, true) and worker.cargo_material == 3,
			"Queuing gate repair does not interrupt movement")
	check(_until(func(): return worker.cargo_material == 0, 200)
			and not worker.orders.is_empty() and worker.orders.front() == order,
			"Gate repair discards ore once the move ends")
	_empty(worker, "iron", before, "Queued gate repair")
	worker.clear_orders()


func _facilities(worker: RtsUnit) -> void:
	var arch := game.first_building("arch", 0, 0)
	var center := arch.position.lerp(game.home.position, 0.5)
	var farm := _site("farm", center + Vector3.FORWARD * 9)
	var mill := _site("workshop", center + Vector3.BACK * 12)
	if not check(farm != null and mill != null, "Place the farm and workshop"):
		return
	var farm_order := RtsOrder.new(RtsOrder.Kind.FARM, 0, farm.position, farm)
	if not check(game.command(worker, farm_order), "Reserve a farm position"):
		return
	game.economy.assign_job(farm, worker, "grain")
	var grain := stock.count("grain")
	if not check(_until(func(): return worker.collecting_plot and worker.cargo_material > 0),
			"Harvest a partial load from a mature plot"):
		return
	var plot := farm.plots[worker.plot_index]
	var remaining: int = plot.remaining
	game.economy.assign_job(farm, worker, "meat")
	_empty(worker, "grain", grain, "Switching to livestock")
	check(worker.assigned == farm and farm.reserved_jobs.get(worker) == "meat" and not worker.collecting_plot
			and worker.plot_index == -1 and plot.remaining == remaining, "Release the row without restoring harvested grain")
	var mill_order := RtsOrder.new(RtsOrder.Kind.WORKSHOP, 0, mill.position, mill)
	if not check(game.command(worker, mill_order) and not farm.reserved_jobs.has(worker)
			and worker.assigned == mill, "Moving to a workshop frees the farm slot"):
		return
	# Start empty so military rations cannot change the inventory comparison while the batch cooks.
	stock.amounts.food = 0
	game.economy.assign_job(mill, worker, "food")
	var food := stock.count("food")
	if not check(_until(func(): return worker.cargo_material > 0) and worker.indoors
			and worker.material_kind == "food", "Produce food inside the yard"):
		return
	var ingredients := stock.count("grain")
	game.economy.assign_job(mill, worker, "wine")
	_empty(worker, "food", food, "Switching to wine")
	check(stock.count("grain") == ingredients and worker.assigned == mill and mill.reserved_jobs.get(worker) == "wine",
			"Keep the workshop position without refunding the batch")
	var wine := stock.count("wine")
	if not check(_until(func(): return worker.cargo_material > 0 and not worker.indoors)
			and worker.material_kind == "wine", "Carry the new batch out of the yard"):
		return
	var bottles := worker.cargo_material
	for i in int(game.config.facility_capacity):
		var helper := game.spawn_unit("worker", 0, 0, arch.position)
		check(game.command(helper, RtsOrder.new(RtsOrder.Kind.FARM, 0, farm.position, farm)), "Reserve farm slot %d" % i)
	check(not game.command(worker, farm_order) and worker.assigned == mill and worker.cargo_material == bottles
			and worker.orders.front() == mill_order, "A full farm cannot displace the carrier's job or load")
	var hall := _site("barracks", game.home.position)
	if not check(hall != null, "Place a barracks"):
		return
	var training := RtsOrder.new(RtsOrder.Kind.TRAIN, 0, hall.position, hall, hall.data.trains)
	check(game.command(worker, training) and worker.orders.front() == training, "Change from production to training")
	_empty(worker, "wine", wine, "Barracks order")
	check(worker.assigned == null and mill.reserved_jobs.is_empty() and not mill.facility_started,
			"The last departing worker releases the workshop")
