extends RefCounted

const Model := preload("res://scripts/rts/units/ship_model.gd")
const FIELD := 1
const NONE := Vector2i(-1, -1)
const TYPES := ["reed_ship", "tower_ship"]
const WORK := 10000
const DOCK_COST := {"gold": 30, "wood": 30, "iron": 20}
var game: RtsMatch
var _grid: AStarGrid2D


func _init(owner: RtsMatch) -> void:
	game = owner


func configure() -> void:
	for i in TYPES.size():
		var stats: Dictionary = game.config.profiles["MODEL-%d" % (128+i)].duplicate(true)
		stats.merge({"model": TYPES[i], "speed": 5.0, "damage": 0, "period": 1.0,
				"range": 8.0 + i*2, "berths": 10 if i == 0 else 23,
				"multi03_occlusion": true, "team_color": game.team_color})
		game.config.units[TYPES[i]] = stats


func water(cell: Vector2i) -> bool:
	return game.maps[FIELD].is_water(cell)


func route(start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	if not water(start) or not water(goal):
		return []
	if _grid == null:
		_grid = AStarGrid2D.new()
		_grid.region = game.maps[FIELD].playable_cells
		_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		_grid.update()
		for y in range(_grid.region.position.y, _grid.region.end.y):
			for x in range(_grid.region.position.x, _grid.region.end.x):
				var at := Vector2i(x, y)
				if not water(at):
					_grid.set_point_solid(at)
	return _grid.get_id_path(start, goal)


func home(index := 0) -> Vector2i:
	for city: Dictionary in game.passages.cities:
		if city.map == index:
			return game.maps[FIELD].world_to_cell(city.center)
	return NONE


func direction(cell: Vector2i) -> Vector2i:
	var field := game.maps[FIELD]
	if not field.is_open(cell):
		return Vector2i.ZERO
	for d: Vector2i in [Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]:
		if water(cell+d) and water(cell+d*2) and water(cell+d*3):
			return d
	return Vector2i.ZERO


func shore(site: RtsStructure, near: Vector2i, radius := 4) -> Vector2i:
	var best := NONE
	var distance := INF
	var center := home(site.map_index)
	var field := game.maps[FIELD]
	var exit := Vector3.INF
	for link: Dictionary in game.passages.links:
		if link.from == site.map_index and link.to == FIELD:
			exit = link.exit
			break
	if not exit.is_finite():
		return NONE
	for y in range(-radius, radius+1):
		for x in range(-radius, radius+1):
			var cell := near + Vector2i(x,y)
			var score := float(cell.distance_squared_to(near))
			if radius > 4:
				# Prefer the visible side of the city and room for both the hull and oars.
				score = cell.distance_squared_to(field.world_to_cell(exit)) + maxf(0, center.y+7-cell.y)*40
				score += maxf(0, 16-mini(cell.x, field.playable_cells.end.x-cell.x))*32
			if score >= distance or cell.distance_to(center) > 32.0 or cell.distance_to(center) < 10:
				continue
			var d := direction(cell)
			if d == Vector2i.ZERO:
				continue
			var berth := cell + d*3
			var lateral := Vector2i(d.y, -d.x)
			if not water(berth+lateral) or not water(berth-lateral) or not water(berth+d):
				continue
			if field.world_to_cell(exit) != cell and field.route(exit, cell).is_empty():
				continue
			if game.structures.any(func(other): return other != site and other.kind == "shipyard" and not other.destroyed and other.dock_cell != NONE and other.dock_cell.distance_to(cell) < 4.0):
				continue
			best = cell
			distance = score
	return best


func ready(site: RtsStructure, side := 0) -> bool:
	return not game.paused and not game.finished and is_instance_valid(site) and site.kind == "shipyard" \
			and site in game.structures and site.side == side and site.is_complete() \
			and (side == 0 or (site.map_index >= 2 and game.rival_factions.has(side))) \
			and game.first_building("office", site.map_index, side) != null \
			and game.maps[site.map_index].layout.get("allows_shipyard", false)


func place(site: RtsStructure, near: Vector2i, side := 0) -> bool:
	if not ready(site, side) or site.reserved_jobs.is_empty():
		return false
	var cell := shore(site, near)
	if cell == NONE:
		if side == 0:
			game.notice.emit("请选择本城附近水陆相接的岸边。")
		return false
	if site.dock_cell == NONE and not game.pay(site.map_index, DOCK_COST):
		if side == 0:
			game.notice.emit("建造码头" + game._missing_materials(site.map_index, DOCK_COST))
		return false
	set_dock(site, cell)
	site.rally = Vector3.INF
	return true


func set_dock(site: RtsStructure, cell: Vector2i) -> void:
	if is_instance_valid(site.pier):
		site.pier.queue_free()
	site.dock_cell = cell
	if cell == NONE:
		return
	var field := game.maps[FIELD]
	var d := direction(cell)
	var pier := Model.new()
	pier.pier(game.faction_color(site.side))
	pier.position = field.cell_center(cell)
	pier.rotation.y = atan2(d.x, d.y)
	field.add_child(pier)
	site.pier = pier
	if site.side == 0:
		field.observe(pier.position, 8)
	else:
		pier.visible = field.is_explored(pier.position)


func enqueue(site: RtsStructure, kind: String, side := 0) -> bool:
	if not ready(site, side) or kind not in TYPES or site.queue.size() >= 10 or site.dock_cell == NONE or site.reserved_jobs.is_empty():
		return false
	if kind == "tower_ship" and not game.research_for(side).has_tower_ship():
		if side == 0:
			game.notice.emit("请先在翰林院研究楼船。")
		return false
	site.queue.append({"kind": kind, "work": 0, "paid": false})
	return true


func cancel(site: RtsStructure, i: int) -> void:
	if not ready(site) or i < 0 or i >= site.queue.size():
		return
	var job := site.queue[i]
	site.queue.remove_at(i)
	if job.paid:
		game.refund(site.map_index, game.config.units[job.kind].cost)


func berth_blocked(site: RtsStructure) -> bool:
	var d := direction(site.dock_cell)
	if d == Vector2i.ZERO:
		return true
	var berth := game.maps[FIELD].cell_center(site.dock_cell + d*3)
	for ship in game.units:
		if ship.is_ship() and ship.alive and ship.position.distance_to(berth) < 3.5:
			return true
	return false


func advance(site: RtsStructure) -> void:
	if site.queue.is_empty() or not ready(site, site.side) or site.dock_cell == NONE:
		return
	var rate := 0
	for worker: RtsUnit in site.reserved_jobs:
		if worker.alive and worker.indoors and worker.assigned == site:
			rate += worker.labor_level
	if rate == 0 or berth_blocked(site):
		return
	var head := site.queue[0]
	if not head.paid:
		head.paid = game.pay(site.map_index, game.config.units[head.kind].cost)
		return
	head.work = mini(WORK, head.work + 10 + rate)
	if head.work < WORK:
		return
	site.queue.pop_front()
	var d := direction(site.dock_cell)
	var berth := game.maps[FIELD].cell_center(site.dock_cell + d*3)
	var ship := game.spawn_unit(head.kind, site.side, FIELD, berth)
	ship.home_city = site.map_index
	if site.side > 0:
		ship.visible = game.maps[FIELD].can_see(berth)
	ship.rotation.y = atan2(d.x, d.y)
	game.unit_ready.emit(ship)
	if site.side == 0:
		game.notice.emit("%s已下水。" % ship.data.label)
	if site.rally.is_finite():
		game.command(ship, RtsOrder.new(RtsOrder.Kind.MOVE, FIELD, site.rally), false, site.side)


func anchor(ship: RtsUnit, point: Vector3) -> Vector2i:
	var field := game.maps[FIELD]
	var start := field.world_to_cell(ship.position)
	var goal := field.world_to_cell(point)
	for r in 5:
		for y in range(-r, r+1):
			for x in range(-r, r+1):
				if maxi(absi(x), absi(y)) != r:
					continue
				var cell := goal + Vector2i(x,y)
				if water(cell) and not route(start, cell).is_empty():
					return cell
	return NONE


func boardable(unit: RtsUnit, ship: RtsUnit) -> bool:
	return unit.summon_id < 0 and is_instance_valid(ship) and ship.kind in TYPES and ship.alive and unit.on_ground() \
			and unit.side == ship.side and unit.map_index == FIELD and unit.kind not in TYPES and unit.passengers.is_empty() and not unit.deployed and unit.flight == 0 \
			and ship.passengers.size() < ship.data.berths


func landing(ship: RtsUnit, walker: RtsUnit = null) -> Vector2i:
	var field := game.maps[FIELD]
	var center := field.world_to_cell(ship.position)
	for r in range(1, 5):
		for y in range(-r,r+1):
			for x in range(-r,r+1):
				var cell := center + Vector2i(x,y)
				if maxi(absi(x),absi(y)) != r or not field.is_open(cell) or cell.distance_to(center) > 4.1:
					continue
				if walker != null:
					if field.world_to_cell(walker.position) == cell or not field.route(walker.position, cell).is_empty():
						return cell
				elif not game.units.any(func(u): return u.map_index == FIELD and u.on_ground() and field.world_to_cell(u.position) == cell):
					return cell
	return NONE


func board(unit: RtsUnit, ship: RtsUnit, delta: float) -> void:
	if not boardable(unit, ship):
		unit.finish_order()
		return
	var field := game.maps[FIELD]
	if unit.approach_goal == NONE or unit.approach_goal.distance_to(field.world_to_cell(ship.position)) > 4.1:
		unit.approach_goal = landing(ship, unit)
	if unit.approach_goal == NONE:
		game.notice.emit("请先将船驶近可登陆的岸边。")
		unit.finish_order()
		return
	unit.intent = "登船"
	var result := unit.walk(field, unit.approach_goal, delta)
	if result == RtsUnit.Walk.ARRIVED:
		unit.clear_orders()
		unit.aboard = ship
		unit.indoors = true
		unit.hide()
		unit.select(false)
		unit.intent = "乘船"
		unit.position = ship.position
		ship.passengers.append(unit)
		ship.cooldown = 0.0
		ship.intent = "待命"
	elif result == RtsUnit.Walk.BLOCKED:
		game.blocked(unit)


func unload(ship: RtsUnit, index := -1) -> void:
	if game.finished or game.paused or not ship.alive or ship.side != 0 or index < -1 or index >= ship.passengers.size():
		return
	while not ship.passengers.is_empty():
		var cell := landing(ship)
		if cell == NONE:
			game.notice.emit("靠岸后再下船，岸边需要空地。")
			return
		var unit := ship.passengers[index]
		ship.passengers.remove_at(index)
		ship.intent = "待命"
		unit.aboard = null
		unit.indoors = false
		unit.position = game.maps[FIELD].cell_center(cell)
		unit.intent = ""
		unit.show()
		unit.play("idle")
		if index >= 0:
			break


func sail(ship: RtsUnit, delta: float) -> void:
	var field := game.maps[FIELD]
	ship.cooldown = maxf(0.0, ship.cooldown - delta)
	for crew in ship.passengers:
		crew.cooldown = maxf(0.0, crew.cooldown - delta)
	var target: RtsUnit
	if not ship.orders.is_empty():
		var order := ship.orders[0]
		if order.kind == RtsOrder.Kind.ATTACK:
			target = order.target as RtsUnit
			if not is_instance_valid(target) or target.map_index != FIELD or not game.can_target_unit(ship, target):
				ship.finish_order()
				return
		if target == null or ship.position.distance_to(target.position) > ship.data.range:
			var goal := field.world_to_cell(order.point)
			if target != null and (ship._goal == NONE or ship._goal.distance_to(field.world_to_cell(target.position)) > 4.1):
				goal = anchor(ship, target.position)
				order.point = field.cell_center(goal) if goal != NONE else ship.position
			if goal != ship._goal:
				ship._route = route(field.world_to_cell(ship.position), goal)
				ship._goal = goal
				ship._index = 0 if ship._route.size() <= 1 else 1
			if ship._index >= ship._route.size():
				ship.finish_order()
			else:
				ship.intent = "航行"
				var point := field.cell_center(ship._route[ship._index])
				ship.face(point)
				ship.position = ship.position.move_toward(point, ship.travel_speed()*delta)
				ship._model.row(delta)
				if ship.position.is_equal_approx(point):
					ship._index += 1
				for person in ship.passengers:
					person.position = ship.position
			return
	if ship.cooldown > 0:
		return
	var gunners: Array[RtsUnit] = []
	for person in ship.passengers:
		if person.kind in ["archer", "crossbowman"]:
			gunners.append(person)
	if gunners.is_empty():
		if target != null:
			ship.finish_order()
		ship.intent = "等待弓弩兵"
		return
	if target == null:
		for other in game.units:
			if other.map_index == FIELD and game.can_target_unit(ship, other) and ship.position.distance_to(other.position) <= ship.data.range:
				target = other
				break
	if target != null:
		ship.intent = "船上射击"
		for gunner in gunners:
			if gunner.cooldown <= 0.0:
				game.combat._shoot(gunner, target, ship.position + Vector3.UP * 1.7, target.position + Vector3.UP)
				gunner.cooldown = gunner.data.period
	else:
		ship.intent = "待命"
		ship.cooldown = 0.2
