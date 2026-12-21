extends SceneTree
## Godot --headless --path client --script res://test/elite_barracks_test.gd
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
var ui: Control
var game: Opening
var hall: RtsStructure
var school: RtsStructure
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


func _freeze() -> void:
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui.hand.hide()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"ai": 0, "tech": 1, "fog": false, "terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.auto_economy = false
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	_freeze()
	await process_frame
	await _play()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Elite barracks: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _site(kind: String, offset: Vector2i, complete := true) -> RtsStructure:
	var region := game.maps[0]
	var center := region.world_to_cell(game.home.position) + offset
	for r in 48:
		for z in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(z)) == r:
					var point := region.cell_center(center + Vector2i(x, z))
					if game.site_available(kind, 0, point):
						return game.spawn_structure(kind, 0, 0, point, complete)
	return null


func _key(code: Key) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = true
	ui._unhandled_input(key)


func _right_click_school() -> void:
	var screen := game.camera().unproject_position(school.position + Vector3.UP)
	ui._context(screen, game.ground_point(screen), 0, false)


func _order(site: RtsStructure, kind: String) -> RtsOrder:
	return RtsOrder.new(RtsOrder.Kind.TRAIN, 0, site.position, site, kind)


func _resume() -> bool:
	var store := Store.new()
	store.directory = "user://elite_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var saved := store.write(ui, "精锐兵营")
	if not check(not saved.is_empty(), "Save " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	hall = game.first_building("barracks", 0, 0)
	school = game.first_building("elite_barracks", 0, 0)
	return true


func _play() -> void:
	check(not game.worker_can_build("elite_barracks"), "Intermediate research alone does not unlock the hall")
	hall = _site("barracks", Vector2i(-22, 9))
	if not check(hall != null and game.worker_can_build("elite_barracks"), "Sword hall unlocks promotion yard"):
		return
	ui._choose([game.units[0]] as Array[RtsUnit], false)
	_key(KEY_Z)
	_key(KEY_U)
	check(ui.order_mode.is_empty() and ui._overlay.preview.is_empty(), "A starting stock of 100 wood and iron cannot fund the elite hall")
	game.stocks[0].add("wood", 110)
	game.stocks[0].add("iron", 10)
	_key(KEY_U)
	check(ui.order_mode == "elite_barracks", "Z then U is still the construction shortcut")
	ui._choose([] as Array[RtsUnit], false)
	school = _site("elite_barracks", Vector2i(-12, 11), false)
	if not check(school != null, "Find space for the yard"):
		return
	var sword := game.units[8]
	var spear := game.units[6]
	var bow := game.units[7]
	check(not game.command(sword, _order(school, "axeman")), "Construction blocks admission")
	game.economy.work_hp[school] = school.data.hp
	game._tick_structures(game.STEP_SECONDS, true)
	game.economy.work_hp.clear()
	_key(KEY_U)
	check(ui.selected_building == school and school.rally.is_finite() and ui.worker_hud.opening.barracks.visible, "U selects a completed yard")
	var rally := game.units[0].position
	ui._context(Vector2.ZERO, rally, 0, false)
	check(school.rally.is_equal_approx(rally), "Ground muster")
	for i in [0, 5]:
		check(not game.command(game.units[i], _order(school, "axeman")), "Workers and generals cannot promote")
	check(not game.command(sword, _order(school, "crossbowman")), "Cannot pick a different weapon family")
	_key(KEY_B)
	_right_click_school()
	check(ui.selected_building == hall and hall.rally_target == school, "Ordinary hall sends future graduates to the elite hall")
	sword.health = 43
	sword.training = 22
	sword.stamina = 71
	sword.commander = game.units[5]
	ui.groups[2] = [sword, spear, bow] as Array[RtsUnit]
	game.treasury = 34
	sword.position = game._spawn_point(school)
	ui._choose([game.units[0], sword] as Array[RtsUnit], false)
	var screen := game.camera().unproject_position(school.position + Vector3.UP)
	ui.hand.scan(screen, 0.1)
	check(ui.hand.target == school, "Mixed selection shows the admission cursor for its regulars")
	_right_click_school()
	game.advance(2.4)
	if not check(ui.selected_building == school and sword.in_training and not game.units[0].in_training
			and school.queue.size() == 1, "Only the soldier enters on right click"):
		return
	check(not school.queue[0].started and not school.elite_drills.running and game.treasury == 34, "Wait for enough gold")
	game.barracks.enter(school, spear)
	game.barracks.enter(school, bow)
	game.treasury = 135
	game.advance(1.2)
	check(game.treasury == 100 and school.elite_drills.running and school.queue[0].kind == "axeman"
			and not school.queue[1].started and not school.queue[2].started, "Only head pays, independent of training")
	check(game.barracks.release(school, bow) and bow.kind == "archer" and game.treasury == 100, "Unpaid cancellation")
	game.barracks.enter(school, bow)
	game.paused = true
	game.advance(4.8)
	check(not game.barracks.release(school, sword) and is_equal_approx(school.queue[0].remaining, 10.8), "Pause freezes a paid course")
	game.paused = false
	ui._refresh_text()
	var snapshot := Snapshot.new().capture(ui)
	var row: Dictionary = snapshot.structures.back()
	row.queue[1].started = true
	check(not Snapshot.valid(snapshot), "Reject double-paid queues")
	row.queue[1].started = false
	row.queue[1].kind = "archer"
	check(not Snapshot.valid(snapshot), "Reject invalid upgrade targets")
	if not await _resume():
		return
	sword = game.units[8]
	spear = game.units[6]
	bow = game.units[7]
	check(school.queue.size() == 3 and school.queue[0].unit == sword and not sword.visible
			and hall.rally_target == school and school.rally == rally, "Restore queue and both muster modes")
	var stamina := sword.stamina
	game.advance(449 * game.STEP_SECONDS)
	check(sword.in_training and sword.kind == "swordsman" and game.treasury == 100, "499 steps and no second fee after load")
	game.advance(game.STEP_SECONDS)
	check(sword.kind == "axeman" and not sword.in_training and sword.health == 250 and sword.training == 100
			and sword.stamina == stamina and sword.visible, "Step 500 promotes and heals without resetting stamina")
	check(sword.commander == game.units[5] and ui.groups[2][0] == sword and sword.research == game.research,
			"Promotion preserves command, group and research")
	check(not game.command(sword, _order(school, "axeman")), "No repeat upgrades")
	game.advance(12.0)
	check(spear.kind == "gold_spearman" and spear.health == 270 and game.treasury == 60, "Spear costs 40")
	game.advance(12.0)
	check(bow.kind == "crossbowman" and bow.health == 200 and game.treasury == 0
			and school.queue.is_empty() and not school.elite_drills.running, "Crossbow costs 60 and closes the yard")
	check(sword.position.distance_to(rally) < 2.5, "First graduate has reached the flag")
	ui._choose([sword, spear, bow] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	ui._choose([bow] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	hall.rally_target = school
	game.barracks.enter(hall, sword)
	check(sword.in_training and not game.barracks.release(hall, sword, true), "An elite can rest but cannot resign")
	if not await _resume():
		return
	sword = game.units[8]
	check(sword.kind == "axeman" and hall.queue[0].unit == sword and game.units[7].kind == "crossbowman", "Restore elite roles and roster")
	check(game.barracks.release(hall, sword) and not sword.orders.is_empty()
			and sword.orders.front().kind == RtsOrder.Kind.MOVE, "Resting soldier leaves without re-enlisting")
	_test_chain()
	await _resume_volley()


func _resume_volley() -> void:
	var bow := game.units[7]
	var target := game.spawn_unit("swordsman", 1, 0, bow.position + Vector3.RIGHT * 7.0)
	game.combat._shoot(bow, target, bow.position + Vector3.UP, target.position + Vector3.UP)
	game._tick_effects(game.STEP_SECONDS)
	game.combat.tick_arrows(game.STEP_SECONDS)
	var point: Vector3 = game._effects.back().node.position
	var expected := target.health
	for shot in game.combat._arrows:
		expected -= shot.damage
	if not await _resume():
		return
	check(game.combat._arrows.size() == 3 and game._effects.size() == 1
			and game._effects[0].node.position.is_equal_approx(point), "Only the airborne bolt resumes at its saved position")
	var releases: Array[Vector3] = []
	game.combat.bolt_fired.connect(func(_index, at): releases.append(at))
	for i in 24:
		game._tick_effects(game.STEP_SECONDS)
		game.combat.tick_arrows(game.STEP_SECONDS)
	check(releases.size() == 2 and game.combat._arrows.is_empty() and game.units.back().health == expected,
			"Two remaining releases and three independent hits after loading")


func _test_chain() -> void:
	var worker := game.units[1]
	game.treasury = 1000
	game.stocks[0].amounts.wood = 200
	game.barracks.enter(hall, worker)
	game.advance(24.0)
	check(worker.kind == "swordsman" and not worker.orders.is_empty()
			and worker.orders.front().target == school, "Graduation automatically issues the upgrade order")
	for i in 300:
		if worker.in_training:
			break
		game.advance(0.12)
	if not check(worker.interior == school and worker.in_training and game.treasury == 925, "Walk to school and pay once on arrival"):
		return
	check(game.barracks.release(school, worker) and game.treasury == 960 and worker.kind == "swordsman"
			and not game.barracks.release(school, worker), "Paid cancellation returns exactly one fee")
	for i in 11:
		var unit := game.spawn_unit(RtsUnit.REGULARS[i % 3], 0, 0, game._spawn_point(school))
		game.barracks.enter(school, unit)
		check(unit.in_training == (i < 10), "Mixed queue slot %d" % (i + 1))
		if i == 10:
			check(not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.MOVE, "Overflow heads to the flag")
	game.advance(0.24)
	check(game.treasury == 925 and school.queue.size() == 10, "One paid course in a full queue")
	game.destroy_structure(school)
	check(hall.rally_target == null and hall.rally == hall.default_rally and game.treasury == 960,
			"Demolition restores ordinary muster and returns the paid fee")
	check(school.queue.is_empty() and game.units.all(func(u): return not u.in_training and u.interior != school),
			"All ten soldiers evacuated")
