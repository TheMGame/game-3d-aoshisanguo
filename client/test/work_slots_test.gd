extends SceneTree
## Godot --headless --path client --script res://test/work_slots_test.gd [-- --terrain-3d]
## Exercise real orders against finite contact cells and verify that an
## overflow worker can wait, retarget or resume without repeating a credit.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const NONE := RtsEconomy.MISSING
var game: Opening
var city: RtsRegion
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
	return ok


func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.opening_seed = 794
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 2, "ai": 0, "fog": false,
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	city = game.maps[0]
	_work_site()
	_delivery()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Work slots: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _work_site() -> void:
	var first := game.units[0]
	var second := game.units[1]
	var mine := game.economy._nearest_source(first, "iron")
	var cells := mine.work_area(city)
	var goal := city.reachable_contact(cells, first.position)
	var platforms := city._mine_contacts[cells]
	city._mine_contacts[cells] = [goal]
	for worker in [first, second]:
		game.command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, 0, mine.position, mine))
	game.advance(game.STEP_SECONDS)
	check(first.approach_goal == goal, "The first miner reserves the remaining plank")
	check(second.work_retry_at > game.elapsed and second.approach_goal == NONE
			and second._goal != goal and not second.orders.is_empty(), "A full mine keeps the second order off the plank")
	var queued := second.orders.front() as RtsOrder
	first.clear_orders()
	game.advance(0.5)
	check(second.approach_goal == goal and second.work_retry_at == 0.0 and second.orders.front() == queued,
			"A released mining slot resumes the same order")
	game.command(first, RtsOrder.new(RtsOrder.Kind.GATHER, 0, mine.position, mine))
	game.advance(game.STEP_SECONDS)
	check(first.work_retry_at > game.elapsed, "The new worker waits for the incumbent")
	first.clear_orders()
	second.clear_orders()
	check(first.work_retry_at == 0.0 and first._goal == NONE, "Cancellation clears the wait")
	city._mine_contacts[cells] = platforms
	game.advance(game.STEP_SECONDS)
	var site := Rect2i(city.world_to_cell(first.position), Vector2i.ONE)
	var a := game.work_position(first, site)
	var b := game.work_position(second, site)
	check(city.is_open(a) and city.is_open(b) and a != b, "Workers approaching one site have distinct contacts")
	first.clear_orders()
	second.clear_orders()


func _delivery() -> void:
	var depot := game.first_building("arch", 0, 0)
	var entry := depot.entrance.model_to_world * Vector3(-0.85, 0, 0)
	var spots: Array[Vector2i] = []
	for i in 24:
		var cell := game.economy._delivery_cell(city, entry, depot, spots)
		if cell == NONE:
			break
		spots.append(cell)
	if not check(not spots.is_empty() and spots.size() < 24, "The hall has a finite set of receiving cells"):
		return
	var workers: Array[RtsUnit] = []
	for i in spots.size() + 2:
		var worker := game.spawn_unit("worker", 0, 0, entry)
		worker.material_kind = "wood"
		worker.cargo_material = 3
		game.command(worker, RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, 0, depot.position, depot))
		workers.append(worker)
	# A legacy save may have assigned everyone to the same cell.
	for worker in workers:
		worker.approach_goal = spots[0]
		worker.delivery_target = depot
	var before := game.stocks[0].count("wood")
	game.advance(game.STEP_SECONDS)
	var reserved := {}
	var waiting := 0
	for worker in workers:
		if worker.delivery_target == depot:
			check(spots.has(worker.approach_goal) and not reserved.has(worker.approach_goal), "Unique hall assignment")
			reserved[worker.approach_goal] = true
		else:
			waiting += 1
			check(worker.work_retry_at > game.elapsed and worker.cargo_material == 3 and not worker.orders.is_empty(),
					"A queued delivery retains the entire load")
	check(reserved.size() == spots.size() and waiting == 2 and game.stocks[0].count("wood") == before,
			"All available slots fill before waiting, without early stock changes")
	for i in 1500:
		game.advance(game.STEP_SECONDS)
		if workers.all(func(u): return u.orders.is_empty()):
			break
	check(workers.all(func(u): return u.cargo_material == 0 and u.orders.is_empty()),
			"Every worker completes the trip without another command")
	check(game.stocks[0].count("wood") == before + workers.size() * 3, "All loads are credited exactly once")
