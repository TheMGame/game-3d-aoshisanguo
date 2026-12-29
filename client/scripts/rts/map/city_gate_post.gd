extends RefCounted
## The field landmark leads to the outskirts. Only the wall in the city can be besieged.

signal toggled

const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const CityWall := preload("res://scripts/rts/map/city_wall.gd")
const Battlements := preload("res://scripts/rts/map/battlements.gd")
const TowerGuard := preload("res://scripts/rts/map/tower_guard.gd")
const FIELD := preload("res://scripts/rts/map/city_connections.gd").FIELD
const HOLD_TICKS := 200
# Stagger units passing through the gate.
const ENTRY_GAP := 8
const CAPACITY := 23
const BREACH_HP := 1000

var game: RtsMatch
var gate: CityGate
var region: RtsRegion
var inside: Vector3
var outside: Vector3
var wall: CityWall
var battlements: Battlements
var guard: TowerGuard
var land_entry: Vector3
var land_goal: Vector3
var approach: Vector3
var _contact: Vector3
var _passage: Array[Vector2i] = []
var _walkable := false
var _entry_ticks := 0


func _init(match_game: RtsMatch, model: CityGate, index: int, field_entry: Vector3) -> void:
	game = match_game
	gate = model
	gate.map_index = index
	region = game.maps[index]
	outside = field_entry
	for building in game.structures:
		if building.map_index == index and building.kind == "office" and not building.destroyed:
			gate.side = building.side
			break
	# Work in the rotated gate's local frame. The two piers remain solid even
	# when the leaves swing inward. Never seal the pathfinding goal for a queue.
	var center := region.world_to_cell(gate.global_position)
	var hinge := (gate.left_door.position + gate.right_door.position) * 0.5
	var half_width := absf(gate.right_door.position.x - gate.left_door.position.x) * 0.5
	for z in range(-10, 11):
		for x in range(-10, 11):
			var cell := center + Vector2i(x, z)
			if not region.playable_cells.has_point(cell):
				continue
			var local := gate.to_local(region.cell_center(cell))
			if absf(local.z) > 3.0 or absf(local.x) > 7.0:
				continue
			if absf(local.x - hinge.x) > half_width - 0.25:
				region.occupy(Rect2i(cell, Vector2i.ONE), 1)
			elif absf(local.z - hinge.z) < 1.1:
				_passage.append(cell)
	for cell in _passage:
		region.occupy(Rect2i(cell, Vector2i.ONE), 1)
	wall = CityWall.new(region, gate)
	inside = _open_point(hinge.x, -4.2)
	approach = _open_point(hinge.x, 7.0)
	_contact = _open_point(hinge.x, 2.6)
	land_entry = wall.land_entry(approach)
	land_goal = wall.land_goal(land_entry)
	battlements = Battlements.new(game, gate, wall, inside)
	guard = TowerGuard.new(gate, battlements.towers, battlements.ramp_heights)


func _open_point(x: float, z: float) -> Vector3:
	var point := gate.to_global(Vector3(x, 0, z))
	return region.cell_center(region.nearest_open(point, gate.global_position))


func blocks_site(area: Rect2i, blocked: Dictionary) -> bool:
	var overlaps := battlements.blocks_site(area, blocked)
	for cell in _passage:
		if area.has_point(cell):
			blocked[cell] = true
			overlaps = true
	return overlaps


func _occupied() -> bool:
	for unit in game.units:
		if unit.map_index != gate.map_index or not unit.on_ground():
			continue
		var at := Vector2(unit.position.x, unit.position.z)
		var radius := unit.collision_radius()
		for cell in _passage:
			var edge := at.clamp(Vector2(cell), Vector2(cell + Vector2i.ONE))
			if at.distance_squared_to(edge) < radius * radius:
				return true
	return false


func _open(value: bool) -> void:
	if gate.is_open != value:
		gate.set_open(value)
		toggled.emit()
	if not value:
		_set_walkable(false)


func _set_walkable(value: bool) -> void:
	if value == _walkable:
		return
	_walkable = value
	for cell in _passage:
		region.occupy(Rect2i(cell, Vector2i.ONE), -1 if value else 1)


func advance(delta: float) -> void:
	_entry_ticks = maxi(0, _entry_ticks - 1)
	if gate.is_open and not gate.broken:
		gate.open_ticks = maxi(0, gate.open_ticks - 1)
		if gate.open_ticks == 0 and not _occupied():
			_open(false)
	gate.advance(delta)
	_set_walkable(gate.is_passable())
	if game.config.has("skirmish"):
		guard.advance(game, gate, delta)


func toggle_lock() -> bool:
	if gate.broken:
		return false
	if gate.is_open and _occupied():
		game.notice.emit("门洞内有人，请等通道腾空后再上锁。")
		return false
	gate.open_ticks = 0
	gate.set_locked(not gate.locked)
	_set_walkable(false)
	toggled.emit()
	game.notice.emit("城门已上锁。" if gate.locked else "城门已开锁。")
	return true


func _wait(unit: RtsUnit) -> void:
	unit.intent = "等待开门"
	unit.play("idle")


func _hostile(unit: RtsUnit) -> bool:
	return gate.side >= 0 and game.hostile(gate.side, unit.side)


func travel(unit: RtsUnit, order: RtsOrder, delta: float, speed: float) -> void:
	unit.intent = "跨图行军"
	if unit.map_index == FIELD:
		var field := game.maps[FIELD]
		var distance := (field.world_to_cell(unit.position) - field.world_to_cell(outside)).abs()
		if distance.x + distance.y < 4:
			order.passing_gate = false
			game._cross_gate(unit, order, gate.map_index, land_entry)
		elif unit.walk(field, field.world_to_cell(outside), delta, speed) == RtsUnit.Walk.BLOCKED:
			game.blocked(unit)
		return
	if not order.passing_gate and wall.is_exterior(unit.position):
		# Any free tile on the same exit strip is a valid crossing. Do not
		# funnel a whole company through the exact centre of one border tile.
		if wall.is_exit(unit.position):
			game._cross_gate(unit, order, FIELD, outside)
			return
		if not region.is_open(unit.approach_goal):
			var edge := wall.nearest_exit(unit.position)
			unit.approach_goal = region.world_to_cell(edge if edge.is_finite() else land_entry)
		var result := unit.walk(region, unit.approach_goal, delta, speed)
		if result == RtsUnit.Walk.ARRIVED:
			game._cross_gate(unit, order, FIELD, outside)
		elif result == RtsUnit.Walk.BLOCKED:
			game.blocked(unit)
		return
	_pass_gate(unit, order, delta, speed, true)


# Keep the original destination while waiting for the leaves. The next step
# resumes movement, hauling or garrison duty once the doorway is clear.
func approach_gate(unit: RtsUnit, order: RtsOrder, delta: float) -> bool:
	# A neutral office uses the ordinary right-click attack order, but its
	# unowned gate must admit the claimant before the office can be reached.
	if order.kind == RtsOrder.Kind.ATTACK and not (gate.side < 0 and order.target is RtsStructure and order.target.kind == "office"):
		return false
	var exterior := wall.is_exterior(unit.position)
	var heading_out := order.kind != RtsOrder.Kind.WALL and not order.target is CityGate and wall.is_exterior(order.point)
	if not order.passing_gate and exterior == heading_out:
		return false
	if gate.broken:
		# An immediate advance order must survive the swing animation.
		if not _walkable:
			_wait(unit)
		return not _walkable
	if exterior and gate.side >= 0 and game.diplomacy.relation(gate.side, unit.side) == "neutral":
		unit.finish_order()
		if unit.side == 0:
			game.notice.emit("中立城池禁止入城，须先结盟。")
		return true
	if _hostile(unit):
		# A defender opening the leaves to march out does not admit besiegers.
		if exterior and order.kind == RtsOrder.Kind.MOVE:
			unit.intent = "前往城门"
			if not region.is_open(unit.approach_goal):
				unit.approach_goal = game.rally_slot(unit, approach, 0)
			if unit.walk(region, unit.approach_goal, delta) == RtsUnit.Walk.MOVING:
				return true
			unit.finish_order()
			if unit.side == 0:
				game.notice.emit("城门阻挡了去路，右键城门可下令攻打。")
		else:
			game.blocked(unit)
		return true
	_pass_gate(unit, order, delta, -1.0, heading_out)
	return true


# The eight-tick gap is a minimum. A loaded worker may have moved only a
# quarter of a tile since admission, so also check for a body in front.
func _entry_clear(unit: RtsUnit, entry: Vector3, exit: Vector3) -> bool:
	var forward := (exit - entry).slide(Vector3.UP).normalized()
	for other in game.units:
		if other == unit or other.map_index != gate.map_index or not other.on_ground() \
				or other.orders.is_empty() or not other.orders[0].passing_gate:
			continue
		var ahead := (other.position - unit.position).dot(forward)
		if ahead >= 0 and ahead < unit.collision_radius() + other.collision_radius() + 0.1 \
				and game._flat_distance(other.position, unit.position) < 2.0:
			return false
	return true


func _pass_gate(unit: RtsUnit, order: RtsOrder, delta: float, speed: float, heading_out: bool) -> void:
	var entry := inside if heading_out else approach
	var exit := approach if heading_out else inside
	unit.intent = "前往城门"
	var entry_right := gate.side < 0 or game.diplomacy.relation(gate.side, unit.side) == "ally"
	var allowed := gate.broken or (not gate.locked and (entry_right or (heading_out and not _hostile(unit))))
	var near := game._flat_distance(unit.position, entry) <= (2.5 if allowed else 4.0)
	if not allowed:
		order.passing_gate = false
	elif near or order.passing_gate:
		gate.open_ticks = HOLD_TICKS
		_open(true)
		if not order.passing_gate and _walkable and _entry_ticks == 0 and _entry_clear(unit, entry, exit):
			order.passing_gate = true
			_entry_ticks = ENTRY_GAP
	var goal := region.world_to_cell(entry)
	if order.passing_gate:
		# The two streams keep right. As soon as the whole body is clear
		# the original order can resume without fighting the opposite queue
		# for a single tile at the far end of the crossing.
		if wall.is_exterior(unit.position) == heading_out and game._flat_distance(unit.position, exit) <= 2.0:
			order.passing_gate = false
			unit.reset_path()
			return
		goal = region.world_to_cell(exit)
		var lane := goal + (Vector2i.LEFT if heading_out else Vector2i.RIGHT)
		if region.is_open(lane) and wall.is_exterior(region.cell_center(lane)) == heading_out:
			goal = lane
	elif near and allowed and _walkable:
		_wait(unit)
		return
	elif near or (not allowed and region.is_open(unit.approach_goal)):
		if not region.is_open(unit.approach_goal):
			# Keep occupied queue slots instead of shuffling a whole company
			# through the front row as the gate closes.
			unit.approach_goal = game.rally_slot(unit, unit.position, 0)
		if region.is_open(unit.approach_goal):
			goal = unit.approach_goal
	var result := unit.walk(region, goal, delta, speed)
	if result == RtsUnit.Walk.BLOCKED:
		game.blocked(unit)
	elif result == RtsUnit.Walk.ARRIVED:
		if order.passing_gate and _walkable:
			order.passing_gate = false
			unit.reset_path()
		else:
			_wait(unit)


func accepts(unit: RtsUnit, order: RtsOrder) -> bool:
	if order.target != gate:
		return false
	if order.kind == RtsOrder.Kind.ATTACK:
		return unit.map_index == gate.map_index and _hostile(unit) and not gate.broken and float(unit.data.get("damage", 0)) > 0
	if unit.side != gate.side:
		return false
	if order.kind == RtsOrder.Kind.REPAIR:
		return unit.kind == "worker" and gate.health < CityGate.MAX_HEALTH
	if order.kind == RtsOrder.Kind.GARRISON:
		return unit.kind in RtsUnit.MILITARY and not gate.broken and gate.garrison.size() < CAPACITY
	return false


func execute(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	if not accepts(unit, order):
		unit.finish_order()
		return
	if order.kind == RtsOrder.Kind.ATTACK:
		var contact := _contact if wall.is_exterior(unit.position) else inside
		if game.combat.action_step(unit):
			unit.cooldown = maxf(0, unit.cooldown - delta)
		game.combat._fight(unit, gate, delta, true, contact + Vector3.UP)
		return
	var repair := order.kind == RtsOrder.Kind.REPAIR
	if repair and unit.cargo_material > 0:
		# A repair queued behind a move starts only once the worker reaches it.
		unit.discard_load()
	unit.intent = "修理" if repair else "前往城门驻守"
	var goal := region.world_to_cell(inside)
	if repair:
		if game.approach(unit, Rect2i(goal, Vector2i.ONE), delta):
			unit.face(gate.global_position)
			unit.play("kneel_hammer")
			unit.labor_progress += 1
			if unit.labor_progress >= 31:
				unit.labor_progress = 0
				_repair()
		return
	# The foot of the gatehouse is an entrance, not a single point that
	# all 23 defenders have to touch before they can enter.
	var at_door := game._flat_distance(unit.position, inside) <= 1.5 \
			and region.clear_shot(unit.position, inside, Rect2i(goal, Vector2i.ONE))
	var result := RtsUnit.Walk.ARRIVED if at_door else unit.walk(region, goal, delta)
	if result == RtsUnit.Walk.BLOCKED:
		game.blocked(unit)
	elif result == RtsUnit.Walk.ARRIVED:
		unit.face(gate.global_position)
		unit.finish_order()
		unit.garrison_gate = gate
		unit.indoors = true
		unit.intent = "驻守城门"
		unit.select(false)
		unit.hide()
		gate.garrison.append(unit)
		gate.sync_garrison()


func set_rally(point: Vector3) -> bool:
	if not point.is_finite():
		return false
	var cell := region.world_to_cell(point)
	if not region.is_open(cell) or cell in _passage or region.route(inside, cell).is_empty():
		return false
	gate.rally = region.cell_center(cell)
	return true


func release(members: Array[RtsUnit]) -> bool:
	var count := 0
	for unit in gate.garrison.duplicate():
		if not members.is_empty() and unit not in members:
			continue
		gate.garrison.erase(unit)
		unit.garrison_gate = null
		unit.reset_task()
		unit.position = game._arrival_position(region, gate.map_index, inside, unit)
		unit.visible = unit.side == 0 or region.can_see(unit.position)
		if gate.rally.is_finite() and unit.orders.is_empty():
			game.send_to_rally_point(unit, gate.rally, true, unit.side, true)
		count += 1
	if count > 0:
		gate.sync_garrison()
	return count > 0


func damage(amount: float) -> void:
	if amount <= 0 or gate.broken:
		return
	var hit := floori(amount * 0.5 if gate.locked else amount)
	gate.health = maxi(BREACH_HP, gate.health - hit)
	if gate.health == BREACH_HP:
		gate.broken = true
		gate.set_locked(false)
		_open(true)
		release([])
		if gate.side == 0:
			game.notice.emit("城门已被攻破，派民夫修复至半数耐久以上才能关门。")


func _repair() -> void:
	gate.health = mini(CityGate.MAX_HEALTH, gate.health + 20)
	if gate.broken and gate.health * 2 > CityGate.MAX_HEALTH:
		gate.broken = false
		gate.open_ticks = 0
		if not _occupied():
			_open(false)
		if gate.side == 0:
			game.notice.emit("城门已恢复，可以重新上锁。")
