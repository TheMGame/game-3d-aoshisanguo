extends "res://test/warehouse_test.gd"

const Pack := Opening.PackHorses
const Snapshot := preload("res://scripts/rts/save/match_state.gd")


func _tick(n: int) -> void:
	for i in n:
		game._advance_step(game.STEP_SECONDS)


func _arrive(worker: RtsUnit, limit := 2200) -> bool:
	for i in limit:
		if worker.orders.is_empty():
			break
		_tick(1)
	var done := worker.orders.is_empty() and not Pack.loaded(worker)
	if not done:
		print("Delivery stopped at ", worker.position, " goal ", worker.approach_goal, " state ", worker.intent)
		for horse in worker.pack_horses:
			print("Horse at ", horse.position, " goal ", horse._goal, " state ", horse.intent)
	return done


func _play() -> void:
	_tick(1)
	var repairer := game.units[0]
	var spot := game.maps[0].cell_center(Vector2i(97, 115))
	var index := game.units.size()
	game.random_state = 27
	game.statues._reward(repairer, 4, spot)
	if not check(game.units.size() == index + 3, "One worker with two pack horses"):
		return
	var worker := game.units[index]
	var a := game.units[index + 1]
	var b := game.units[index + 2]
	check(worker.kind == "worker" and worker.mount == null and worker.pack_horses == [a, b]
			and worker.orders.front().option == Pack.RETURN, "Starts towards the arch without mounting")
	check(a.pack_goods == "wood" and b.pack_goods == "iron" and game.random_state == 3426421313,
			"Direction, breed and cargo drawn in order for each horse")
	check(not game.Stable.accepts(repairer, a), "Cannot ride or reassign a loaded follower")
	var before := game.stocks[0].amounts.duplicate()
	var start_a := a.position
	var start_b := b.position
	ui._choose([a] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	_tick(180)
	check(a.position != start_a and b.position != start_b and worker.orders.size() == 1,
			"The horses walk under their own power")
	check(game.stocks[0].count("wood") == before.wood and game.stocks[0].count("iron") == before.iron,
			"Nothing credited while in the field")
	ui._choose([worker] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	var data := Snapshot.new().capture(ui)
	check(Snapshot.valid(data), "Mounted and pack animals have separate save records")
	var bad := data.duplicate(true)
	bad.pack_horses.append(bad.pack_horses.front())
	check(not Snapshot.valid(bad), "Reject a duplicated cargo horse")
	bad = data.duplicate(true)
	bad.pack_horses[0][2] = "gold"
	check(not Snapshot.valid(bad), "Reject cargo outside the six stock types")
	bad = data.duplicate(true)
	bad.pack_horses[1][1] = index + 1
	check(not Snapshot.valid(bad) and not Snapshot.new().restore(ui, bad),
			"Reject a horse as the human leader before replacing the world")
	if not await _reload():
		return
	worker = game.units[index]
	a = game.units[index + 1]
	b = game.units[index + 2]
	check(worker.pack_horses == [a, b] and a.pack_leader == worker and b.pack_leader == worker
			and a.pack_goods == "wood" and b.pack_goods == "iron", "Delivery resumes with the same team")
	worker.clear_orders()
	ui._choose([worker] as Array[RtsUnit], false)
	ui._return_cargo()
	check(not worker.orders.is_empty() and worker.orders.front().option == Pack.RETURN, "Return button resumes a stopped team")
	if not check(_arrive(worker), "Deliver via the arch at " + str(worker.position)):
		return
	check(game.stocks[0].count("wood") == before.wood + 100 and game.stocks[0].count("iron") == before.iron + 100,
			"Each horse unloads 100 of its resource")
	_tick(10)
	check(game.stocks[0].count("iron") == before.iron + 100 and a.pack_goods == "" and b.pack_goods == "",
			"Unloading clears cargo exactly once")
	check(game.Stable.accepts(game.units[5], a), "An empty horse can be mounted normally")
	Pack.release(worker)
	Pack.bind_load(worker, a, "wood")
	worker.alive = false
	_tick(1)
	check(a.pack_leader == null and a.pack_goods == "wood" and not game.Stable.accepts(game.units[5], a),
			"Leader loss leaves the cargo on the animal")
	var next := game.spawn_unit("worker", 0, 0, a.position)
	check(game.command(next, RtsOrder.new(RtsOrder.Kind.MOUNT, 0, a.position, a)), "Another worker can lead the orphan")
	_tick(1)
	check(a.pack_leader == next and next.mount == null, "Joining a pack horse keeps both units in the world")
	check(_arrive(next) and game.stocks[0].count("wood") == before.wood + 200,
			"The recovered load reaches the same store")
	_cross_map()


func _cross_map() -> void:
	var spawn: Vector3 = game._gate_posts[0].outside
	var leader := game.spawn_unit("worker", 0, 1, spawn)
	leader.home_city = 0
	var a := game.spawn_unit("horse", 0, 1, spawn + Vector3.RIGHT)
	var b := game.spawn_unit("horse", 0, 1, spawn + Vector3.RIGHT * 2)
	Pack.bind_load(leader, a, "wood")
	Pack.bind_load(leader, b, "wood")
	var before := game.stocks[0].count("wood")
	check(_arrive(leader, 4200) and a.map_index == 0 and b.map_index == 0
			and game.stocks[0].count("wood") == before + 200,
			"Cross the field border and the friendly gate with two matching loads")
