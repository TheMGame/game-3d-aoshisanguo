class_name RtsCombat
extends RefCounted

signal gate_hit(index: int, damage: float)
signal general_fallen(person_id: int, side: int)
signal sound_requested(event: int, map_index: int, point: Vector3)
signal melee_struck(unit: RtsUnit, target: Node3D, point: Vector3)
signal arrow_fired(map_index: int, origin: Vector3)
signal bolt_fired(map_index: int, origin: Vector3)
signal projectile_hit(map_index: int, point: Vector3, timber: bool)

const MerchantVisit := preload("res://scripts/rts/map/merchant_visit.gd")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const CityWall := preload("res://scripts/rts/map/city_wall.gd")
const COURT_THRESHOLD := 0.25
const STONE_RANGE := 4.5
const SimRules := preload("res://scripts/sim/sim_rules.gd")
const BOLT_INTERVAL := 3 * preload("res://scripts/rts/map/worker_clock.gd").STEP
const ALERT_PERIOD := 26 * 12
const SQUAD_RESPONSE_DISTANCE := 30
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const GENERAL_VOICES := {"warrior": 66, "defender": 66, "mystic": 68, "strategist": 67}
# Horizontal weapon reach in unscaled model units at RtsUnit.CONTACT_FRAME.
# A wall has no opposing fighter's body radius to bridge the remaining gap.
const WEAPON_REACH := {
	"swordsman": 1.36, "spearman": 1.96, "axeman": 1.07, "gold_spearman": 1.79,
	"warrior": 1.99, "mystic": 1.52, "defender": 1.98, "strategist": 1.47,
}

var game: RtsMatch
var targets := preload("res://scripts/rts/combat/target_grid.gd").new()
var claimants: Dictionary[RtsStructure, int] = {}
var scouts_dispatched := false
var alert_period := -1
var _arrows: Array[Dictionary] = []
var _melee_step := -1.0
var _melee_slots: Dictionary[Vector3i, RtsUnit] = {}
var _next_gap_check: Dictionary[RtsUnit, float] = {}


func _init(match_game: RtsMatch) -> void:
	game = match_game


func execute(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	if not _is_enemy(unit, order.target):
		unit.finish_order()
		return
	if order.target is MerchantVisit:
		_fight(unit, order.target, delta, true, order.target.location() + Vector3.UP)
		return
	var structure := order.target as RtsStructure
	if structure != null and structure.kind == "village":
		var assault := village_requires_attack(structure)
		if unit.side > 0 and can_take_village(unit) and _engage_defenders(unit, order, assault, delta):
			return
		if assault:
			if structure.areas.is_empty():
				_fight(unit, structure, delta, true)
			else:
				_assault_village(unit, structure, delta)
		elif can_take_village(unit):
			_enter_village(unit, structure, delta)
		else:
			unit.finish_order()
		return
	if structure != null and structure.kind == "office" and _court_is_ready(structure):
		if not can_take_village(unit) or unit.on_wall():
			unit.finish_order()
			return
		unit.cancel_bow()
		if game.approach(unit, structure.occupied, delta, structure.areas):
			unit.intent = "占领县衙"
			unit.play("idle")
			claimants[structure] = unit.side if claimants.get(structure, unit.side) == unit.side else -1
		return
	_fight(unit, order.target, delta, true)


## Manual 9.1 and 9.2. The project uses the unit's sight radius as the
## guard perimeter. Explicit orders always take precedence over automatic ones.
func idle_command(unit: RtsUnit, delta: float) -> bool:
	if unit.summon_id == 35:
		return false
	if unit.stance == RtsUnit.Stance.REST:
		unit.intent = "休息"
		unit.play("idle")
		return true
	if unit.stance == RtsUnit.Stance.MANUAL:
		unit.intent = "手动"
		unit.play("idle")
		return true
	var region := game.maps[unit.map_index]
	if unit.stance == RtsUnit.Stance.GUARD:
		if unit.guard_map != unit.map_index:
			unit.guard_origin = unit.position
			unit.guard_map = unit.map_index
		var offset := game._flat_distance(unit.position, unit.guard_origin)
		if offset >= unit.sight_radius() or (unit.transient_target == null and offset > 1.0):
			unit.returning_to_post = true
		if unit.returning_to_post:
			unit.cancel_bow()
			unit.transient_target = null
			var post := region.nearest_open(unit.guard_origin, unit.position)
			if offset > 1.0 and unit.walk(region, post, delta) == RtsUnit.Walk.MOVING:
				unit.intent = "返回驻地"
				return true
			unit.returning_to_post = false
		return false
	var leader := unit.commander
	if not is_instance_valid(leader) or leader.side != unit.side or not leader.alive:
		unit.commander = null
		return false
	# Computer stragglers regroup on the military AI clock (5039E0,
	# 4EF800). Tight continuous following is reserved for player squads.
	if game.rival_factions.has(unit.side):
		return false
	if not leader.on_ground() or not unit.on_ground() or (unit.kind not in RtsUnit.SOLDIERS and unit.kind not in RtsUnit.ENGINES):
		return false
	if leader.orders.is_empty() and leader.magic.pending.is_empty():
		return false
	if unit.map_index != leader.map_index:
		# Keep a real cross-map order so gate and path checks stay authoritative.
		return game.command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, leader.map_index, leader.position), false, unit.side)
	if game._flat_distance(unit.position, leader.position) > 3.0:
		unit.transient_target = null
		unit.cancel_bow()
		unit.intent = "跟随" + str(leader.data.label)
		unit.walk(region, region.nearest_open(leader.position, unit.position), delta)
		return true
	return false


## The original 0x49E command chooses a patrol destination. This implementation
## closes the route at the position where patrol begins, even after a queued move.
func patrol(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	if not unit.can_patrol():
		unit.finish_order()
		return
	if order.patrol_home < 0:
		order.patrol_path.append(unit.position)
		order.patrol_home = order.patrol_path.size()
	if opportunistic_attack(unit, delta):
		return
	var region := game.maps[unit.map_index]
	var goal := region.crowd.destination(unit, region, region.nearest_open(order.point, unit.position))
	unit.intent = "巡逻"
	match unit.walk(region, goal, delta):
		RtsUnit.Walk.BLOCKED:
			game.blocked(unit)
		RtsUnit.Walk.ARRIVED:
			if unit.orders.size() > 1:
				unit.finish_order()
				return
			order.patrol_path.append(order.point)
			order.point = order.patrol_path.pop_front()
			order.patrol_home = order.patrol_home - 1 if order.patrol_home > 0 else order.patrol_path.size()
			unit.reset_path()


func opportunistic_attack(unit: RtsUnit, delta: float) -> bool:
	if unit.summon_id == 35 or unit.indoors or unit.data.get("damage", 0) <= 0:
		return false
	var target := unit.transient_target
	var sight := unit.sight_radius()
	var limit := sight * sight
	if not _is_enemy(unit, target) or _sight_distance_squared(unit, target) > limit:
		if unit.bow_target != null:
			unit.cancel_bow()
		target = null
		var best := float(limit)
		for candidate in targets.candidates(game.units, unit, sight):
			if candidate.map_index != unit.map_index or candidate.side == unit.side:
				continue
			var distance := _sight_distance_squared(unit, candidate)
			if distance <= best and game.can_target_unit(unit, candidate):
				target = candidate
				best = distance
		unit.transient_target = target
	if target == null:
		unit.contact_target = null
		return false
	_fight(unit, target, delta, false)
	return unit.transient_target != null


func _sight_distance_squared(unit: RtsUnit, target: Node3D) -> float:
	var offset := target.position - unit.position
	if target is RtsUnit and target.on_wall():
		offset.y = 0.0
	return offset.length_squared()


func _visible_enemy(unit: RtsUnit, target: Node3D, radius: float) -> bool:
	return _is_enemy(unit, target) and _sight_distance_squared(unit, target) <= radius * radius


func can_strike_in_place(unit: RtsUnit, target: RtsUnit) -> bool:
	var distance := game._flat_distance(unit.position, target.position)
	var reach := float(unit.data.range)
	if unit.kind not in RtsUnit.RANGED:
		reach = maxf(reach, unit.collision_radius() + target.collision_radius() + 0.04)
	if distance > reach or distance < float(unit.data.get("min_range", 0)):
		return false
	if target.on_wall():
		return _clear_to_wall(unit.position, target)
	var region := game.maps[unit.map_index]
	return region.clear_shot(unit.position, target.position + Vector3.UP,
			Rect2i(region.world_to_cell(target.position), Vector2i.ONE), [], target.is_ship())


func _switch_village_target(unit: RtsUnit, enemy: RtsUnit) -> void:
	# Keep the village order, queued waypoints and current weapon cooldown.
	if unit.bow_target != unit.orders[0].target:
		unit.cancel_bow()
	unit.reset_path()
	_next_gap_check.erase(unit)
	unit.transient_target = enemy


func _on_village_mission(unit: RtsUnit) -> bool:
	if unit.side <= 0 or unit.orders.is_empty() or not can_take_village(unit):
		return false
	var order := unit.orders[0]
	return order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE] and is_instance_valid(order.target) \
			and order.target is RtsStructure and order.target.kind == "village" and _is_enemy(unit, order.target)


func _captain(unit: RtsUnit) -> RtsUnit:
	var leader := unit.commander
	return leader if is_instance_valid(leader) and leader.alive and leader.side == unit.side else unit


func _in_support_range(unit: RtsUnit, shooter: RtsUnit) -> bool:
	var region := game.maps[unit.map_index]
	var gap := (region.world_to_cell(unit.position) - region.world_to_cell(shooter.position)).abs()
	return gap.x + gap.y < SQUAD_RESPONSE_DISTANCE


## 5ED679 -> 4DA4F0 (squad) and 5ED972 -> 5EC8A0 (individual).
## 5E0210 protects an existing military target, but not a building.
func _respond_to_village_hit(victim: RtsUnit, shooter: RtsUnit) -> void:
	if not is_instance_valid(shooter) or not _on_village_mission(victim) or shooter.map_index != victim.map_index:
		return
	var leader := _captain(victim)
	var region := game.maps[victim.map_index]
	for unit in targets.candidates(game.units, shooter, SQUAD_RESPONSE_DISTANCE):
		if unit.side != victim.side or unit.map_index != victim.map_index or unit.health <= 0 \
				or _captain(unit) != leader or not _on_village_mission(unit) or not _is_enemy(unit, shooter):
			continue
		if unit.stance in [RtsUnit.Stance.MANUAL, RtsUnit.Stance.REST] or unit.magic.controlled() or unit.magic.anchored():
			continue
		var current := unit.transient_target as RtsUnit
		if _is_enemy(unit, current) and (current == shooter or current.kind in RtsUnit.MILITARY):
			continue
		if unit.stance == RtsUnit.Stance.GUARD and not can_strike_in_place(unit, shooter):
			continue
		if unit == victim:
			if not _visible_enemy(unit, shooter, maxf(unit.sight_radius(), unit.data.range)):
				continue
		elif not _in_support_range(unit, shooter) or (not can_strike_in_place(unit, shooter) \
				and region.route(unit.position, region.world_to_cell(shooter.position)).is_empty()):
			continue
		_switch_village_target(unit, shooter)


func _can_follow_defender(unit: RtsUnit, target: RtsUnit, radius: float) -> bool:
	if not _is_enemy(unit, target):
		return false
	if unit.stance == RtsUnit.Stance.GUARD:
		return can_strike_in_place(unit, target)
	if _sight_distance_squared(unit, target) <= radius * radius:
		return true
	# An alerted squadmate can close from beyond personal sight while a
	# member still sees the attacker. Losing contact ends the pursuit.
	if _in_support_range(unit, target):
		var leader := _captain(unit)
		for other in targets.candidates(game.units, target, SQUAD_RESPONSE_DISTANCE):
			if other != unit and other.side == unit.side and other.transient_target == target and other.on_ground() \
					and _captain(other) == leader and _visible_enemy(other, target, maxf(other.sight_radius(), other.data.range)):
				return true
	return false


## 5F4EF0 searches units before buildings. Ground troops compare the
## 5F4D00 scores first, then the distance (5F4DF0), keeping stable ties.
func _village_defender(unit: RtsUnit, radius: float) -> RtsUnit:
	var best: RtsUnit
	var best_score := 0
	var nearest := INF
	for candidate in targets.candidates(game.units, unit, radius):
		if candidate.side < 0 or candidate.kind == "horse" or not _visible_enemy(unit, candidate, radius):
			continue
		var ready := can_strike_in_place(unit, candidate)
		if not ready and unit.stance == RtsUnit.Stance.GUARD:
			continue
		var score := 6 if ready else 5
		if candidate.kind not in RtsUnit.MILITARY:
			score = 4 if ready else (2 if candidate.kind == "worker" else 3)
		var distance := _sight_distance_squared(unit, candidate)
		if score > best_score or (score == best_score and distance < nearest):
			best = candidate
			best_score = score
			nearest = distance
	return best


func _engage_defenders(unit: RtsUnit, order: RtsOrder, assault: bool, delta: float) -> bool:
	if unit.stance in [RtsUnit.Stance.REST, RtsUnit.Stance.MANUAL]:
		return false
	# Finish a committed shot. A hit during the draw has already recorded
	# the attacker, so the next shot can switch without resetting cooldown.
	if assault and unit.bow_target == order.target:
		return false
	if not assault and _at_village_entrance(unit, order.target):
		return false
	var radius := maxf(unit.sight_radius(), unit.data.range)
	var target := unit.transient_target as RtsUnit
	if target != null and not _can_follow_defender(unit, target, radius):
		_switch_village_target(unit, null)
		target = null
		order.village_scan_steps = 0
	if target == null:
		# 5F56A0. Each soldier runs its own search clock.
		order.village_scan_steps -= 1
		if order.village_scan_steps > 0:
			return false
		var draw := int(game.call("_draw_sample")) if game.has_method("_draw_sample") else randi()
		order.village_scan_steps = (50 if unit.kind in RtsUnit.RANGED else 25) + draw % 25
		target = _village_defender(unit, radius)
		if target == null:
			return false
		_switch_village_target(unit, target)
	if unit.bow_target == order.target:
		unit.cancel_bow()
	_fight(unit, target, delta, false)
	return true


func defend_wall(unit: RtsUnit, delta: float) -> void:
	if not unit.on_wall() or not unit.alive or game.paused or game.finished or unit.data.get("damage", 0) <= 0:
		return
	# The wall controller owns movement. An attack can never move its shooter
	# to the ground, including when a target enters the ballista's blind zone.
	var target: RtsUnit
	if not unit.orders.is_empty():
		var order := unit.orders[0]
		if order.kind != RtsOrder.Kind.ATTACK:
			return
		target = order.target as RtsUnit
		if not _wall_target(unit, target):
			unit.finish_order()
			if not unit.orders.is_empty():
				return
			target = null
	if target == null:
		if unit.stance in [RtsUnit.Stance.MANUAL, RtsUnit.Stance.REST]:
			return
		target = unit.transient_target as RtsUnit
		if not _wall_target(unit, target):
			target = null
			var best := INF
			var reach := maxf(STONE_RANGE, float(unit.data.range))
			for candidate in targets.candidates(game.units, unit, reach):
				if candidate.map_index != unit.map_index or candidate.side == unit.side:
					continue
				var distance := game._flat_distance(unit.position, candidate.position)
				if distance < best and _wall_target(unit, candidate):
					target = candidate
					best = distance
		unit.transient_target = target
	if target == null:
		unit.intent = "驻守城墙"
		unit.play("idle")
		return
	if unit.bow_target != null and unit.bow_target != target:
		unit.play("idle")
	var stone := unit.kind not in RtsUnit.RANGED and not target.on_wall()
	_attack(unit, target, target.position + Vector3.UP, delta, stone)


func _wall_target(unit: RtsUnit, target: RtsUnit) -> bool:
	if is_instance_valid(target) and target.magic.effects.has(37):
		return false
	if not is_instance_valid(target) or target.map_index != unit.map_index or not game.hostile(unit.side, target.side):
		return false
	var distance := game._flat_distance(unit.position, target.position)
	var maximum := float(unit.data.range) if unit.kind in RtsUnit.RANGED or target.on_wall() else STONE_RANGE
	if distance > maximum or (unit.kind in RtsUnit.ARTILLERY and distance < float(unit.data.min_range)):
		return false
	return game.can_target_unit(unit, target) and (target.on_wall() or _clear_to_wall(target.position, unit))


func _clear_to_wall(ground: Vector3, top: RtsUnit) -> bool:
	return game._gate_posts[top.map_index].battlements.clear_shot(top.position, ground)


func _approach_wall(unit: RtsUnit, target: RtsUnit, delta: float) -> bool:
	# Seek a firing position on this side only. Never path to the defender's
	# ground cell or chase it through an open gate.
	var region := game.maps[unit.map_index]
	var wall: CityWall = game._gate_posts[unit.map_index].wall
	var outside := wall.is_exterior(unit.position)
	var minimum := float(unit.data.get("min_range", 0.0))
	var maximum := float(unit.data.range)
	var away := (unit.position - target.position).slide(Vector3.UP).normalized()
	if away.is_zero_approx():
		away = Vector3.BACK if outside else Vector3.FORWARD
	var radius := clampf(game._flat_distance(unit.position, target.position), minimum + 0.8, maximum - 0.8)
	var goals: Array[Vector2i] = [unit._goal]
	for angle in [0.0, PI / 12, -PI / 12, PI / 6, -PI / 6, PI / 3, -PI / 3]:
		goals.append(region.world_to_cell(target.position + away.rotated(Vector3.UP, angle) * radius))
	for goal in goals:
		if not region.is_open(goal) or goal == region.world_to_cell(unit.position):
			continue
		var point := region.cell_center(goal)
		var distance := game._flat_distance(target.position, point)
		if distance < minimum or distance > maximum or wall.is_exterior(point) != outside or not _clear_to_wall(point, target):
			continue
		var path := unit._route if goal == unit._goal and unit._index < unit._route.size() \
				and region.is_open(unit._route[unit._index]) else region.route(unit.position, goal)
		if path.is_empty() or path.any(func(cell): return wall.is_exterior(region.cell_center(cell)) != outside):
			continue
		unit.intent = "寻找射位"
		return unit.walk(region, goal, delta) != RtsUnit.Walk.BLOCKED
	return false


func _begin_approaches() -> void:
	if _melee_step != game.elapsed:
		_melee_step = game.elapsed
		_melee_slots.clear()


## Reserve approaches only when close enough to join the front line. People
## standing in range already occupy space in the crowd grid. These reservations
## cover the time between choosing a gap and reaching it.
func _melee_slot(unit: RtsUnit, enemy: RtsUnit, reach: float) -> Vector2i:
	_begin_approaches()
	var region := game.maps[unit.map_index]
	var center := region.world_to_cell(enemy.position)
	var target := Vector2(enemy.position.x, enemy.position.z)
	var start := Vector2(unit.position.x, unit.position.z)
	var extent := floori(reach + 0.5)
	var width := 2 * extent + 1
	var best := INF
	var has_floor := false
	var goal := Vector2i(-1, -1)
	# Try the current route first, then look for the nearest free gap.
	for i in range(-1, width * width):
		var cell := unit._goal if i < 0 else center + Vector2i(i % width - extent, i / width - extent)
		var at := Vector2(cell) + Vector2.ONE * 0.5
		if cell == center or at.distance_squared_to(target) > reach * reach:
			continue
		var cost := at.distance_squared_to(start)
		var point := Vector3(at.x, 0, at.y)
		if cost >= best or not region.is_open(cell) or not region.clear_shot(point, enemy.position, Rect2i(center, Vector2i.ONE)):
			continue
		has_floor = true
		var owner := _melee_slots.get(Vector3i(cell.x, unit.map_index, cell.y)) as RtsUnit
		if owner != null and owner != unit:
			continue
		# A large target can partly cover the last cell. The movement solver
		# stops at its rim, so only other units can block this approach.
		if not region.crowd.is_free(unit, point, enemy):
			continue
		goal = cell
		best = cost
		if i < 0:
			break
	if not has_floor:
		# A cornered target between grid centres may leave no neighbouring
		# centre in range. Allow one final partial step up to the contact rim.
		var key := Vector3i(center.x, unit.map_index, center.y)
		if not _melee_slots.has(key) and region.crowd.is_free(unit, region.cell_center(center), enemy):
			_melee_slots[key] = unit
			return center
	if goal.x < 0:
		return goal
	_melee_slots[Vector3i(goal.x, unit.map_index, goal.y)] = unit
	# Guide reinforcements around the front line to a far-side gap.
	var outward := Vector2(goal - center).normalized()
	var relative := start - target
	if relative.dot(outward) < -0.35:
		var tangent := Vector2(-outward.y, outward.x)
		var side := -1.0 if tangent.dot(relative) < 0.0 else 1.0
		var corner := center + Vector2i((tangent * side * (reach + 1.5) + outward).round())
		if region.is_open(corner) and region.clear_shot(region.cell_center(corner), enemy.position, Rect2i(center, Vector2i.ONE)):
			return corner
	return goal


func _fight(unit: RtsUnit, target: Node3D, delta: float, explicit: bool, aim := Vector3.INF) -> void:
	var region := game.maps[unit.map_index]
	if not aim.is_finite():
		aim = target.attack_point(unit.position) if target is RtsStructure else target.position + Vector3.UP
	var contact := region.world_to_cell(aim)
	var distance := Vector2(aim.x - unit.position.x, aim.z - unit.position.z).length()
	if target is RtsUnit and target.on_wall():
		if unit.kind in RtsUnit.RANGED and distance >= float(unit.data.get("min_range", 0.0)) \
				and distance <= float(unit.data.range) and _clear_to_wall(unit.position, target):
			_attack(unit, target, aim, delta)
			return
		unit.cancel_bow()
		if unit.kind in RtsUnit.RANGED and _approach_wall(unit, target, delta):
			return
		if explicit:
			game.blocked(unit)
		else:
			unit.transient_target = null
		return
	if distance < unit.data.get("min_range", 0.0):
		_open_distance(unit, aim, delta)
		return
	var reach := float(unit.data.range)
	var melee := target is RtsUnit and unit.kind not in RtsUnit.RANGED
	if melee:
		# Short weapons can touch the hull of a ballista without entering it.
		reach = maxf(reach, unit.collision_radius() + target.collision_radius() + 0.04)
	var clear := region.clear_shot(unit.position, aim, Rect2i(contact, Vector2i.ONE), [], target is RtsUnit and target.is_ship())
	if target is RtsStructure and unit.kind in RtsUnit.ARTILLERY:
		clear = region.clear_shot(unit.position, aim, target.occupied, target.areas)
	if distance > reach or not clear:
		unit.cancel_bow()
		var step := region.nearest_open(aim, unit.position)
		if melee and distance <= reach + 3.0:
			var waiting := unit.contact_target == target and unit.intent == "等待接敌"
			unit.contact_target = target
			if waiting and distance <= reach + 1.5 and _next_gap_check.get(unit, 0.0) > game.elapsed:
				return
			if waiting:
				_next_gap_check.erase(unit)
			var slot := _melee_slot(unit, target, reach)
			if slot.x >= 0:
				step = slot
			elif distance <= reach + 1.5 and clear:
				# Retain the order and fill the next vacancy without asking
				# A* to route every blocked soldier through the target.
				unit.intent = "等待接敌"
				unit.face(aim)
				unit.play("idle")
				_next_gap_check[unit] = game.elapsed + 0.18
				return
			unit.intent = "接敌"
		var outcome := unit.walk(region, step, delta)
		if outcome == RtsUnit.Walk.BLOCKED or (outcome == RtsUnit.Walk.ARRIVED and not clear):
			if explicit:
				game.blocked(unit)
			else:
				unit.transient_target = null
		return
	_attack(unit, target, aim, delta)


func dismantle(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var region := game.maps[unit.map_index]
	var cell := region.world_to_cell(order.point)
	var trap := game.fields.trap_at(game, unit.map_index, cell, unit.side)
	if trap.is_empty() or not trap.visible or str(trap.stamp) != order.option or not game.hostile(unit.side, trap.side):
		unit.finish_order()
		return
	if unit.bow_target == null and unit._draw_time > 0.0:
		unit.bow_target = trap.art
	_fight(unit, trap.art, delta, true, region.cell_center(cell) + Vector3.UP * 0.16)
	if unit.intent == "攻击":
		unit.intent = "拆除陷阱"


func action_step(unit: RtsUnit) -> bool:
	if not game.config.has("skirmish") or (unit.kind != "general" and unit.kind not in RtsUnit.SOLDIERS):
		return true
	return not unit.magic.locked() and RtsMatch.SkillCast.Rules.action_step(roundi(game.elapsed / game.STEP_SECONDS),
			unit.stamina_points(), unit.magic.effects.has(52))


func _attack(unit: RtsUnit, target: Node3D, aim: Vector3, delta: float, stone := false) -> void:
	if unit.summon_id == 35 or not action_step(unit):
		return
	unit.intent = "投石防守" if stone else "攻击"
	unit.face(aim)
	if unit.kind in RtsUnit.RANGED and unit.bow_target == target:
		var origin := unit.draw_bow(aim, delta)
		if origin.is_finite():
			_shoot(unit, target, origin, aim)
		return
	if unit.cooldown > 0.0:
		# A melee unit may just have finished closing the distance between strikes.
		if unit.kind == "archer" or unit._model.current_action in ["walk", "carry_walk"]:
			unit.play("idle")
		elif unit.kind not in RtsUnit.RANGED:
			unit.strike(unit.cooldown)
		return
	unit.cooldown = float(unit.data.period)
	if unit.kind in ["catapult", "thunder_cart"]:
		unit._model.throw_stone()
		_shoot(unit, target, unit.position + Vector3.UP * 2.3, aim, true)
	elif unit.kind in RtsUnit.RANGED:
		if not unit.ready_bow(target, aim):
			_shoot(unit, target, unit.position + Vector3.UP * 1.28, aim)
	elif stone:
		unit.strike()
		_shoot(unit, target, unit.position + Vector3.UP * 1.35, aim, true)
	else:
		unit.strike()
		var damage := _damage(unit, target)
		if damage > 0.0:
			melee_struck.emit(unit, target, aim)
			if not target is RtsUnit:
				sound_requested.emit(51, unit.map_index, aim)
			elif target.kind != "worker":
				sound_requested.emit(59 if target.kind in RtsUnit.ENGINES else 52, unit.map_index, aim)
			if target.has_meta("trap_stamp"):
				game.fields.hit_trap(game, unit.map_index, game.maps[unit.map_index].world_to_cell(aim), int(damage), unit.side)
			else:
				_hit(target, damage, false, unit.side, Vector3.INF, unit.kind, unit)


func _open_distance(unit: RtsUnit, aim: Vector3, delta: float) -> void:
	unit.cancel_bow()
	unit.intent = "拉开射距"
	var region := game.maps[unit.map_index]
	var away := (unit.position - aim).slide(Vector3.UP).normalized()
	if away.is_zero_approx():
		away = Vector3.BACK
	for angle in [0.0, PI / 4, -PI / 4, PI / 2, -PI / 2]:
		var at := aim + away.rotated(Vector3.UP, angle) * (float(unit.data.min_range) + 1.0)
		var cell := region.world_to_cell(at)
		if region.is_open(cell) and unit.walk(region, cell, delta) != RtsUnit.Walk.BLOCKED:
			return
	unit.play("idle")


## 5E4EE0. Roll the real hit once, but apply these same ordered percentage
## adjustments to each displayed endpoint (5E9170 / 5E9180).
static func adjusted_attack(unit: RtsUnit, base: float) -> float:
	for effect: Dictionary in unit.magic.ordered():
		if (effect.id == 45 and unit.mount == null) or (effect.id == 46 and unit.kind not in ["archer", "crossbowman"]):
			continue
		base = floorf(base * (100 + int(effect.get("attack_pct", 0))) / 100.0)
	return base


func _damage(unit: RtsUnit, target: Node3D) -> float:
	var base := float(unit.data.damage)
	if unit.data.has("min_damage"):
		if game.config.has("skirmish") and (unit.kind == "general" or unit.kind in RtsUnit.SOLDIERS):
			# 5E8D90 interpolates the actual interval using the independent condition byte.
			var spread := float(unit.data.max_damage - unit.data.min_damage)
			base = unit.data.min_damage + floorf(spread * unit.combat_condition / 100.0)
		else:
			base = randi_range(int(unit.data.min_damage), int(unit.data.max_damage))
	base = adjusted_attack(unit, base)
	var flags := 0
	for effect: Dictionary in unit.magic.ordered():
		flags |= int(effect.get("flags", 0))
	var strike: Dictionary = unit.magic.effects.get(51, {})
	var roll := not strike.is_empty() and (flags & 0x20000) != 0 and (flags & 0x2040) == 0
	var sample := int(game.call("_draw_sample")) if roll else 0
	var mod := SimRules.combat_damage_modifier(flags, int(round(base)), [strike.rank] if roll else [], roll, sample)
	var damage := float(mod["damage"])
	if target is RtsStructure and target.kind == "gate":
		damage *= 0.5
	elif target is RtsUnit and damage > 0.0:
		# 46fb20 / 5ec750. Round down retained damage, then apply the minimum.
		var ranged := unit.kind in RtsUnit.RANGED or unit.kind == "worker"
		# 5EC7C5 / 61BD70. Elite type 1 (axe) ignores armour on both
		# variants of type 2 (bow and crossbow), before horse and ward.
		var pierces: bool = unit.kind == "axeman" and target.kind in ["archer", "crossbowman"]
		var defense: int = 0 if pierces else target.defense(ranged)
		if defense > 0:
			damage = maxf(1.0, floorf(damage * (100 - mini(defense, 100)) / 100.0))
	return damage


func _flight_time(origin: Vector3, aim: Vector3, stone := false) -> float:
	if stone:
		return clampf(origin.distance_to(aim) / 10.0, 0.36, 0.72)
	return clampf(origin.distance_to(aim) / 22.0, 0.08, 0.32)


static func wall_arc(origin: Vector3, aim: Vector3) -> float:
	return 0.30 + absf(origin.y - aim.y) * 0.24


func _shoot(unit: RtsUnit, target: Node3D, origin: Vector3, aim: Vector3, stone := false) -> void:
	var flight := _flight_time(origin, aim, stone)
	var bolt := unit.kind in ["crossbowman", "ballista"]
	var high_target: bool = target is RtsUnit and target.on_wall()
	var rise := maxf(1.6, origin.distance_to(aim) * 0.3) if stone and unit.kind in RtsUnit.ARTILLERY else 0.0
	if high_target or unit.on_wall() or unit.garrison_gate != null:
		rise = wall_arc(origin, aim)
	# Only handheld crossbows use a burst. Ballistas fire one heavy bolt,
	# and a stone replaces the melee hit entirely until it lands.
	for i in (3 if unit.kind == "crossbowman" else 1):
		var arrow := {
			"target": target, "map": unit.map_index, "side": unit.side, "weapon": unit.kind, "shooter": unit,
			"remaining": flight, "damage": _damage(unit, target), "aim": aim,
			"bolt": bolt, "origin": origin, "delay": BOLT_INTERVAL * i,
		}
		if unit.magic.controlled() and target is RtsUnit and not game.hostile(unit.side, target.side):
			arrow.bewitched = true
		if target.has_meta("trap_stamp"):
			# Keep the shot independent of the render node's lifetime.
			arrow.target = null
			arrow.trap_stamp = target.get_meta("trap_stamp")
		if unit.kind == "ballista":
			arrow.heavy = true
		if i > 0 and unit.garrison_gate != null:
			# Only bolts still in the magazine depend on the gunner.
			arrow.guard = unit
		if high_target:
			arrow.high_target = true
		if rise > 0.0:
			arrow.rise = rise
		if stone:
			arrow.stone = true
			arrow.rise = rise + 0.56
		_arrows.append(arrow)
		if i == 0:
			_launch(arrow)


func _launch(arrow: Dictionary) -> void:
	_show_projectile(arrow)
	if arrow.get("stone", false):
		sound_requested.emit(56, arrow.map, arrow.origin)
		return
	sound_requested.emit(57 if arrow.get("heavy", false) else 55, arrow.map, arrow.origin)
	if arrow.bolt:
		bolt_fired.emit(arrow.map, arrow.origin)
	else:
		arrow_fired.emit(arrow.map, arrow.origin)


func restore_projectile_visuals() -> void:
	# Restore only airborne shots. Pending bolts still launch on their own tick.
	# Earlier saves lack a launch point but still contain the scheduled hit.
	for arrow in _arrows:
		if arrow.get("delay", 0.0) > 0.0 or not arrow.has("origin"):
			continue
		_show_projectile(arrow)


func _show_projectile(arrow: Dictionary) -> void:
	var stone: bool = arrow.get("stone", false)
	var duration := _flight_time(arrow.origin, arrow.aim, stone)
	var left := clampf(arrow.remaining / duration, 0.0, 1.0)
	var point: Vector3 = arrow.aim.lerp(arrow.origin, left)
	# A saved arc resumes at its true height. The remaining parabola's
	# curvature scales with the square of the remaining fraction.
	var rise: float = arrow.get("rise", 0.0)
	point.y += 4.0 * rise * left * (1.0 - left)
	if stone:
		game.stone(arrow.map, point, arrow.aim, arrow.remaining, rise * left * left, arrow.get("weapon") == "thunder_cart")
	else:
		game.arrow(arrow.map, point, arrow.aim, arrow.remaining, arrow.get("bolt", false),
				arrow.get("heavy", false), rise * left * left)


func tick_arrows(delta: float) -> void:
	for i in range(_arrows.size() - 1, -1, -1):
		var arrow := _arrows[i]
		var travel := delta
		if arrow.get("delay", 0.0) > 0.0:
			if arrow.has("guard") and (not is_instance_valid(arrow.guard) or not arrow.guard.alive \
					or arrow.guard.garrison_gate == null or arrow.guard.garrison_gate.broken):
				_arrows.remove_at(i)
				continue
			arrow.delay -= delta
			if arrow.delay > 0.000001:
				continue
			travel = maxf(0.0, -arrow.delay)
			arrow.delay = 0.0
			arrow.erase("guard")
			_launch(arrow)
		arrow.remaining -= travel
		if arrow.remaining > 0:
			continue
		_arrows.remove_at(i)
		if arrow.get("stone", false):
			sound_requested.emit(69, arrow.map, arrow.aim)
			if arrow.get("weapon") == "thunder_cart":
				game.flash(arrow.map, arrow.aim, Color("#ff6a19"), 0.54)
		if arrow.has("trap_stamp"):
			var cell := game.maps[arrow.map].world_to_cell(arrow.aim)
			var trap := game.fields.trap_at(game, arrow.map, cell, arrow.side)
			if trap.get("stamp") == arrow.trap_stamp and game.hostile(arrow.side, trap.side):
				game.fields.hit_trap(game, arrow.map, cell, int(arrow.damage), arrow.side)
			continue
		var target: Node3D = arrow.target
		if not is_instance_valid(target) or target.map_index != arrow.map:
			continue
		if not game.hostile(arrow.side, target.side) and not (target is RtsUnit and arrow.get("bewitched", false)):
			continue
		if arrow.get("high_target", false) and (not target is RtsUnit or not target.on_wall()):
			continue
		var shooter: RtsUnit = arrow.shooter if is_instance_valid(arrow.get("shooter")) else null
		if target is MerchantVisit:
			if target.attackable():
				projectile_hit.emit(arrow.map, arrow.aim, false)
				_hit(target, arrow.damage, false, arrow.side, arrow.aim, arrow.get("weapon", ""), shooter)
			continue
		if target is CityGate:
			if not target.broken:
				projectile_hit.emit(arrow.map, arrow.aim, true)
				_hit(target, arrow.damage, arrow.get("bolt", false), arrow.side, Vector3.INF, arrow.get("weapon", ""))
				if arrow.get("bolt", false):
					game.bolt_impact(arrow.map, arrow.aim)
				else:
					game.flash(arrow.map, arrow.aim, Color("#efad72"), 0.22)
			continue
		if (target is RtsUnit and target.alive and not target.indoors and not target.in_training) \
				or (target is RtsStructure and not target.destroyed):
			# Moving units keep their hit effect. Buildings receive it at the
			# same surface the projectile flew to, not at the map anchor.
			var impact: Vector3 = arrow.aim if target is RtsStructure else target.position + Vector3.UP * 0.8
			projectile_hit.emit(arrow.map, impact, target is RtsStructure)
			_hit(target, arrow.damage, arrow.get("bolt", false), arrow.side, impact, arrow.get("weapon", ""), shooter)


func _is_enemy(unit: RtsUnit, target: Node3D) -> bool:
	if not is_instance_valid(target):
		return false
	if target is MerchantVisit:
		return target.map_index == unit.map_index and target.attackable()
	if target is RtsUnit:
		return target.map_index == unit.map_index and game.can_target_unit(unit, target)
	if target is RtsStructure:
		return not target.destroyed and game.hostile(unit.side, target.side) and target.map_index == unit.map_index
	return false


static func village_requires_attack(item: RtsStructure) -> bool:
	# 0x42A1D0 uses strict comparison after integer division.
	return item.side >= 0 and item.health >= floori(float(item.data.hp) / 3.0)


static func can_take_village(unit: RtsUnit) -> bool:
	return unit.summon_id < 0 and (unit.kind in RtsUnit.SOLDIERS or unit.kind in ["general", "commander"]) \
			and unit.alive and not unit.in_training and not unit.indoors and unit.aboard == null and unit.garrison_gate == null


static func _court_is_ready(item: RtsStructure) -> bool:
	return item.side < 0 or item.health <= float(item.data.hp) * COURT_THRESHOLD


# 5ED75C / 61BD70. Regular type 1 is model 20 (swordsman), not model
# 22 (spearman). Small hits fall back to half when the quotient is zero.
static func _horse_damage(damage: float, weapon: String) -> float:
	if weapon == "swordsman":
		return damage
	var share := 0.0
	if weapon in RtsUnit.SOLDIERS:
		share = floorf(damage / (10.0 if weapon in RtsUnit.RANGED else 40.0))
	return share if share > 0 else floorf(damage * 0.5)


func _hit(target: Node3D, damage: float, bolt := false, attacker := -1, impact := Vector3.INF,
		weapon := "", shooter: RtsUnit = null) -> void:
	if damage <= 0.0 or (is_instance_valid(shooter) and shooter.summon_id == 35):
		return
	if target is MerchantVisit:
		if target.attackable():
			target.health = maxf(0.0, target.health - damage)
			if target.health <= 0.0:
				game.exchange.lose_caravan(game, target, shooter)
		return
	if target is CityGate:
		if target.broken:
			return
		gate_hit.emit(target.map_index, damage)
		if target.broken:
			sound_requested.emit(50, target.map_index, target.global_position)
			return
	elif target is RtsUnit:
		if not target.alive:
			return
		if target.mount != null and target.kind != "worker" and damage > 1:
			var share := _horse_damage(damage, weapon)
			target.mount.health -= share
			damage = maxf(1.0, damage - share)
			if target.mount.health <= 0.0:
				target.set_mount(null)
				sound_requested.emit(71, target.map_index, target.position)
		damage = target.magic.absorb(damage)
		target.health -= damage
		if damage > 0:
			_respond_to_village_hit(target, shooter)
		if target.health <= 0.0:
			if target.summon_id < 0 and game.config.has("skirmish") and is_instance_valid(shooter) and shooter.side == attacker \
					and attacker >= 0 and target.side >= 0:
				shooter.gain_combat_xp(RtsUnit.Progress.award(weapon, target.kind, game.hostile(attacker, target.side)))
			var voice := 65
			if target.is_ship():
				voice = 50
				for passenger: RtsUnit in target.passengers:
					passenger.aboard = null
					passenger.indoors = false
					_hit(passenger, 100000.0, false, attacker)
				target.passengers.clear()
			elif target.kind == "horse":
				voice = 71
			elif target.kind == "worker":
				voice = 70
			elif target.kind in RtsUnit.ENGINES:
				voice = 50
				target.flight = 0.0
				RtsMatch.Siege.unload(game, target)
			elif target.kind in ["commander", "general"]:
				voice = GENERAL_VOICES.get(target.data.model, 66)
			target.fall(game.maps[target.map_index], game.elapsed, damage)
			sound_requested.emit(voice, target.map_index, target.position)
			if target.kind == "general" and target.has_meta("person_id"):
				game.temples.remember(target)
				general_fallen.emit(target.get_meta("person_id"), target.side)
			return
	elif target is RtsStructure:
		if target.kind == "village":
			target.village_hits += 1
			target.health = maxf(20.0, target.health - damage)
		elif target.kind in ["office", "arch"]:
			var floor_hp := float(target.data.hp) * COURT_THRESHOLD if target.kind == "office" else 1.0
			target.health = maxf(floor_hp, target.health - damage)
		else:
			target.health -= damage
			if target.health <= 0.0:
				game.destroy_structure(target)
				sound_requested.emit(50, target.map_index, target.position)
				return
			target.sync_construction_damage()
	# 0x4601E0: the first surviving local victim raises a global warning.
	# The faction latch clears at the calendar boundary (0x45DFD4).
	if attacker > 0 and target.side == 0:
		var period := floori((game.elapsed + 0.000001) / (STEP * ALERT_PERIOD))
		if period != alert_period:
			alert_period = period
			game.notice.emit("%s　你正遭受攻击！" % game.config.maps[target.map_index].label)
			sound_requested.emit(89, target.map_index, target.global_position)
	if bolt and (target is RtsUnit or target is RtsStructure):
		game.bolt_impact(target.map_index, impact if impact.is_finite() else target.position + Vector3.UP * 0.8)


func tick_capture(item: RtsStructure, delta: float) -> void:
	if not _court_is_ready(item) or claimants.get(item, -1) < 0:
		item.capture = maxf(0.0, item.capture - delta)
		return
	for unit in game.units:
		if unit.side == item.side and unit.map_index == item.map_index and can_take_village(unit) and unit.on_ground():
			if item.occupied.grow(2).has_point(game.maps[item.map_index].world_to_cell(unit.position)):
				item.capture = 0.0
				return
	item.capture += delta
	if item.capture >= float(game.config.capture_seconds):
		item.capture = 0.0
		game.take_city(item, claimants[item])


func _village_in_range(unit: RtsUnit, site: RtsStructure, start: Vector3, aim: Vector3) -> bool:
	if not aim.is_finite():
		return false
	var gap := game._flat_distance(start, aim)
	var reach := float(unit.data.range)
	if WEAPON_REACH.has(unit.data.model):
		reach = minf(reach, WEAPON_REACH[unit.data.model] * unit._model.scale.x + 0.06)
	if gap < unit.data.get("min_range", unit.collision_radius()) or gap > reach:
		return false
	return game.maps[unit.map_index].clear_shot(start, aim, site.occupied, site.areas)


func _assault_village(unit: RtsUnit, site: RtsStructure, delta: float) -> void:
	if unit.intent == "等待接敌":
		if _next_gap_check.get(unit, 0.0) > game.elapsed:
			return
		_next_gap_check.erase(unit)
	var aim := site.attack_point(unit.position)
	if _village_in_range(unit, site, unit.position, aim):
		_attack(unit, site, aim, delta)
		return
	unit.cancel_bow()
	var region := game.maps[unit.map_index]
	_begin_approaches()
	var goal := _village_slot(unit, site, region)
	if goal.x < 0:
		if not _next_gap_check.has(unit):
			game.blocked(unit)
			return
		unit.intent = "等待接敌"
		unit.face(site.position)
		unit.play("idle")
		return
	_melee_slots[Vector3i(goal.x, unit.map_index, goal.y)] = unit
	unit.intent = "接敌"
	if unit.walk(region, goal, delta) == RtsUnit.Walk.BLOCKED:
		game.blocked(unit)


func _village_slot(unit: RtsUnit, site: RtsStructure, region: RtsRegion) -> Vector2i:
	# A soldier may have to round the corner: some edges of the path mask
	# are more than a sword's length away from the actual model.
	var bounds := site.occupied.grow(1)
	var start := region.world_to_cell(unit.position)
	var candidates: Array[Vector2i] = []
	var busy := false
	for i in range(-1, bounds.get_area()):
		var cell := unit._goal if i < 0 else bounds.position + Vector2i(i % bounds.size.x, i / bounds.size.x)
		if not bounds.has_point(cell) or not region.is_open(cell):
			continue
		var point := region.cell_center(cell)
		if not _village_in_range(unit, site, point, site.attack_point(point)):
			continue
		if _melee_slots.has(Vector3i(cell.x, unit.map_index, cell.y)) or not region.crowd.is_free(unit, point):
			busy = true
			continue
		if i < 0:
			return cell
		candidates.append(cell)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i):
		return a.distance_squared_to(start) < b.distance_squared_to(start))
	for cell in candidates:
		if not region.route(unit.position, cell).is_empty():
			return cell
	if busy:
		_next_gap_check[unit] = game.elapsed + 0.18
	return RtsEconomy.MISSING


# 0x500B40 checks the model's entry points. Two soldiers can share an
# entrance tile and prevent each other from reaching its exact centre.
func _at_village_entrance(unit: RtsUnit, item: RtsStructure) -> bool:
	if not item.data.has("contacts"):
		return false
	var region := game.maps[item.map_index]
	var cell := region.world_to_cell(unit.position)
	return cell - region.world_to_cell(item.position) in item.data.contacts and region.is_open(cell)


func _village_contact(unit: RtsUnit, item: RtsStructure, anchor: Vector2i) -> Vector2i:
	var region := game.maps[item.map_index]
	var contacts: Array = item.data.contacts
	var goal := unit.approach_goal
	if unit.approach_area == item.occupied and goal - anchor in contacts and region.is_open(goal):
		return goal
	for offset: Vector2i in contacts:
		if region.is_open(anchor + offset) and not region.route(unit.position, anchor + offset).is_empty():
			return anchor + offset
	return RtsEconomy.MISSING


func _enter_village(unit: RtsUnit, item: RtsStructure, delta: float) -> void:
	unit.cancel_bow()
	unit.intent = "占领村庄"
	var region := game.maps[item.map_index]
	var anchor := region.world_to_cell(item.position)
	if not item.data.has("contacts"):
		# The small mission layout has a solid rectangular foundation.
		if not game.approach(unit, item.occupied, delta):
			return
	elif not _at_village_entrance(unit, item):
		unit.approach_goal = _village_contact(unit, item, anchor)
		unit.approach_area = item.occupied
		if unit.approach_goal == RtsEconomy.MISSING:
			game.blocked(unit)
			return
		if unit.walk(region, unit.approach_goal, delta) == RtsUnit.Walk.BLOCKED:
			game.blocked(unit)
			return
		if not _at_village_entrance(unit, item):
			return
	game.set_village_owner(item, unit.side)
	var repair := floori(float(game.config.buildings.village.hp) * 0.5)
	item.health = minf(item.data.hp, item.health + repair)
	unit.finish_order()
	if unit.orders.is_empty() and item.data.has("exit"):
		var away := region.cell_center(anchor + Vector2i(item.data.exit))
		unit.orders.append(RtsOrder.new(RtsOrder.Kind.MOVE, item.map_index, away))
	if item.side == 0:
		# The original notification (0x100171) calls it 村县. Its panel says 村庄.
		game.notice.emit("你成功的占领了一个村县！")
	game.village_captured.emit(item)


func send_scouts() -> void:
	if scouts_dispatched or game.elapsed < float(game.config.opponent_scout_seconds):
		return
	scouts_dispatched = true
	for city_data: Dictionary in game.passages.cities:
		var city: int = city_data.map
		if city == 0:
			continue
		var gate: Vector3 = city_data.center
		var village: RtsStructure
		for item in game.structures:
			if item.kind == "village" and (village == null or gate.distance_to(item.position) < gate.distance_to(village.position)):
				village = item
		if village == null:
			continue
		for unit in game.units:
			if unit.map_index == city and unit.alive and unit.kind in ["spearman", "archer"]:
				game.command(unit, RtsOrder.new(RtsOrder.Kind.CAPTURE, 1, village.position, village), false, unit.side)
