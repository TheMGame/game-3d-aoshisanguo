extends "res://test/warehouse_test.gd"

const Repair := preload("res://scripts/rts/economy/statue_repair.gd")


func _play() -> void:
	var tiers := []
	tiers.resize(14)
	tiers.fill(0)
	for roll in 100:
		tiers[Repair.tier(roll) - 1] += 1
	check(tiers == [30,10,10,8,5,5,5,5,5,5,5,5,1,1], "Reward weights")
	var key := "0/26"
	if not check(game.statues.bodies.has(key) and game.statues.heads.has(key), "Langzhong statue and head"):
		return
	var head: Node3D = game.statues.heads[key]
	var region := game.maps[0]
	var pos := head.global_position
	var start := region.nearest_open(pos, pos)
	if not check(start.x >= 0, "Reachable head " + str([pos, start])):
		return
	var worker := game.spawn_unit("worker", 0, 0, region.cell_center(start))
	var id := game.units.find(worker)
	ui._choose([worker] as Array[RtsUnit], false)
	game.center_camera(pos)
	await process_frame
	var screen := game.camera().unproject_position(pos + Vector3(0.3,0.2,0))
	if not check(game.statues.pick(screen) != null, "Ray picking"):
		return
	ui._context(screen, game.ground_point(screen), 0, false)
	if not check(not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.STATUE, "Order repair"):
		return
	for step in 200:
		game._advance_step(game.STEP_SECONDS)
		if game.statues.carrying.has(worker):
			break
	if not check(not head.visible and game.statues.carrying.has(worker), "Pick up"):
		return
	worker.clear_orders()
	game._advance_step(game.STEP_SECONDS)
	await process_frame
	check(head.visible and not game.statues.carrying.has(worker), "Return unfinished head on cancel")
	check(game.statues.assign(worker, head), "Restart")
	for step in 200:
		game._advance_step(game.STEP_SECONDS)
		if game.statues.carrying.has(worker):
			break
	if not await _reload():
		return
	worker = game.units[id]
	check(game.statues.carrying.has(worker) and not game.statues.heads[key].visible, "Restore in transit")
	var gold := game.treasury
	var count := game.units.size()
	for step in 500:
		game._advance_step(game.STEP_SECONDS)
		if worker.orders.is_empty():
			break
	if not check(game.statues.completed.size() == 1 and worker.orders.is_empty(), "Repair completes " + str([worker.position,worker.intent])):
		return
	var statue: Node3D = game.statues.bodies[game.statues.completed.keys()[0]]
	check(statue.has_node("RestoredHead") and not game.statues.assign(worker, statue), "No duplicate restoration")
	check(game.units.size() > count or game.treasury > gold, "Award granted")
	if not await _reload():
		return
	check(game.statues.completed.size() == 1 and game.statues.carrying.is_empty() and not game.statues.heads[key].visible, "Restore completed state")
