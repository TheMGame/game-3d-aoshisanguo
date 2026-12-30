extends SceneTree
## Godot --headless --path client --script res://test/skirmish_patrol_test.gd

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
var game: Opening
var ui: Control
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
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 2, "ai": 1, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	await _exercise()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish patrol and siege stance: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _street() -> Vector2i:
	var region := game.maps[0]
	var rect := region.playable_cells.grow(-3)
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x - 8):
			var start := Vector2i(x, y)
			if range(9).all(func(i): return region.is_open(start + Vector2i.RIGHT * i)):
				return start
	return Vector2i(-1, -1)


func _exercise() -> void:
	var region := game.maps[0]
	var cell := _street()
	if not check(cell.x >= 0, "Open street for patrol"):
		return
	var home := region.cell_center(cell)
	var middle := region.cell_center(cell + Vector2i.RIGHT * 4)
	var end := region.cell_center(cell + Vector2i.RIGHT * 8)
	var soldier := game.spawn_unit("swordsman", 0, 0, home)
	var leader: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 0).front()
	var worker: RtsUnit = game.units.filter(func(u): return u.kind == "worker" and u.side == 0).front()
	check(game.command(leader, RtsOrder.new(RtsOrder.Kind.PATROL, 0, middle)), "General patrol allowed")
	leader.clear_orders()
	check(not game.command(worker, RtsOrder.new(RtsOrder.Kind.PATROL, 0, end)), "Workers cannot patrol")
	check(not game.command(soldier, RtsOrder.new(RtsOrder.Kind.PATROL, 1, end)), "Disallow cross-map patrol")
	ui._choose([soldier] as Array[RtsUnit], false)
	ui._refresh_text()
	var buttons: Array = ui._command_row.get_children().filter(func(b): return b.get_meta("caption", "") == "巡逻")
	if not check(not buttons.is_empty(), "Soldier patrol command visible"):
		return
	check(buttons[0].get_meta("hotkey", "") == "P", "Displayed shortcut matches the default patrol key")
	buttons[0].pressed.emit()
	check(ui.order_mode == "patrol", "Click enters patrol mode")
	ui._send_patrol(middle, true)
	ui._send_patrol(end, true)
	if not check(soldier.orders.size() == 1 and soldier.orders[0].patrol_path == [end, home], "Shift adds a waypoint before return leg"):
		return
	for target in [end, home, middle]:
		for i in 150:
			game._tick_unit(soldier, 0.1)
			if soldier.orders.is_empty() or soldier.orders[0].point == target:
				break
		check(not soldier.orders.is_empty() and soldier.orders[0].point == target, "Cycle to %s" % target)
	for i in 150:
		game._tick_unit(soldier, 0.1)
		if soldier.orders[0].point == end:
			break
	var extra := region.cell_center(cell + Vector2i.RIGHT * 2)
	ui._send_patrol(extra, true)
	check(soldier.orders[0].point == end and soldier.orders[0].patrol_path == [extra, home, middle],
			"An additional point during the second leg belongs before the original return point")
	ui._stop()
	check(soldier.orders.is_empty() and ui.order_mode == "", "Stop releases patrol")
	var key := InputEventKey.new()
	key.keycode = KEY_P
	key.pressed = true
	ui._key(key)
	check(ui.order_mode == "patrol", "Patrol hotkey")
	ui._send_patrol(end, false)
	var machines: Array[RtsUnit] = []
	for kind: String in RtsUnit.ARTILLERY:
		var engine := game.spawn_unit(kind, 0, 0, middle)
		machines.append(engine)
		check(not game.command(engine, RtsOrder.new(RtsOrder.Kind.PATROL, 0, end)), kind + " cannot patrol")
	ui._choose([machines[0]] as Array[RtsUnit], false)
	ui._refresh_text()
	check(ui._command_row.get_children().any(func(b): return b.get_meta("caption", "") == "进攻"),
			"Single artillery selection offers stance controls")
	ui._choose(machines, false)
	ui.battle_panel.choose_stance(RtsUnit.Stance.MANUAL)
	var enemy := game.spawn_unit("spearman", 1, 0, soldier.position + Vector3(1, 0, 0))
	game._tick_unit(soldier, 0.1)
	check(soldier.transient_target == enemy and soldier.orders[0].point == end, "Patrol interrupts to fight")
	for unit in machines:
		game._tick_unit(unit, 0.1)
		check(unit.transient_target == null and unit.intent == "手动", "Manual artillery does not fire")
		unit.set_stance(RtsUnit.Stance.ATTACK)
		game._tick_unit(unit, 0.1)
		check(unit.transient_target == enemy, "Offensive artillery acquires enemies")
		unit.set_stance(RtsUnit.Stance.REST)
		game._tick_unit(unit, 0.1)
		check(unit.transient_target == null and unit.intent == "休息", "Resting artillery stops")
		unit.set_stance(RtsUnit.Stance.GUARD)
	game.combat._hit(enemy, 20000, false, 0, Vector3.INF, "swordsman", soldier)
	game._tick_unit(soldier, 0.1)
	check(soldier.transient_target == null and soldier.intent == "巡逻", "Patrol resumes after combat")
	await process_frame
	var index := game.units.find(soldier)
	var engine_index := game.units.find(machines[0])
	var data := Snapshot.new().capture(ui)
	if not check(Snapshot.valid(data), "Valid patrol snapshot"):
		return
	var broken := data.duplicate(true)
	broken.units[index].orders[0].patrol_path.clear()
	check(not Snapshot.valid(broken), "Empty patrol return leg refused")
	if not check(Snapshot.new().restore(ui, data), "Restore match"):
		return
	var restored := game.units[index]
	check(restored.orders[0].point == end and restored.orders[0].patrol_path == [middle], "Patrol leg restored")
	check(game.units[engine_index].stance == RtsUnit.Stance.GUARD and game.units[engine_index].guard_map == 0,
			"Artillery guard origin restored")
	game.command(restored, RtsOrder.new(RtsOrder.Kind.MOVE, 0, extra))
	game.command(restored, RtsOrder.new(RtsOrder.Kind.PATROL, 0, end), true)
	game.command(restored, RtsOrder.new(RtsOrder.Kind.PATROL, 0, home), true)
	for i in 150:
		game._tick_unit(restored, 0.1)
		if restored.orders.size() == 1:
			break
	# The move can end at a nearby formation slot.
	var post := restored.position
	game._tick_unit(restored, 0.1)
	check(post.distance_to(extra) < 1.0 and restored.orders.size() == 1 and restored.orders[0].patrol_path == [home, post],
			"Patrol begins at the end of a queued move")
