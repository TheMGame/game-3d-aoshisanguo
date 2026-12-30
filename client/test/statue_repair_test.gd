extends "res://test/warehouse_test.gd"

const Repair := preload("res://scripts/rts/economy/statue_repair.gd")


func _steps(n: int) -> void:
	for i in n:
		game._advance_step(game.STEP_SECONDS)


func _settled(unit: RtsUnit, limit := 900) -> bool:
	for i in limit:
		if unit.orders.is_empty() and (unit.stone_pose == null or unit.stone_pose.rising <= 0.0):
			return true
		_steps(1)
	return false


func _play() -> void:
	var tiers := []
	tiers.resize(14)
	tiers.fill(0)
	for roll in 100:
		tiers[Repair.tier(roll) - 1] += 1
	check(tiers == [30,10,10,8,5,5,5,5,5,5,5,5,1,1], "Reward weights")
	var s := game.statues
	var key := "0/26"
	if not check(s.bodies.has(key) and not s.heads.has(key) and s.heads.size() == 1,
			"One outdoor head, no automatic prop next to Langzhong statues"):
		return
	var first: Node3D = s.heads["field/1"]
	check(first.get_meta("statue_map") == 1 and game.maps[1].is_open(game.maps[1].world_to_cell(first.position)), "Exterior land")
	s.tick(7 * Repair.DAY)
	check(s.heads.has("field/2") and not s.heads.has("field/1"), "Week two replenishes and retires one")
	var worker := game.spawn_unit("worker", 0, 0, Vector3(100.5,0,115.5))
	worker.home_city = 0
	var id := game.units.find(worker)
	var speed := worker.pace()
	for i in 4:
		s._ground(str(i), 0, Vector3(96.5 - i * 2,0,115.5))
	var head: Node3D = s.heads["0"]
	ui._choose([worker] as Array[RtsUnit], false)
	game.center_camera(head.position)
	await process_frame
	var screen := game.camera().unproject_position(head.position + Vector3.UP * 0.18)
	if not check(s.pick(screen) == head, "Ray picking"):
		return
	check(not s.assign(worker, s.bodies[key]), "Cannot restore empty-handed")
	check(game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE,0,Vector3(98.5,0,115.5))), "Move first")
	ui._context(screen, game.ground_point(screen), 0, true)
	if not check(worker.orders.size() == 2 and worker.orders[1].option == "0|", "Shift+right-click appends pickup"):
		return
	check(s.assign(worker, s.heads["1"], true) and s.assign(worker, s.heads["2"], true), "Queue three")
	check(not s.assign(worker, s.heads["3"], true) and worker.orders.size() == 4, "Projected load limit")
	for i in 210:
		_steps(1)
		if s.count(worker):
			break
	if not check(s.count(worker) == 1 and not head.visible and worker.stone_pose.rising > 0.0, "First lift"):
		return
	check(worker.pace() == speed - 1, "Transport load costs one pace")
	if not await _reload():
		return
	s = game.statues
	worker = game.units[id]
	if not check(s.count(worker) == 1 and worker.stone_pose.rising > 0 and worker.orders.size() == 2, "Restore during lift"):
		return
	if not check(_settled(worker) and s.count(worker) == 3, "Pick three and wait %s at %s" % [s.carrying,worker.position]):
		return
	check(worker.stone_pose._stones.size() == 3 and worker._model.props.CarryBasket.visible, "Two reserve stones in basket")
	check(not s.assign(worker, s.heads["3"]), "Cannot pick up a fourth")
	ui._switch(1)
	check(worker in ui.selected_units, "Retain porter on map switch")
	ui._switch(0)
	check(game.command(worker,RtsOrder.new(RtsOrder.Kind.MOVE,0,Vector3(97.5,0,115.5))), "Move loaded")
	_steps(28)
	check(worker._model.current_action == "carry_walk" and s.count(worker) == 3, "Loaded gait during move")
	var pose := worker.stone_pose
	var stone: Node3D = pose._stones.back()
	for bone in ["LeftHand", "RightHand"]:
		var rig := worker._model.skeleton
		var wrist := rig.get_bone_global_pose(rig.find_bone(bone)).origin
		check(wrist.distance_to(stone.position) < 0.25 and (wrist.x > stone.position.x) == (bone == "LeftHand"), "Palm contact " + bone)
	check(s.assign(worker, s.bodies[key]), "Deliver by explicit order")
	var current := worker.orders[0]
	_steps(5)
	check(s.assign(worker, s.bodies[key]) and worker.orders[0] == current and s.count(worker) == 3, "Repeat target preserves cargo and route")
	if not await _reload():
		return
	s = game.statues
	worker = game.units[id]
	check(s.count(worker) == 3 and worker.orders[0].option == "|" + key, "Restore full in transit")
	var gold := game.treasury
	var count := game.units.size()
	if not check(_settled(worker) and s.count(worker) == 2 and s.completed.get(key) == "2", "Only one stone consumed"):
		return
	var statue: Node3D = s.bodies[key]
	check(statue.has_node("RestoredHead") and not s.assign(worker, statue), "No duplicate restoration")
	check(game.units.size() > count or game.treasury > gold, "Award granted")
	var duration: int = s.days_left[key]
	check(duration >= 30 and duration <= 39, "30..39 days")
	for day in 29:
		s.tick((day + 1) * Repair.DAY)
	check(s.days_left[key] == duration - 29, "Day 29")
	if not await _reload():
		return
	s = game.statues
	worker = game.units[id]
	check(s.days_left[key] == duration - 29 and s.count(worker) == 2 and not s.heads.has("2"), "Timer and two unused stones restored")
	for day in range(30, duration):
		s.tick(day * Repair.DAY)
	check(s.days_left[key] == 1, "Last protected day")
	s.tick(duration * Repair.DAY)
	check(not s.completed.has(key) and not s.bodies[key].has_node("RestoredHead"), "Expiry restores broken state")
	check(s.assign(worker, s.bodies[key]) and _settled(worker) and s.count(worker) == 1, "Same statue can be restored again")
	check(s.assign(worker, s.bodies["0/24"]) and _settled(worker) and s.count(worker) == 0, "Third stone to a different body")
	_steps(24)
	check(worker.stone_pose == null and s.completed.size() == 2, "Hands release after last delivery")
	check(s.assign(worker, s.heads["3"]) and _settled(worker), "Pick after depletion")
	check(game.abandon_work(worker) and s.count(worker) == 0 and s.heads["3"].visible, "Explicit abandon drops the object")
	check(worker.position.distance_to(s.heads["3"].position) < 2.0, "Drop near carrier")
	var pool := game.inns.pool.duplicate()
	game.inns.pool.clear()
	gold = game.treasury
	s._reward(worker, 14)
	check(game.treasury - gold == 666, "No eligible officer awards 666")
	s._reward(worker, 13)
	check(game.treasury - gold == 666 + 888, "Direct lucky roll still awards 888")
	game.inns.pool.assign(pool)
	count = game.units.size()
	s._reward(worker, 14)
	check(game.units.size() == count + 1 and game.units.back().kind == "general", "Eligible officer joins")
	if not check(s.assign(worker, s.heads["3"]) and _settled(worker), "Reclaim dropped stone"):
		return
	worker.alive = false
	s.reconcile()
	check(not s.carrying.has(worker) and s.heads["3"].visible and worker.stone_pose == null, "Death drops once and cleans rig")
	_test_legacy_and_boundaries()


func _test_legacy_and_boundaries() -> void:
	var s := game.statues
	s._clear_world()
	var worker := game.spawn_unit("worker", 0, 0, Vector3(95.5, 0, 115.5))
	var other := game.spawn_unit("worker", 0, 0, Vector3(93.5, 0, 115.5))
	var id := game.units.find(worker)
	var resolve := func(index: int): return game.units[index]
	var lookup := func(unit: RtsUnit): return game.units.find(unit)
	worker.orders.append(RtsOrder.new(RtsOrder.Kind.STATUE, 0, worker.position, null, "0/24|0/24"))
	other.orders.append(RtsOrder.new(RtsOrder.Kind.STATUE, 0, other.position, null, "0/25|0/25"))
	var old := {"completed":{"0/26":"0/26"}, "loads":{id:"0/24"}}
	if not check(s.restore(old, resolve), "Import older one-order slots"):
		return
	check(s.count(worker) == 1 and worker.orders.size() == 1 and worker.orders[0].option == "|0/24",
			"Old porter keeps the stone and delivery")
	check(other.orders.size() == 2 and other.orders[0].option == "0/25|" and other.orders[1].option == "|0/25",
			"Uncollected legacy pairs become a two-part job")
	check(s.days_left["0/26"] == 30, "Old completions receive a finite lifetime")
	var snapshot := s.save(lookup)
	var bad := snapshot.duplicate(true)
	bad.loads[game.units.find(other)] = ["0/24"]
	check(not s.restore(bad, resolve), "Reject the same stone in two inventories")
	check(s.restore(snapshot, resolve) and s.count(worker) == 1, "In-place reload has exactly one owner")
	s._finish("0/25", "expired/sample", 39)
	for day in range(1, 41):
		s.tick(day * Repair.DAY)
		if day in [29, 30, 38, 39, 40]:
			check(s.completed.has("0/26") == (day < 30) and s.completed.has("0/25") == (day < 39),
					"Duration boundary at day %d" % day)
