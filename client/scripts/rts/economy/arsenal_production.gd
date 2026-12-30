extends RefCounted
## Only the active job is paid. Older saves can contain prepaid tails. The first card alone advances on the match clock.

const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const CAPACITY := 10
const UNIT := "ballista"


# Profile, research family and slot, topic, sight, attack, range, recovery.
const TYPES := {
	"supply_cart": [123, -1, 0, "", 5, 0, 0, 1.0],
	"ladder": [56, -1, 0, "", 6, 0, 0, 1.0],
	"thunder_cart": [174, 25, 2, "霹雳车", 10, 85, 15, 4.0],
	"catapult": [57, 23, 0, "投石车", 10, 60, 13, 3.5],
	"lantern_cart": [132, 24, 0, "孔明灯", 5, 0, 0, 1.0],
	"ballista": [55, 26, 1, "三弓床弩", 10, 40, 12, 2.3],
	"kite_cart": [125, 27, 1, "天神鸢", 8, 0, 0, 1.0],
}


static func configure(game: RtsMatch, color: Color) -> void:
	for kind: String in TYPES:
		var spec: Array = TYPES[kind]
		var stats: Dictionary = game.config.profiles["MODEL-%03d" % spec[0]].duplicate(true)
		var work: int = {"thunder_cart": 20000, "lantern_cart": 8000}.get(kind, 10000)
		stats.merge({"model": kind, "speed": 2.6, "damage": spec[5], "range": float(spec[6]),
				"sight": spec[4], "min_range": 2.5, "seconds": work * STEP / 10.0,
				"period": spec[7], "display_scale": 1.0, "multi03_occlusion": true, "team_color": color}, true)
		if kind == UNIT:
			stats.label = "三弓床弩"
		elif kind == "supply_cart":
			stats.camp_hp = int(game.config.profiles["MODEL-039"].hp)
		game.config.units[kind] = stats


static func staffed(site: RtsStructure) -> bool:
	for worker: RtsUnit in site.reserved_jobs:
		if worker.alive and worker.indoors and worker.assigned == site:
			return true
	return false


static func unlocked(game: RtsMatch, side: int, kind: String) -> bool:
	var spec: Array = TYPES[kind]
	var lab := game.research_for(side)
	return spec[1] < 0 or (lab != null and lab.has_project(spec[1], spec[2]))


static func requirement(game: RtsMatch, site: RtsStructure, kind: String) -> String:
	if not unlocked(game, site.side, kind):
		return "需在翰林院研究" + TYPES[kind][3]
	if not staffed(site):
		return "请先派民夫进厂"
	if site.queue.size() >= CAPACITY:
		return "制造队列已满"
	return ""


static func _operational(game: RtsMatch, site: RtsStructure, side := 0) -> bool:
	return not game.paused and not game.finished and is_instance_valid(site) and site.side == side \
			and site.kind == "arsenal" and site.is_complete() and site in game.structures \
			and game.config.units.has(UNIT) and (side == 0 or (site.map_index >= 2 and game.rival_factions.has(side) \
			and game.first_building("office", site.map_index, side) != null))


static func enqueue(game: RtsMatch, site: RtsStructure, kind := UNIT, side := 0) -> bool:
	if not _operational(game, site, side) or not TYPES.has(kind) or not game.config.units.has(kind):
		return false
	var reason := requirement(game, site, kind)
	if not reason.is_empty():
		if side == 0:
			game.notice.emit(reason)
		return false
	var stats: Dictionary = game.config.units[kind]
	var cost: Dictionary = stats.cost.duplicate()
	var seconds := float(stats.seconds)
	var paid := site.queue.is_empty() and game.pay(site.map_index, cost)
	site.queue.append({"kind": kind, "cost": cost, "duration": seconds, "remaining": seconds, "paid": paid})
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
	if job.get("paid", true):
		game.refund(site.map_index, job.cost)
	return true


static func progress(site: RtsStructure) -> float:
	if site.queue.is_empty():
		return 0.0
	var head := site.queue[0]
	return clampf(1.0 - float(head.remaining) / float(head.duration), 0.0, 1.0)


static func advance(game: RtsMatch, site: RtsStructure, delta: float) -> void:
	if site.queue.is_empty() or not _operational(game, site, site.side) or delta <= 0.0:
		return
	var head := site.queue[0]
	if not staffed(site):
		return
	if not head.get("paid", true):
		if not game.pay(site.map_index, head.cost):
			return
		head.paid = true
	var was_building: bool = head.remaining > 0.0
	# 4139A9 / 413A6C add whole points to ten base work points per tick.
	# Keep the prepaid duration fixed when research finishes during an order.
	var rate := 10
	for worker: RtsUnit in site.reserved_jobs:
		if worker.alive and worker.indoors and worker.assigned == site:
			rate += maxi(worker.labor_level - 1, 0)
	var lab := game.research_for(site.side)
	if lab != null:
		@warning_ignore("integer_division")
		rate += 10 * lab.modifier(6) / 100
	head.remaining = maxf(0.0, head.remaining - delta * rate / 10.0)
	if head.remaining > 0.000001:
		return
	var label: String = game.config.units[head.kind].label
	# Keep the paid order at 100% while the apron is occupied.
	head.remaining = 0.0
	var region := game.maps[site.map_index]
	var taken: Array[Vector2i] = []
	for unit in game.units:
		if unit.map_index == site.map_index and unit.alive and not unit.indoors and not unit.in_training:
			taken.append(region.world_to_cell(unit.position))
	var cell := region.reachable_contact(site.occupied, game._spawn_point(site), taken, site.areas)
	if cell == Vector2i(-1, -1):
		if was_building and site.side == 0:
			game.notice.emit(label + "已造好，请腾出兵器厂周围的空地。")
		return
	site.queue.pop_front()
	var vehicle := game.spawn_unit(head.kind, site.side, site.map_index, region.cell_center(cell))
	vehicle.home_city = site.map_index
	if site.side > 0:
		vehicle.visible = region.can_see(vehicle.position)
	if vehicle.kind == "supply_cart":
		# 413E04..413E34. The factory adds 150 food, not a full load.
		vehicle.cargo_food = 150
	game.unit_ready.emit(vehicle)
	game._send_to_rally(site, vehicle)
	if site.side == 0:
		game.notice.emit(label + "已出厂。")
