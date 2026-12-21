extends RefCounted
## Each order owns its payment. The first card alone advances on the match clock.

const CAPACITY := 10
const UNIT := "ballista"


static func _operational(game: RtsMatch, site: RtsStructure) -> bool:
	return not game.paused and not game.finished and is_instance_valid(site) and site.side == 0 \
			and site.kind == "arsenal" and site.is_complete() and site in game.structures \
			and game.config.units.has(UNIT)


static func enqueue(game: RtsMatch, site: RtsStructure) -> bool:
	if not _operational(game, site):
		return false
	if site.queue.size() >= CAPACITY:
		game.notice.emit("兵器厂的制造队列已满。")
		return false
	var stats: Dictionary = game.config.units[UNIT]
	var cost: Dictionary = stats.cost.duplicate()
	var seconds := float(stats.seconds)
	if not game.pay(site.map_index, cost):
		game.notice.emit("制造弩车" + game._missing_materials(site.map_index, cost) + "。")
		return false
	site.queue.append({"kind": UNIT, "cost": cost, "duration": seconds, "remaining": seconds})
	game.notice.emit("弩车已加入制造队列（%d/%d）。" % [site.queue.size(), CAPACITY])
	return true


static func cancel(game: RtsMatch, site: RtsStructure, index := -1) -> bool:
	if not _operational(game, site) or site.queue.is_empty():
		return false
	if index == -1:
		index = site.queue.size() - 1
	if index < 0 or index >= site.queue.size():
		return false
	var job := site.queue[index]
	site.queue.remove_at(index)
	game.refund(site.map_index, job.cost)
	game.notice.emit("已撤销一辆弩车，退回全部制造费用。")
	return true


static func progress(site: RtsStructure) -> float:
	if site.queue.is_empty():
		return 0.0
	var head := site.queue[0]
	return clampf(1.0 - float(head.remaining) / float(head.duration), 0.0, 1.0)


static func advance(game: RtsMatch, site: RtsStructure, delta: float) -> void:
	if site.queue.is_empty() or not _operational(game, site) or delta <= 0.0:
		return
	var head := site.queue[0]
	var was_building: bool = head.remaining > 0.0
	# 4139A9 / 413A6C add whole points to ten base work points per tick.
	# Keep the prepaid duration fixed when research finishes during an order.
	var rate := 10
	if game.research != null:
		@warning_ignore("integer_division")
		rate += 10 * game.research.modifier(6) / 100
	head.remaining = maxf(0.0, head.remaining - delta * rate / 10.0)
	if head.remaining > 0.000001:
		return
	# Keep the paid order at 100% while the apron is occupied.
	head.remaining = 0.0
	var region := game.maps[site.map_index]
	var taken: Array[Vector2i] = []
	for unit in game.units:
		if unit.map_index == site.map_index and unit.alive and not unit.indoors and not unit.in_training:
			taken.append(region.world_to_cell(unit.position))
	var cell := region.reachable_contact(site.occupied, game._spawn_point(site), taken, site.areas)
	if cell == Vector2i(-1, -1):
		if was_building:
			game.notice.emit("弩车已造好，请腾出兵器厂周围的空地。")
		return
	site.queue.pop_front()
	var vehicle := game.spawn_unit(UNIT, site.side, site.map_index, region.cell_center(cell))
	game.unit_ready.emit(vehicle)
	game._send_to_rally(site, vehicle)
	game.notice.emit("弩车已出厂。")
