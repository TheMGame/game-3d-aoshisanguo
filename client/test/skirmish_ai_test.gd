extends SceneTree
## Godot --headless --path client --script res://test/skirmish_ai_test.gd
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Rules := preload("res://scripts/sim/skirmish_ai_rules.gd")
const State := preload("res://scripts/rts/save/match_state.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1


func _run() -> void:
	check(Rules.opening_stock(65000, 0) == 65535, "Opening cap")
	check(Rules.wealth(150, [100,100,100,100,100,100]) == 1, "Ordinary wealth")
	check(Rules.wealth(3000, [400,400,400,400,400,400]) == 4, "High wealth")
	for level in 3:
		var threshold: int = [8000, 4000, 1000][level]
		check(not Rules.training_due(threshold, level) and Rules.training_due(threshold + 1, level), "Strict training threshold")
		check(Rules.delivery(7, "wood", level) == [10, 14, 21][level], "Wood")
		check(Rules.delivery(7, "iron", level) == [11, 15, 22][level], "Iron")
	var requests := {"worker": 99, "house": 10, "farm": 10}
	check(Rules.choose(requests, {}) == "house", "First maximum, excluding workers")
	check(Rules.choose(requests, {"house": true}) == "farm", "Busy slot")
	Rules.add_request(requests, "farm", Rules.MAX_PRIORITY)
	check(requests.farm == Rules.MAX_PRIORITY, "Clamp")
	check(Rules.target([99, 500, 100], [0, 1, 0]) == 2, "Strict assignment threshold")
	check(Rules.target([501, 501], [1, 0]) == 0, "Stable ties")
	check(Rules.target([99], [0]) == -1, "Minimum score")
	for pair in [[3, 20], [4, 15], [6, 15], [7, 10], [10, 10], [11, 5], [30, 5], [31, 2]]:
		check(Rules.village_points(pair[0]) == pair[1], "Distance %d" % pair[0])
	print("AI decision checks finished")
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	var game: Opening = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.map = 2
	game.skirmish.difficulty = 0 if "--low" in OS.get_cmdline_user_args() else 2
	var multi := "--multi" in OS.get_cmdline_user_args()
	if multi:
		game.skirmish.merge({"cities": 4, "ai": 3, "difficulty": 1}, true)
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	# Seed 794. All treasuries precede the first city's population + goods.
	var starting_wood: int = [1000, 2000, 5000][game.skirmish.difficulty] + (200 if multi else 300)
	check(game.stocks[2].count("wood") == starting_wood, "Skirmish bonus only once")
	check(game.stocks[2].count("gold") == 300 and game.first_building("office", 2, 1).villagers == 9000,
			"Independent treasury multiplier and first computer population")
	if multi:
		check(game.stocks[3].count("gold") == 750 and game.stocks[4].count("gold") == 300, "Distinct computer draws")
		check(not game.hostile(1, 2) and not game.hostile(2, 3) and game.hostile(0, 3), "Opening computer alliance")
	var full := "--full" in OS.get_cmdline_user_args()
	var hostile := full or "--hostile" in OS.get_cmdline_user_args()
	if hostile:
		for site in game.structures:
			if site.kind == "village":
				game.set_village_owner(site, 0)
				if not full:
					site.health = floori(site.data.hp / 3.0) + 100
	var dispatched := false
	var reached := {}
	var built := false
	var captured := false
	var recruited := false
	var trained := false
	var hits := [0]
	game.combat.melee_struck.connect(func(unit, target, _point):
		if unit.side == 1 and target is RtsStructure and target.kind == "village":
			hits[0] += 1)
	game.combat.projectile_hit.connect(func(index, _point, structure):
		if index == 1 and structure:
			hits[0] += 1)
	var starting_army := game.unit_count(1) - game.worker_count(1)
	check(starting_army == 7, "Computer starts with an officer and six soldiers")
	var officers := {}
	for unit in game.units:
		if unit.kind == "general":
			var id: int = unit.get_meta("person_id")
			check(not officers.has(id) and not game.inns.pool.has(id), "Officer reserved")
			officers[id] = true
	check(officers.size() == game.skirmish.ai + 1, "One officer per active faction")
	var snapshot: Dictionary
	for cycle in (96 if full else 32):
		game.advance(game.STEP_SECONDS * Rules.PERIOD)
		var buildings := []
		for site in game.structures:
			if site.side == 1 and site.kind == "village":
				captured = true
			elif site.side == 1 and site.kind not in ["arch", "office"]:
				buildings.append([site.kind, int(site.health)])
				if site.is_complete():
					built = true
		for unit in game.units:
			if unit.side > 0 and unit.kind != "worker" and unit.map_index == 1:
				reached[unit.side] = true
			if unit.side == 1 and unit.kind != "worker":
				if not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.CAPTURE:
					dispatched = true
		if game.unit_count(1) - game.worker_count(1) > starting_army:
			trained = true
		if game.worker_count(1) > 5:
			recruited = true
		if cycle == 2:
			check(game.treasury == 150 and game.stocks[0].count("wood") == 100, "Player resources isolated")
			snapshot = State.new().capture(ui)
			check(State.valid(snapshot), "Save validation")
			var corrupt := snapshot.duplicate(true)
			corrupt.opponents[2].training = -1
			check(not State.valid(corrupt), "Reject invalid training state")
			corrupt.erase("opponents")
			check(State.valid(corrupt), "Earlier saves may omit decisions")
		if cycle % 4 == 0:
			print("cycle ", cycle + 1, " workers ", game.worker_count(1), " buildings ", buildings,
					" stocks ", game.stocks[2].amounts, " sent/reached/owned ", [dispatched, reached, captured])
		if full and captured and trained and built:
			break
	check(dispatched and reached.size() == game.skirmish.ai, "Every army crosses its city gate")
	check(captured, "Village secured")
	if hostile:
		check(hits[0] > 0, "Assault damages a defended village before capture")
	if not multi:
		check(trained, "New soldier trained")
	else:
		for side in range(1, 4):
			check(game.worker_count(side) > 5, "Active city %s" % side)
	print("Attacks ", hits[0], ", trained ", trained)
	check(built and recruited, "Workers recruited and construction finished")
	check(State.new().restore(ui, snapshot), "Restore over an active economy")
	check(game.structures.size() == snapshot.structures.size(), "No duplicate sites on reload")
	game.advance(Rules.PERIOD * game.STEP_SECONDS)
	var resumed := game.opponents.cities.duplicate(true)
	# The save loader prepares a fresh map before restoring dynamic sites and orders.
	ui.queue_free()
	await process_frame
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	var loader := State.new()
	loader.prepare(game, snapshot)
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	check(loader.restore(ui, snapshot), "Restore")
	check(game.opponents.cities == snapshot.opponents, "AI state survives loading")
	check(game.stocks[2].amounts == snapshot.regions[2].stock, "No second bonus on load")
	game.advance(Rules.PERIOD * game.STEP_SECONDS)
	check(game.opponents.cities[2] != snapshot.opponents[2], "Decisions resume on the restored clock")
	check(game.opponents.cities == resumed, "Both restore paths resume with the same decisions")
	print("Skirmish AI failures: ", failures)
	quit(1 if failures else 0)
