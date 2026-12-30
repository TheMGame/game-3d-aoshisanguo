extends RefCounted
## 41C940 / 41DEF0. Only the active order owns a payment.
const LIMIT := 10
const Pack := preload("res://scripts/rts/economy/pack_horses.gd")
const WORK := 10000
const COST := {"gold": 40, "grain": 25, "wood": 10}
const WAR_COST := {"gold": 60, "grain": 37, "wood": 15}


static func available(game: RtsMatch, site: RtsStructure) -> bool:
	return not game.finished and not game.paused and is_instance_valid(site) and site.side == 0 \
			and site.kind == "stable" and site.is_complete() and site in game.structures and game.config.units.has("horse")


static func enqueue(game: RtsMatch, site: RtsStructure, war: bool) -> bool:
	if not available(game, site) or site.queue.size() >= LIMIT:
		return false
	if war and not game.research.has_horse_manual():
		game.notice.emit("请先在翰林院研究马经。")
		return false
	site.queue.append({"war": war, "paid": false, "work": 0})
	return true


static func cancel(game: RtsMatch, site: RtsStructure, index: int) -> bool:
	if not available(game, site) or index < 0 or index >= site.queue.size():
		return false
	var job := site.queue[index]
	site.queue.remove_at(index)
	if job.paid:
		game.refund(site.map_index, WAR_COST if job.war else COST)
	return true


static func advance(game: RtsMatch, site: RtsStructure) -> void:
	if site.queue.is_empty() or not available(game, site):
		return
	var rate := 10
	for worker: RtsUnit in site.reserved_jobs:
		if worker.alive and worker.indoors and worker.assigned == site:
			rate += worker.labor_level
	if rate == 10:
		return
	var head := site.queue[0]
	if not head.paid:
		head.paid = game.pay(site.map_index, WAR_COST if head.war else COST)
		return
	@warning_ignore("integer_division")
	rate += 10 * game.research.modifier(7) / 100
	head.work = mini(WORK, head.work + rate)
	if head.work < WORK:
		return
	var region := game.maps[site.map_index]
	var taken: Array[Vector2i] = []
	for other in game.units:
		if other.map_index == site.map_index and other.on_ground():
			taken.append(region.world_to_cell(other.position))
	var cell := region.reachable_contact(site.occupied, game._spawn_point(site), taken, site.areas)
	if cell == Vector2i(-1, -1):
		return
	site.queue.pop_front()
	if site.repeat_recruit:
		enqueue(game, site, head.war)
	var horse := game.spawn_unit("horse", site.side, site.map_index, region.cell_center(cell))
	if head.war:
		horse.set_warhorse(game.config.profiles["MODEL-185"])
	game.unit_ready.emit(horse)
	game._send_to_rally(site, horse)


static func accepts(rider: RtsUnit, horse: RtsUnit) -> bool:
	if is_instance_valid(horse) and not horse.pack_goods.is_empty():
		return Pack.can_take(rider, horse) and rider.map_index == horse.map_index
	return rider.summon_id < 0 and is_instance_valid(horse) and horse.kind == "horse" and horse.on_ground() and rider.on_ground() \
			and rider.side == horse.side and rider.map_index == horse.map_index and rider.mount == null \
			and (rider.kind == "worker" or (rider.kind in RtsUnit.MILITARY and rider.kind not in RtsUnit.ENGINES))


static func approach_mount(game: RtsMatch, rider: RtsUnit, horse: RtsUnit, delta: float) -> void:
	if not accepts(rider, horse):
		rider.finish_order()
		return
	rider.intent = "牵马" if rider.kind == "worker" else "上马"
	var region := game.maps[rider.map_index]
	var cell := region.world_to_cell(horse.position)
	if game._flat_distance(rider.position, horse.position) > 1.45 or not region.clear_shot(rider.position, horse.position, Rect2i(cell, Vector2i.ONE)):
		if rider.walk(region, cell, delta) == RtsUnit.Walk.BLOCKED:
			game.blocked(rider)
		return
	if not horse.pack_goods.is_empty():
		rider.finish_order()
		Pack.lead(rider, horse)
		return
	if horse.pack_leader != null:
		Pack.unbind(horse)
	if not rider.pack_horses.is_empty():
		Pack.release(rider)
	horse.clear_orders()
	horse.select(false)
	# Keep the same unit ID and remaining HP. Off-map mounts never take an independent turn.
	horse.alive = false
	horse.hide()
	rider.set_mount(horse)
	rider.finish_order()


static func release(game: RtsMatch, rider: RtsUnit, forced := false) -> bool:
	if game.paused or game.finished or (not forced and rider.side != 0) or rider.mount == null or not rider.on_ground():
		return false
	var region := game.maps[rider.map_index]
	var taken: Array[Vector2i] = []
	for other in game.units:
		if other.map_index == rider.map_index and other.on_ground():
			taken.append(region.world_to_cell(other.position))
	var cell := region.reachable_contact(Rect2i(region.world_to_cell(rider.position), Vector2i.ONE), rider.position, taken)
	if cell == Vector2i(-1, -1):
		if not forced:
			game.notice.emit("周围没有空地可以放马。")
		return false
	var horse := rider.mount
	rider.set_mount(null)
	horse.return_to_map(region, rider.map_index, region.cell_center(cell))
	return true
