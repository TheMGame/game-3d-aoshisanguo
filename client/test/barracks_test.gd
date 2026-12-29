extends SceneTree
## Godot --headless --path client --script res://test/barracks_test.gd
## With a renderer, append -- --preview to capture the three fitted yards.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
var ui: Control
var game: Opening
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


func _run() -> void:
	root.size = Vector2i(1600, 900)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"ai": 0, "tech": 1, "fog": false, "terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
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
	print("Barracks: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _freeze() -> void:
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui.hand.hide()


func _place(kind: String, offset: Vector2i, complete := true) -> RtsStructure:
	var region := game.maps[0]
	var origin := region.world_to_cell(game.home.position) + offset
	for r in 48:
		for z in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(z)) != r:
					continue
				var point := region.cell_center(origin + Vector2i(x, z))
				if game.site_available(kind, 0, point):
					return game.spawn_structure(kind, 0, 0, point, complete)
	return null


func _order(hall: RtsStructure) -> RtsOrder:
	return RtsOrder.new(RtsOrder.Kind.TRAIN, 0, hall.position, hall, hall.data.trains)


func _enter(unit: RtsUnit, hall: RtsStructure) -> bool:
	unit.position = game._spawn_point(hall)
	if not game.command(unit, _order(hall)):
		return false
	for tick in 160:
		game.advance(game.STEP_SECONDS)
		if unit.in_training or unit.orders.is_empty() or unit.orders[0].kind != RtsOrder.Kind.TRAIN:
			break
	return unit.in_training and unit.interior == hall and not unit.visible


func _cycle() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_B
	key.pressed = true
	ui._unhandled_input(key)


func _click(button: Control, mouse := MOUSE_BUTTON_LEFT, multi := false) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = mouse
		event.pressed = down
		event.ctrl_pressed = multi
		root.push_input(event, true)
	ui._refresh_text()


func _preview(hall: RtsStructure, name: String) -> void:
	if "--preview" not in OS.get_cmdline_user_args():
		return
	game.center_camera(hall.position + Vector3.UP * 0.5)
	ui._refresh_text()
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://../temp/barracks_%s.png" % name)


func _play() -> void:
	var sword := _place("barracks", Vector2i(-22, 9), false)
	if not check(sword != null, "Locate the first construction site"):
		return
	var worker := game.units[0]
	check(not game.command(worker, _order(sword)) and not sword.rally.is_finite(), "No admission during construction")
	game.economy.work_hp[sword] = sword.data.hp
	game._tick_structures(game.STEP_SECONDS, true)
	game.economy.work_hp.clear()
	check(sword.is_complete() and sword.rally.is_finite() and sword.rally == sword.default_rally, "Default muster after construction")
	var spear := _place("spear_barracks", Vector2i(-4, 9))
	var bow := _place("bow_barracks", Vector2i(-12, 11))
	if not check(bow != null and spear != null, "Completed sword yard unlocks both other sites"):
		return
	check(not game.command(game.units[5], _order(sword)), "Officers cannot enter ordinary barracks")
	var wrong := _order(sword)
	wrong.option = "archer"
	check(not game.command(worker, wrong), "Reject mismatched training")
	for hall: RtsStructure in [sword, spear, bow, sword]:
		_cycle()
		check(ui.selected_building == hall and ui.worker_hud.opening.barracks.is_visible_in_tree(), "B cycles through completed halls")
	var rally := game.units[3].position
	ui._context(Vector2.ZERO, rally, 0, false)
	check(sword.rally.is_equal_approx(rally), "Right click sets a reachable muster")
	ui._context(Vector2.ZERO, sword.position, 0, false)
	check(sword.rally.is_equal_approx(rally), "Blocked click preserves the flag")
	var stock := game.stocks[0]
	stock.amounts.wood = 500
	stock.amounts.iron = 500
	game.treasury = 0
	worker.position = game._spawn_point(sword)
	ui._choose([worker] as Array[RtsUnit], false)
	var screen := game.camera().unproject_position(sword.position + Vector3.UP)
	ui._context(screen, game.ground_point(screen), 0, false)
	check(ui.selected_building == sword and not worker.orders.is_empty(), "Context order opens the yard")
	game.advance(1.2)
	if not check(sword.queue.size() == 1 and worker.in_training and not worker.visible, "Arrival admits the same worker"):
		return
	check(not sword.queue[0].started and not sword.drills.running and sword.queue[0].remaining == 24.0 and stock.count("wood") == 500,
			"No partial payment while short of gold")
	check(not game.command(worker, _order(bow)), "A recruit cannot enter another queue")
	game.treasury = 500
	game.advance(game.STEP_SECONDS)
	check(sword.queue[0].started and sword.drills.running and game.treasury == 460 and stock.count("wood") == 470, "Start and charge once")
	check(_enter(game.units[1], sword) and game.treasury == 460 and not sword.queue[1].started, "Second worker waits without paying")
	game.advance(3.0)
	ui._refresh_text()
	await process_frame
	var panel: Control = ui.worker_hud.opening.barracks
	check(panel._cards[0].tooltip_text.contains("40") and panel._cards[1].tooltip_text.contains("候训"), "Queue cards expose price and state")
	await _preview(sword, "sword")
	_click(panel._cards[1], MOUSE_BUTTON_RIGHT)
	check(sword.queue.size() == 1 and not game.units[1].in_training and game.treasury == 460, "No refund on an unpaid wait")
	var remaining: float = sword.queue[0].remaining
	game.paused = true
	game.advance(6.0)
	check(not game.barracks.release(sword, worker) and sword.queue[0].remaining == remaining, "Pause blocks mutations")
	game.paused = false
	var returning := game.units[6]
	returning.restore_combat(4, 21)
	returning.training = 82
	returning.stamina = 90
	check(_enter(returning, sword) and returning.kind == "spearman", "Cross-role rest uses the soldier roster")
	game.advance(game.barracks.RECOVERY_PERIOD)
	check(returning.training == 83 and returning.stamina == 90, "Rest proceeds alongside training")
	ui._refresh_text()
	remaining = sword.queue[0].remaining
	if not await _resume():
		return
	sword = game.first_building("barracks", 0, 0)
	spear = game.first_building("spear_barracks", 0, 0)
	bow = game.first_building("bow_barracks", 0, 0)
	worker = game.units[0]
	returning = game.units[6]
	stock = game.stocks[0]
	panel = ui.worker_hud.opening.barracks
	check(sword.queue[0].unit == worker and sword.queue[0].remaining == remaining and sword.queue[1].unit == returning
			and returning.training == 83 and returning.stamina == 90 and not returning.visible, "Resume both rosters and partial recovery")
	game.advance(15.0)
	check(returning.in_training and returning.training == 100 and returning.stamina == 100 and game.treasury == 460,
			"Recovered soldiers stay in camp without charging twice")
	ui._refresh_text()
	await process_frame
	_click(panel._tabs[1])
	await _preview(sword, "recovery")
	check(returning.combat_level == 4 and returning.combat_xp == 21, "Rest and save keep a veteran's rank")
	_click(panel._dismiss)
	check(returning.kind == "worker" and returning.training == 67 and returning.visible and not returning.orders.is_empty(),
			"Discharge retains proficiency and sends the worker to the muster")
	check(returning.combat_level == 1 and returning.combat_xp == 0, "5E84F0 transfers training alone to a new worker")
	check(_enter(returning, spear), "Re-enlist a veteran")
	if not check(spear.queue.size() == 1, "Veteran enters spear camp"):
		return
	check(is_equal_approx(spear.queue[0].duration, 7.92) and spear.queue[0].cost == {"gold": 6, "wood": 3, "iron": 13},
			"Discount rounds down per resource")
	check(game.barracks.release(spear, returning) and returning.training == 67 and game.treasury == 460
			and stock.count("wood") == 470 and stock.count("iron") == 500, "Refund only the discounted payment")
	check(not game.barracks.release(spear, returning), "Reject stale cancellation")
	check(_enter(returning, spear) and _enter(game.units[1], bow), "Different barracks work independently")
	_cycle()
	game.advance(1.2)
	await _preview(spear, "spear")
	_cycle()
	game.advance(1.85)
	await _preview(bow, "bow")
	game.advance(22.0)
	check(sword.queue.is_empty() and spear.queue.is_empty() and bow.queue.is_empty() and not sword.drills.running
			and not spear.drills.running and not bow.drills.running, "Graduate automatically and end the demonstrations")
	check(worker.kind == "swordsman" and game.units[1].kind == "archer" and returning.kind == "spearman"
			and worker.training == 100 and returning.training == 100 and worker.research == game.research, "Three conversions retain identity and research")
	check(returning.combat_level == 1 and returning.combat_xp == 0 and returning.data.level == 1,
			"43C1A0 emits a fresh soldier record with a zero level argument, clamped to one")
	check(worker.position.distance_to(rally) < 2.5 and not worker.in_training and worker.visible, "Graduate reaches the flag")
	await _test_roster(bow)
	_test_capacity(sword)


func _resume() -> bool:
	var store := Store.new()
	store.directory = "user://barracks_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var state := Snapshot.new().capture(ui)
	var hall: Dictionary = state.structures.filter(func(row): return row.kind == "barracks")[0]
	hall.queue.append(hall.queue[0])
	check(not Snapshot.valid(state), "Reject an actor listed twice in the same camp")
	hall.queue.pop_back()
	hall.queue[1].duration = -1.0
	check(not Snapshot.valid(state), "Reject invalid recovery duration")
	var saved := store.write(ui, "兵营")
	if not check(not saved.is_empty(), "Save the match " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load into a fresh scene " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	return true


func _test_roster(hall: RtsStructure) -> void:
	var veteran := game.units[0]
	var second := game.units[1]
	veteran.stamina = 20
	game.stocks[0].amounts.food = 0
	game.barracks.advance_supply(3)
	check(veteran.hungry and veteran.stamina == 19 and veteran.combat_condition == 50, "Exhaustion precedes condition loss")
	game.barracks.advance_supply(211)
	check(veteran.training == 100 and veteran.combat_condition == 49, "5F4700 affects condition, independently of training")
	check(_enter(veteran, hall) and _enter(second, hall) and not hall.drills.running, "Rest alone keeps lanterns off")
	ui._refresh_text()
	await process_frame
	var panel: Control = ui.worker_hud.opening.barracks
	_click(panel._cards[1], MOUSE_BUTTON_LEFT, true)
	check(panel.members.size() == 2, "Ctrl selects multiple soldiers")
	_click(panel._release)
	check(not veteran.in_training and not second.in_training and hall.queue.is_empty(), "Selected troops leave together")
	var arch := game.first_building("arch", 0, 0)
	game.center_camera(hall.position)
	var screen := game.camera().unproject_position(hall.position + Vector3.UP)
	ui._set_rally(arch, game.ground_point(screen), screen)
	var worker := game.units[2]
	game._send_to_rally(arch, worker)
	check(arch.rally_target == hall and worker.orders.front().kind == RtsOrder.Kind.TRAIN, "Arch dispatches new workers to the yard")
	worker.clear_orders()


func _test_capacity(hall: RtsStructure) -> void:
	var recruits: Array[RtsUnit] = []
	var soldiers: Array[RtsUnit] = []
	var price := game.treasury
	for i in 11:
		var worker := game.spawn_unit("worker", 0, 0, game._spawn_point(hall))
		var guard := game.spawn_unit("archer", 0, 0, game._spawn_point(hall))
		recruits.append(worker)
		soldiers.append(guard)
		check(_enter(worker, hall) == (i < 10), "Worker slot %d" % (i + 1))
		check(_enter(guard, hall) == (i < 10), "Soldier slot %d" % (i + 1))
	check(hall.queue.size() == 20 and game.treasury == price - 40, "Ten separate places per roster and one fee")
	check(game.barracks.release(hall) and hall.queue.size() == 10 and soldiers.all(func(u): return not u.in_training),
			"All soldiers leave without cancelling the trainees")
	var destinations := {}
	for i in 10:
		if not soldiers[i].orders.is_empty():
			destinations[soldiers[i].orders.back().point] = true
	check(destinations.size() == 10, "Separate reachable destinations around the same flag")
	check(game.barracks.release(hall, recruits[0]) and game.treasury == price and not recruits[0].orders.is_empty(),
			"Paid cancellation sends the worker to the flag")
	game.destroy_structure(hall)
	check(hall.queue.is_empty() and recruits.all(func(u): return u.visible and not u.in_training and u.interior == null),
			"Destruction evacuates all remaining recruits")
