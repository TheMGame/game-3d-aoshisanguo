extends SceneTree
## Use the skirmish update loop and the real units' animation players.
const Setup := preload("res://ui/rts/game_setup.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const DT := 0.05

var game: Opening
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate() as Setup
	setup.preferences = "user://movement-test-defaults.cfg"
	root.add_child(setup)
	setup.lobby.select_map(2)
	var ui := setup.configured_match()
	setup.queue_free()
	await process_frame
	root.add_child(ui)
	current_scene = ui
	game = ui.source
	game.set_physics_process(false)
	game.auto_economy = false
	await process_frame
	var map := game.maps[0]
	var start := _find_lane(map)
	check(start.is_finite(), "Need a clear strip of ground in the city")
	if start.is_finite():
		# Each single-unit case needs a clear lane. The last reversal leaves
		# the previous walker less than one collision radius from the start.
		var origins := game.units.map(func(u): return u.position)
		for unit in game.units.slice(0, 9):
			if unit.kind == "worker" and unit != game.units[0]:
				continue
			_test_movement(unit, start)
			unit.position = origins[game.units.find(unit)]
		_test_queue(game.units[0], start)
		game.units[0].position = origins[0]
		_test_queue(game.units[6], start)
		game.units[6].position = origins[6]
		_test_worker_diagonal(map, game.units[0])
		_test_group_click(ui, start)
		game.units[0].position = origins[0]
		_test_blocked(map, game.units[6], start)
		_test_melee_stop(game.units[6], game.units[8], start)
		await _test_offscreen_animation(ui, game.units[6], start)
	ui.queue_free()
	await process_frame
	print("rts_movement_test failures=", failures)
	quit(1 if failures else 0)


func _find_lane(map: RtsRegion) -> Vector3:
	var area := map.playable_cells.grow(-20)
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if map.is_free(Rect2i(x, y, 14, 3)):
				return map.cell_center(Vector2i(x + 2, y + 1))
	return Vector3.INF


func _move(unit: RtsUnit, goal: Vector3, queued := false) -> void:
	check(game.command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, 0, goal), queued), unit.kind + " move command")


func _marching(unit: RtsUnit) -> bool:
	# Fast infantry play the run clip for the same walk order.
	var clip := "run" if unit.kind in ["swordsman", "spearman", "archer"] else "walk"
	return unit._model.current_action == "walk" and unit._model.anim.current_animation == clip


func _test_worker_diagonal(map: RtsRegion, worker: RtsUnit) -> void:
	for y in range(20, 80):
		for x in range(20, 90):
			if not map.is_free(Rect2i(x, y, 9, 9)):
				continue
			worker.position = map.cell_center(Vector2i(x, y))
			worker.cargo_material = 24
			worker.material_kind = "wood"
			var goal := map.cell_center(Vector2i(x + 8, y + 8))
			_move(worker, goal)
			var ticks := 0
			var moving := true
			while not worker.orders.is_empty() and ticks < 400:
				var before := worker.position
				game.advance(Opening.STEP_SECONDS)
				moving = moving and worker.position.x > before.x and worker.position.z > before.z
				ticks += 1
			check(ticks == 365 and worker.position == goal, "Eight loaded diagonals in 365 ticks")
			check(moving, "Loaded diagonal advances on every tick")
			worker.clear_orders()
			worker.cargo_material = 0
			worker.material_kind = ""
			return
	check(false, "Need a clear diagonal in the city")


func _test_movement(unit: RtsUnit, start: Vector3) -> void:
	unit.position = start
	var goal := start + Vector3.RIGHT * 8
	_move(unit, goal)
	game.advance(DT)
	check(_marching(unit), unit.kind + " starts walking")
	for i in 100:
		game.advance(DT)
		if unit.orders.is_empty():
			break
	check(unit.orders.is_empty() and is_equal_approx(unit.position.x, goal.x), unit.kind + " arrives")
	# A second simulation tick can already have run the idle scan for enemies.
	check(unit._model.anim.current_animation == "idle" and unit.intent in ["", "闲置"], unit.kind + " idles on arrival")
	unit._model.anim.advance(0.3)
	check(unit._model.anim.current_animation == "idle" and unit._model.anim.is_playing(), unit.kind + " idle continues after blending")

	unit.position = start
	var forward := true
	for i in 100:
		var previous := unit.position.x
		_move(unit, goal)
		game.advance(DT)
		forward = forward and unit.position.x > previous and sin(unit.rotation.y) > 0.99
		if unit.orders.is_empty():
			break
	check(forward and is_equal_approx(unit.position.x, goal.x), unit.kind + " keeps moving forward on repeated clicks")

	unit.position = start
	_move(unit, goal)
	game.advance(DT)
	var before := unit.position.x
	_move(unit, goal + Vector3.RIGHT)
	game.advance(DT)
	check(unit.position.x > before, unit.kind + " retargets ahead without backtracking")
	before = unit.position.x
	_move(unit, start + Vector3.LEFT)
	game.advance(DT)
	check(unit.position.x < before and sin(unit.rotation.y) < -0.99, unit.kind + " turns on a real reversal")
	unit.clear_orders()
	check(unit._model.anim.current_animation == "idle", unit.kind + " stops immediately")


func _test_queue(unit: RtsUnit, start: Vector3) -> void:
	unit.position = start
	_move(unit, start + Vector3.RIGHT)
	_move(unit, start + Vector3.RIGHT * 6, true)
	check(unit.orders.size() == 2, unit.kind + " shift adds a waypoint")
	for i in 30:
		game.advance(DT)
		if unit.orders.size() == 1:
			break
	check(unit.orders.size() == 1 and _marching(unit), unit.kind + " keeps walking between waypoints")
	var active := unit.orders.front() as RtsOrder
	_move(unit, start + Vector3.LEFT, true)
	_move(unit, start + Vector3.RIGHT * 6.1)
	check(unit.orders.size() == 1 and unit.orders[0] == active, unit.kind + " same-cell click cancels only the queued tail")
	unit.clear_orders()


func _test_group_click(ui: Control, start: Vector3) -> void:
	var worker := game.units[0]
	var soldier := game.units[6]
	worker.cargo_material = 1
	worker.position = start + Vector3.LEFT
	soldier.position = start + Vector3.RIGHT
	ui._choose([worker, soldier] as Array[RtsUnit], false)
	var goal := game.maps[0].surface_position(start + Vector3.RIGHT * 8)
	game.center_camera(goal)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = game.camera().unproject_position(goal)
	var forward := true
	for i in 12:
		var a := worker.position.x
		var b := soldier.position.x
		ui._mouse(click)
		game.advance(DT)
		forward = forward and worker.position.x > a and soldier.position.x > b
	check(forward and worker._model.anim.current_animation == "carry_walk", "Repeated group right-clicks with loaded worker")
	# The porter needs 32 ticks per straight tile. Keep the soldier's
	# formation goal while waiting for the slower laden unit.
	for i in ceili(8 * 32 * game.STEP_SECONDS / DT):
		game.advance(DT)
		if worker.orders.is_empty() and soldier.orders.is_empty():
			break
	check(is_equal_approx(worker.position.x, goal.x - 1) and is_equal_approx(soldier.position.x, goal.x + 1),
			"Mixed group reaches its two formation slots")
	check(worker._model.anim.current_animation == "idle" and soldier._model.anim.current_animation == "idle",
			"Both units stop animating movement on arrival")
	worker.cargo_material = 0
	click.position = game.camera().unproject_position(start)
	ui._mouse(click)
	game.advance(DT)
	ui._stop()
	check(worker.orders.is_empty() and soldier.orders.is_empty() and worker._model.anim.current_animation == "idle"
			and soldier._model.anim.current_animation == "idle", "Stop command halts the whole selection")


func _test_blocked(map: RtsRegion, unit: RtsUnit, start: Vector3) -> void:
	unit.position = start
	var goal := start + Vector3.RIGHT * 7
	_move(unit, goal)
	game.advance(DT)
	var cell := map.world_to_cell(goal)
	var walls := [Rect2i(cell - Vector2i.ONE, Vector2i(3, 1)), Rect2i(cell + Vector2i(-1, 1), Vector2i(3, 1)),
			Rect2i(cell + Vector2i.LEFT, Vector2i.ONE), Rect2i(cell + Vector2i.RIGHT, Vector2i.ONE)]
	for wall in walls:
		map.occupy(wall, 1)
	_move(unit, goal)
	for i in 40:
		game.advance(DT)
		if unit.orders.is_empty():
			break
	check(unit.orders.is_empty() and unit.position.x < goal.x - 1 and unit._model.anim.current_animation == "idle",
			"Dynamic obstruction stops the walk")
	for wall in walls:
		map.occupy(wall, -1)


func _test_melee_stop(unit: RtsUnit, target: RtsUnit, start: Vector3) -> void:
	unit.position = start
	target.position = start + Vector3.RIGHT
	_move(unit, start + Vector3.RIGHT * 7)
	game.advance(DT)
	unit.cooldown = 0.5
	game.combat._fight(unit, target, DT, true)
	check(unit._model.anim.current_animation == "idle", "Melee unit waits in range without walking during cooldown")
	unit.clear_orders()


func _test_offscreen_animation(ui: Control, unit: RtsUnit, start: Vector3) -> void:
	var player := unit._model.anim
	unit.play("walk")
	player.advance(0.2)
	game.switch_view(1)
	ui._update_troop_animations()
	var phase := player.current_animation_position
	await process_frame
	check(not player.can_process() and player.is_playing() and player.current_animation_position == phase,
			"Hidden troop keeps its stride without evaluating the loop")
	check(game.units[0]._model.anim.can_process(), "Worker animation remains under the simulation clock")
	game.switch_view(0)
	game.center_camera(start)
	ui._update_troop_animations()
	check(player.can_process() and player.current_animation_position == phase, "Map switch keeps the same stride")
	await process_frame
	await process_frame
	check(player.current_animation_position != phase, "March resumes on returning to the city")
	game.switch_view(1)
	ui._update_troop_animations()
	unit.strike()
	ui._update_troop_animations()
	check(player.can_process() and player.current_animation == "attack", "Off-screen strikes retain their contact pose")
