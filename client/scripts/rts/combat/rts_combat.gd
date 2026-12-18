class_name RtsCombat
extends RefCounted

const COURT_THRESHOLD := 0.25
const SimRules := preload("res://scripts/sim/sim_rules.gd")

var game: RtsMatch
var claimants: Dictionary[RtsStructure, int] = {}
var scouts_dispatched := false
var _arrows: Array[Dictionary] = []


func _init(match_game: RtsMatch) -> void:
	game = match_game


func execute(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	if not _is_enemy(unit, order.target):
		unit.finish_order()
		return
	var structure := order.target as RtsStructure
	if structure != null and structure.kind == "village":
		if opportunistic_attack(unit, delta):
			return
		if structure.side >= 0 and not _court_is_ready(structure):
			_fight(unit, structure, delta, true)
			return
		if game.approach(unit, structure.occupied, delta):
			unit.intent = "驻守村庄"
			unit.play("idle")
		return
	if structure != null and structure.kind == "office" and _court_is_ready(structure):
		if game.approach(unit, structure.occupied, delta):
			unit.intent = "占领县衙"
			unit.play("idle")
			claimants[structure] = unit.side
		return
	_fight(unit, order.target, delta, true)


func opportunistic_attack(unit: RtsUnit, delta: float) -> bool:
	var target := unit.transient_target
	if not _is_enemy(unit, target) or target.position.distance_to(unit.position) > 13.0:
		target = null
		var best := maxf(float(unit.data.range) + 1.0, 7.0)
		for candidate in game.units:
			if not _is_enemy(unit, candidate):
				continue
			var distance := unit.position.distance_to(candidate.position)
			if distance < best:
				target = candidate
				best = distance
		unit.transient_target = target
	if target == null:
		return false
	_fight(unit, target, delta, false)
	return unit.transient_target != null


func _fight(unit: RtsUnit, target: Node3D, delta: float, explicit: bool) -> void:
	var region := game.maps[unit.map_index]
	var aim: Vector3 = target.attack_point(unit.position) if target is RtsStructure else target.position + Vector3.UP
	var contact := region.world_to_cell(aim)
	var distance := Vector2(aim.x - unit.position.x, aim.z - unit.position.z).length()
	var clear := region.clear_shot(unit.position, aim, Rect2i(contact, Vector2i.ONE))
	if distance > float(unit.data.range) or not clear:
		unit.cancel_bow()
		var step := region.nearest_open(aim, unit.position)
		var outcome := unit.walk(region, step, delta)
		if outcome == RtsUnit.Walk.BLOCKED or (outcome == RtsUnit.Walk.ARRIVED and not clear):
			if explicit:
				game.blocked(unit)
			else:
				unit.transient_target = null
		return
	unit.intent = "攻击"
	unit.face(aim)
	if unit.kind == "archer" and unit.bow_target == target:
		var origin := unit.draw_bow(aim, delta)
		if origin.is_finite():
			_shoot(unit, target, origin, aim)
		return
	if unit.cooldown > 0.0:
		# A melee unit may just have finished closing the distance between strikes.
		if unit.kind == "archer" or unit._model.current_action in ["walk", "carry_walk"]:
			unit.play("idle")
		return
	unit.cooldown = float(unit.data.period)
	if unit.kind == "archer":
		if not unit.ready_bow(target, aim):
			_shoot(unit, target, unit.position + Vector3.UP * 1.28, aim)
	else:
		unit.strike()
		_hit(target, _damage(unit, target))


func _damage(unit: RtsUnit, target: Node3D) -> float:
	var base := float(unit.data.damage)
	if unit.data.has("min_damage"):
		base = randi_range(int(unit.data.min_damage), int(unit.data.max_damage))
	var mod := SimRules.combat_damage_modifier(0, int(round(base)), [], false, 0)
	var damage := float(mod["damage"])
	if target is RtsStructure and target.kind == "gate":
		damage *= 0.5
	elif target is RtsUnit and damage > 0.0:
		# 46fb20 / 5ec750. Round down retained damage, then apply the minimum.
		var defense: int = target.research_defense(unit.kind in ["archer", "worker"])
		if defense > 0:
			damage = maxf(1.0, floorf(damage * (100 - mini(defense, 100)) / 100.0))
	return damage


func _shoot(unit: RtsUnit, target: Node3D, origin: Vector3, aim: Vector3) -> void:
	var flight := clampf(origin.distance_to(aim) / 22.0, 0.08, 0.32)
	game.arrow(unit.map_index, origin, aim, flight)
	_arrows.append({
		"target": target, "map": unit.map_index, "side": unit.side,
		"remaining": flight, "damage": _damage(unit, target),
	})


func tick_arrows(delta: float) -> void:
	for i in range(_arrows.size() - 1, -1, -1):
		var arrow := _arrows[i]
		arrow.remaining -= delta
		if arrow.remaining > 0:
			continue
		_arrows.remove_at(i)
		var target: Node3D = arrow.target
		if not is_instance_valid(target) or target.map_index != arrow.map or target.side == arrow.side:
			continue
		if (target is RtsUnit and target.alive and not target.indoors and not target.in_training) \
				or (target is RtsStructure and not target.destroyed):
			_hit(target, arrow.damage)


func _is_enemy(unit: RtsUnit, target: Node3D) -> bool:
	if not is_instance_valid(target):
		return false
	if target is RtsUnit:
		return target.alive and not target.in_training and not target.indoors and target.side != unit.side and target.map_index == unit.map_index
	if target is RtsStructure:
		return not target.destroyed and target.side != unit.side and target.map_index == unit.map_index
	return false


func _court_is_ready(item: RtsStructure) -> bool:
	return item.health <= float(item.data.hp) * COURT_THRESHOLD


func _hit(target: Node3D, damage: float) -> void:
	if target is RtsUnit:
		target.health -= damage
		if target.health <= 0.0:
			target.alive = false
			target.clear_orders()
			target.hide()
	elif target is RtsStructure:
		if target.kind in ["office", "village"]:
			target.health = maxf(float(target.data.hp) * COURT_THRESHOLD, target.health - damage)
		else:
			target.health -= damage
			if target.health <= 0.0:
				game.destroy_structure(target)
	if target is RtsUnit or target is RtsStructure:
		game.flash(target.map_index, target.position + Vector3.UP * 0.8, Color("#efad72"), 0.22)


func tick_capture(item: RtsStructure, delta: float) -> void:
	if not claimants.has(item):
		item.capture = maxf(0.0, item.capture - delta)
		return
	for unit in game.units:
		if unit.alive and not unit.in_training and unit.side == item.side and unit.kind != "worker" and unit.map_index == item.map_index:
			if item.occupied.grow(2).has_point(game.maps[item.map_index].world_to_cell(unit.position)):
				item.capture = 0.0
				return
	item.capture += delta
	if item.capture >= float(game.config.capture_seconds):
		item.side = claimants[item]
		if item == game.home and item.side != 0:
			game.end_match(false)
		elif item.side == 0:
			for court in game.structures:
				if court.kind == "office" and court.side != 0 and not court.destroyed:
					return
			game.end_match(true)


func tick_village(item: RtsStructure, delta: float) -> void:
	var occupying_side := -1
	for unit in game.units:
		if unit.kind == "worker" or not unit.alive or unit.map_index != item.map_index:
			continue
		if not item.occupied.grow(3).has_point(game.maps[item.map_index].world_to_cell(unit.position)):
			continue
		if occupying_side >= 0 and occupying_side != unit.side:
			item.capture = 0.0
			return
		occupying_side = unit.side
	if occupying_side < 0 or occupying_side == item.side or (item.side >= 0 and not _court_is_ready(item)):
		item.capture = 0.0
		return
	item.capture += delta
	if item.capture >= float(game.config.capture_seconds):
		item.occupy_village(occupying_side)
		item.capture = 0.0
		if occupying_side == 0:
			game.notice.emit("你成功地占领了一个村庄！")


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
