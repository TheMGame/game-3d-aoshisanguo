extends SceneTree
## Godot --headless --path client --script res://test/skirmish_worker_spawn_test.gd

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Search := Opening.Opening
var game: Opening
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1
	return ok


func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 4, "ai": 2, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	for index in [0, 2, 3]:
		_check_city(index)
	check(game.units.all(func(u): return u.map_index != 4), "No workers in an inactive city")
	_first_move()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish worker spawn: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _check_city(index: int) -> void:
	var region := game.maps[index]
	var side := maxi(0, index - 1)
	var gate := game.first_building("arch", index, side)
	var office := game.first_building("office", index, side)
	var center := region.world_to_cell(gate.position) + Vector2i(-8, 4)
	var workers := game.units.filter(func(u): return u.map_index == index and u.kind == "worker")
	if not check(workers.size() == 5, "Five starting workers on map %d" % index):
		return
	var requested := {}
	var landed := {}
	var earlier := {}
	for unit in game.units:
		if unit.map_index != index:
			continue
		var at := region.world_to_cell(unit.position)
		check(not landed.has(at) and region.is_open(at) and unit.position.is_equal_approx(region.cell_center(at)),
				"Unique, walkable, grounded opening position on map %d at %s" % [index, at])
		landed[at] = unit
		if side > 0 and unit.kind != "worker":
			earlier[at] = true
	for worker in workers:
		var expected := Search.find_cell(region.playable_cells.size, center, func(cell):
			return region.is_open_without_preview_walls(cell) and not requested.has(cell))
		var at := region.world_to_cell(worker.position)
		check(worker.side == side and worker.home_city == index and worker.get_meta("spawn_search_cell", null) == expected,
				"Worker ownership and search result on map %d at %s" % [index, expected])
		if region.is_open(expected) and not earlier.has(expected):
			check(at == expected,
					"A free search result must be used on map %d, requested %s, got %s" % [index, expected, at])
		requested[expected] = true
		earlier[at] = true
		if side > 0:
			if check(not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.GATHER, "AI opens with wood gathering"):
				var tree := region.world_to_cell(worker.orders[0].point)
				check(game._reachable_work_cell(region, worker.position, tree, true) != Search.MISSING, "AI can reach first tree")
	for entry in game.opening_trace:
		if entry.map == index and entry.status == "requested":
			check(not requested.has(entry.cell), "Military searches respect the earlier worker reservations")
	var fallback_center := region.world_to_cell(office.position) + Vector2i(-9, 6)
	var fallback := game._worker_cells(region, Search.MISSING, region.world_to_cell(office.position), {})
	check(not fallback.is_empty() and fallback[0] == Search.find_cell(region.playable_cells.size,
			fallback_center, region.is_open_without_preview_walls), "Use the office when the arch is missing")


func _first_move() -> void:
	var worker := game.units[0]
	var region := game.maps[0]
	check(region.world_to_cell(worker.position) == Vector2i(90, 35), "Seed 794 now starts the first worker at (90,35)")
	var goal := game.first_building("arch", 0, 0).default_rally
	check(game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 0, goal)), "First move accepted")
	for step in 400:
		if worker.orders.is_empty():
			break
		game.advance(game.STEP_SECONDS)
	check(worker.orders.is_empty() and region.world_to_cell(worker.position) == region.world_to_cell(goal),
			"First worker can leave the opening group and reach the rally point")
