extends RefCounted
## Statue reward horses stay in the world and carry their own cargo.
const GOODS := preload("res://scripts/rts/economy/market.gd").GOODS
const LOAD := 100
const LIMIT := 5
const RETURN := "pack_return"
const FOLLOW := "pack_follow"


## 47A468–47A64B. The worker receives two loaded horses and starts
## towards the arch of the city where the repairer was registered.
static func bind_load(worker: RtsUnit, horse: RtsUnit, material: String) -> void:
	if material in GOODS and horse.pack_goods.is_empty() and can_take(worker, horse):
		horse.pack_goods = material
		lead(worker, horse)


static func can_take(worker: RtsUnit, horse: RtsUnit) -> bool:
	return worker.kind == "worker" and worker.mount == null and worker.on_ground() and worker.pack_horses.size() < LIMIT \
			and horse.kind == "horse" and horse.on_ground() and horse.side == worker.side and horse.pack_leader == null


static func lead(worker: RtsUnit, horse: RtsUnit) -> void:
	horse.clear_orders()
	horse.pack_leader = worker
	worker.pack_horses.append(horse)
	if worker.orders.is_empty():
		worker.orders.append(RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, worker.home_city, Vector3.ZERO, null, RETURN))
		worker.intent = "运马回城"


static func unbind(horse: RtsUnit) -> void:
	if is_instance_valid(horse.pack_leader):
		horse.pack_leader.pack_horses.erase(horse)
	horse.pack_leader = null
	if not horse.orders.is_empty() and horse.orders[0].option == FOLLOW:
		horse.clear_orders()
	horse.intent = "载货待领" if not horse.pack_goods.is_empty() else ""


static func release(worker: RtsUnit) -> void:
	for horse: RtsUnit in worker.pack_horses.duplicate():
		unbind(horse)


static func loaded(worker: RtsUnit) -> bool:
	for horse in worker.pack_horses:
		if horse.alive and not horse.pack_goods.is_empty():
			return true
	return false


static func _gap(game: RtsMatch, a: RtsUnit, b: RtsUnit) -> int:
	if a.map_index != b.map_index:
		return 999
	var region := game.maps[a.map_index]
	return floori(region.world_to_cell(a.position).distance_to(region.world_to_cell(b.position)))


## 444E60–445264. The first horse follows the worker, subsequent
## horses follow their predecessor. A separated train waits to regroup.
static func follow(game: RtsMatch, horse: RtsUnit, delta: float, gate: Variant) -> void:
	var leader: RtsUnit = horse.pack_leader
	if not is_instance_valid(leader) or not leader.on_ground() or leader.side != horse.side:
		unbind(horse)
		return
	var i: int = leader.pack_horses.find(horse)
	var ahead: RtsUnit = leader if i <= 0 else leader.pack_horses[i - 1]
	horse.intent = "随行"
	if ahead.map_index != horse.map_index or (gate != null and (gate.wall.is_exterior(horse.position) != gate.wall.is_exterior(ahead.position)
			or (not horse.orders.is_empty() and horse.orders[0].passing_gate))):
		if horse.orders.is_empty() or horse.orders[0].map_index != ahead.map_index:
			horse.clear_orders()
			horse.orders.append(RtsOrder.new(RtsOrder.Kind.MOVE, ahead.map_index, ahead.position, null, FOLLOW))
		horse.orders[0].point = ahead.position
		if ahead.map_index != horse.map_index:
			game._travel(horse, horse.orders[0], delta)
			return
		if gate.approach_gate(horse, horse.orders[0], delta):
			return
	if not horse.orders.is_empty():
		horse.clear_orders()
	if _gap(game, ahead, horse) <= 2:
		horse.play("idle")
		return
	var region := game.maps[horse.map_index]
	horse.walk(region, region.world_to_cell(ahead.position), delta)


## 44B62B–44B75F, 44C693, 44A690, 4755F0. Use the arch's walkable
## 3D entrance in place of sprite joint 10. Only a completed handover
## changes city stocks. The horses can still be selected individually.
static func deliver(game: RtsMatch, worker: RtsUnit, order: RtsOrder, delta: float, gate: Variant) -> void:
	var arch := game.first_building("arch", worker.home_city, worker.side)
	if arch == null or not loaded(worker) or not game.stocks.has(worker.home_city):
		worker.finish_order()
		return
	order.point = arch.position
	order.target = arch
	order.map_index = arch.map_index
	if worker.map_index == arch.map_index and gate != null and gate.approach_gate(worker, order, delta):
		return
	var ahead := worker
	for horse in worker.pack_horses:
		if _gap(game, ahead, horse) > 6:
			worker.intent = "等候货马"
			worker.play("idle")
			return
		ahead = horse
	worker.intent = "运马回城"
	if worker.map_index != arch.map_index:
		game._travel(worker, order, delta)
		return
	var region := game.maps[worker.map_index]
	var goal := worker.approach_goal
	if not region.is_open(goal):
		goal = game.economy._delivery_cell(region, worker.position, arch, [], worker)
		worker.approach_goal = goal
	if goal == Vector2i(-1, -1):
		game.blocked(worker)
		return
	if floori(region.world_to_cell(worker.position).distance_to(goal)) > 4:
		if worker.walk(region, goal, delta) == RtsUnit.Walk.BLOCKED:
			game.blocked(worker)
		return
	var total := 0
	for horse in worker.pack_horses:
		if horse.alive and horse.side == worker.side and horse.pack_goods in GOODS:
			game.stocks[worker.home_city].add(horse.pack_goods, LOAD)
			horse.pack_goods = ""
			total += LOAD
	worker.finish_order()
	if worker.side == 0:
		game.notice.emit("货马已交回 %d 份物资。" % total)


## Match unit indices keep the lead order even after reattaching an
## orphaned horse. The material remains with the horse when released.
static func capture(game: RtsMatch) -> Array:
	var rows := []
	for worker in game.units:
		if worker.pack_horses.is_empty() or not worker.alive:
			continue
		for horse in worker.pack_horses:
			if horse.alive and horse.side == worker.side:
				rows.append([game.units.find(horse), game.units.find(worker), horse.pack_goods])
	for horse in game.units:
		if horse.alive and not horse.pack_goods.is_empty() and (not is_instance_valid(horse.pack_leader)
				or not horse.pack_leader.alive or horse.pack_leader.side != horse.side):
			rows.append([game.units.find(horse), -1, horse.pack_goods])
	return rows


static func valid(rows: Variant, units: Array) -> bool:
	if not rows is Array:
		return false
	var seen := {}
	var counts := {}
	for pair in rows:
		if not pair is Array or pair.size() != 3 or not pair[0] is int or not pair[1] is int or not pair[2] is String \
				or pair[0] < 0 or pair[0] >= units.size() or seen.has(pair[0]) or pair[1] < -1 or pair[1] >= units.size() \
				or (pair[2] not in GOODS and (pair[2] != "" or pair[1] < 0)):
			return false
		seen[pair[0]] = true
		var horse: Dictionary = units[pair[0]]
		if horse.kind != "horse" or not horse.alive:
			return false
		if pair[1] >= 0:
			var worker: Dictionary = units[pair[1]]
			counts[pair[1]] = counts.get(pair[1], 0) + 1
			if worker.kind != "worker" or not worker.alive or worker.side != horse.side or worker.has("mount") \
					or counts[pair[1]] > LIMIT:
				return false
	return true


static func restore(game: RtsMatch, rows: Array) -> void:
	for pair in rows:
		var horse := game.units[pair[0]]
		horse.pack_goods = pair[2]
		if pair[1] >= 0:
			horse.pack_leader = game.units[pair[1]]
			horse.pack_leader.pack_horses.append(horse)
