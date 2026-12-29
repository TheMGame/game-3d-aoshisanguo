extends SceneTree
## First AI skill choices, midgame reloads and 32 days of unscripted rival development.
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Math := preload("res://scripts/sim/sim_math.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
var game: Opening

func _initialize() -> void:
	_run.call_deferred()

func prefs() -> Dictionary:
	var result := {}
	for unit in game.units:
		if unit.kind == "general" and unit.alive and unit.side > 0:
			result[unit.side] = unit.magic.preferred.duplicate()
	return result

func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map":14,"cities":8,"ai":7,"city_seed":794,"difficulty":2,"tech":2,"terrain_3d":false},true)
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	var ok := true
	game.advance(110 * game.STEP_SECONDS)
	var pre: Dictionary = bytes_to_var(var_to_bytes(Snapshot.new().capture(ui)))
	print("pre ",game.random_state," ",prefs()," ",game.skirmish.city_slots)
	var state := game.random_state
	game.advance(game.STEP_SECONDS)
	var post := prefs()
	var draws := 0
	while state != game.random_state and draws < 1024:
		state = Math.rng_step(state).seed_state
		draws += 1
	print("post ",game.random_state," ",post," draws ",draws)
	ok = ok and post.size() == 7 and post.values().all(func(arr): return arr.size() == 2 and arr[0] != arr[1])
	var valid := Snapshot.valid(pre)
	var restored := valid and Snapshot.new().restore(ui, pre)
	game.advance(game.STEP_SECONDS)
	print("replay ",game.random_state," ",prefs()," valid/restore ",[valid,restored])
	ok = ok and restored and post == prefs() and state == game.random_state and draws > 0
	var after: Dictionary = bytes_to_var(var_to_bytes(Snapshot.new().capture(ui)))
	var restored_again := Snapshot.valid(after) and Snapshot.new().restore(ui, after)
	print("after-restored ",restored_again," ",prefs())
	ok = ok and restored_again and prefs() == post
	game.advance((312-111)*game.STEP_SECONDS)
	for day in range(2, 33):
		game.advance(312*game.STEP_SECONDS)
		var workers := []
		var outside := []
		for side in range(1,8):
			workers.append(game.worker_count(side))
			if game.units.any(func(unit): return unit.side == side and unit.map_index == 1):
				outside.append(side)
		print("day ",day," workers ",workers," outside ",outside," random ",game.random_state)
		if day in [16, 28, 32]:
			var save: Dictionary = bytes_to_var(var_to_bytes(Snapshot.new().capture(ui)))
			var before := prefs()
			var seed_before := game.random_state
			var loaded := Snapshot.valid(save) and Snapshot.new().restore(ui, save)
			print("round trip day ", day, " ", loaded, " elapsed ", game.elapsed / game.STEP_SECONDS)
			if not loaded or seed_before != game.random_state or prefs() != before or roundi(game.elapsed / game.STEP_SECONDS) != day * 312:
				push_error("Save or random stream diverged on day %d" % day)
				ok = false
				break
		if day == 8:
			ok = ok and workers.all(func(n): return n > 5)
	ui.queue_free()
	await process_frame
	await process_frame
	print("Eight factions, 32 days: ",ok)
	quit(int(not ok))
