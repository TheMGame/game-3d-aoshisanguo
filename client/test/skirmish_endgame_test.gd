extends "res://test/skirmish_progress_test.gd"
## No scripted moves, spawned reinforcements, edits to HP, or forced capture.
## The player is idle. Check the route from recruitment through the final court.
func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 2, "ai": 1, "city_seed": 794, "difficulty": 2,
			"tech": 2, "terrain_3d": false, "diplomacy": false}, true)
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	var outcomes := []
	game.ended.connect(func(won: bool): outcomes.append(won))
	var reached_field := false
	var invaded := false
	var initial := game.unit_count(1) - game.worker_count(1)
	var trained := false
	var attacked := false
	var initial_hp := game.home.health
	var elapsed_days := 0
	for day in range(1, 161):
		game.advance(312 * game.STEP_SECONDS)
		elapsed_days = day
		trained = trained or game.unit_count(1) - game.worker_count(1) > initial
		for unit in game.units:
			if unit.alive and unit.side == 1 and unit.kind != "worker":
				reached_field = reached_field or unit.map_index == 1
				invaded = invaded or unit.map_index == 0
		attacked = attacked or (game.home.side == 0 and game.home.health < initial_hp)
		if game.finished:
			break
		if day % 5 == 0:
			await process_frame
	check(trained, "Train additional troops")
	check(reached_field and invaded, "Travel from rival city to field and player city")
	check(attacked, "Damage the player's court")
	check(game.finished and game.home.side == 1 and outcomes == [false], "Capture court and end once")
	var stopped := game.elapsed
	game.advance(312 * game.STEP_SECONDS)
	check(stopped == game.elapsed and outcomes.size() == 1, "No simulation after defeat")
	print("Endgame day %d, %d/%d checks passed" % [elapsed_days, checks - failures, checks])
	ui.queue_free()
	await process_frame
	await process_frame
	quit(int(failures > 0))
