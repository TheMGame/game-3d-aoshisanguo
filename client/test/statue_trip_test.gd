extends "res://test/warehouse_test.gd"


func _play() -> void:
	var s := game.statues
	var worker := game.spawn_unit("worker", 0, 0, Vector3(96.5, 0, 115.5))
	worker.home_city = 0
	ui._choose([worker] as Array[RtsUnit], false)
	ui._switch(1)
	if not check(worker in ui.selected_units, "An idle worker can be sent out directly"):
		return
	var head: Node3D = s.heads["field/1"]
	game.center_camera(head.position)
	await process_frame
	var screen := game.camera().unproject_position(head.position + Vector3.UP * 0.18)
	ui._context(screen, game.ground_point(screen), 1, false)
	if not check(not worker.orders.is_empty() and worker.orders[0].option == "field/1|", "Right-click outdoor head"):
		return
	ui._switch(0)
	check(worker in ui.selected_units, "Keep selection to queue delivery")
	var statue: Node3D = s.bodies["0/26"]
	game.center_camera(statue.position)
	await process_frame
	screen = game.camera().unproject_position(statue.position + Vector3.UP * 1.6)
	ui._context(screen, game.ground_point(screen), 0, true)
	if not check(worker.orders.size() == 2 and worker.orders[1].option == "|0/26", "Shift+right-click indoor statue"):
		return
	var left := false
	var picked := false
	var entered := false
	var id := game.units.find(worker)
	for step in 12500:
		game._advance_step(game.STEP_SECONDS)
		if worker.map_index == 1:
			left = true
			if not picked and s.count(worker) == 1 and worker.stone_pose.rising <= 0:
				picked = true
				if not await _reload():
					return
				worker = game.units[id]
				s = game.statues
				check(worker.map_index == 1 and s.count(worker) == 1 and worker.orders.size() == 1, "Carry across reload")
		elif picked and s.count(worker) == 1:
			entered = true
		if step % 350 == 0:
			print("Trip ",step," ",worker.map_index," ",worker.position," ",worker.intent)
		if worker.orders.is_empty():
			break
	check(left and picked and entered, "Cross city gate in both directions")
	check(s.completed.get("0/26") == "field/1" and not s.heads.has("field/1") and s.count(worker) == 0, "Deliver original exterior head")
