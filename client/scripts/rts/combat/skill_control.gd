extends RefCounted
## Forced attacks never transfer ownership, command or diplomatic relations.
const Cells := preload("res://scripts/rts/map/opening_workers.gd")
const Sigil := preload("res://scripts/rts/combat/skill_sigil.gd")


static func advance(game: RtsMatch, unit: RtsUnit, delta: float) -> bool:
	var effects := unit.magic.effects
	if not unit.magic.controlled() and not unit.magic.anchored():
		return false
	if unit.cooldown > 0.0 and game.combat.action_step(unit):
		unit.cooldown = maxf(0, unit.cooldown - delta)
	if effects.has(37) or unit.summon_id == 35:
		unit.intent = "埋伏" if effects.has(37) else "兵偶"
		unit.play("idle")
		return true
	var hold := effects.has(39)
	var mode := 14 if effects.has(14) else (17 if effects.has(17) else (31 if effects.has(31) else 39))
	var target := unit.transient_target as RtsUnit
	if not _valid(game, unit, target, mode, hold):
		unit.transient_target = null
		unit.cancel_bow()
		unit.play("idle")
		unit.intent = RtsUnit.Skills.label(mode)
		if unit.magic.search_after > 0:
			unit.magic.search_after -= 1
			return true
		# 5F6280..5F63E2. Use the match's saved RNG and retain the
		# current attack even after a target leaves the search circle.
		if mode in [14, 17]:
			unit.magic.search_after = 30 + int(game.call("_draw_sample")) % 30
		else:
			unit.magic.search_after = 5
		var radius := maxf(unit.sight_radius(), unit.data.range + 6.0)
		var best := radius * radius
		for other in game.units:
			var d := _distance_squared(unit, other)
			if d <= best and _valid(game, unit, other, mode, hold):
				unit.transient_target = other
				best = d
		target = unit.transient_target as RtsUnit
	if target != null:
		if hold:
			game.combat._attack(unit, target, target.position + Vector3.UP, delta)
		else:
			game.combat._fight(unit, target, delta, false)
	return true


static func _distance_squared(a: RtsUnit, b: RtsUnit) -> float:
	var d := a.position - b.position
	return d.x * d.x + d.z * d.z


static func _valid(game: RtsMatch, unit: RtsUnit, other: RtsUnit, mode: int, hold: bool) -> bool:
	if not is_instance_valid(other) or other == unit or not other.alive or other.map_index != unit.map_index \
			or other.aboard != null or other.indoors or other.garrison_gate != null or other.in_training \
			or other.inside_mine() or other.magic.effects.has(37) or other.side < 0:
		return false
	if mode == 14 and other.side != unit.side:
		return false
	if mode in [31, 39] and not game.can_target_unit(unit, other):
		return false
	if (other.on_wall() or other.is_ship()) and unit.kind not in RtsUnit.RANGED:
		return false
	if not hold:
		return true
	var distance := sqrt(_distance_squared(unit, other))
	var reach := float(unit.data.range)
	if unit.kind not in RtsUnit.RANGED:
		reach = maxf(reach, unit.collision_radius() + other.collision_radius() + 0.04)
	if distance > reach or distance < float(unit.data.get("min_range", 0)):
		return false
	if other.on_wall():
		return game.combat._clear_to_wall(unit.position, other)
	var map := game.maps[unit.map_index]
	return map.clear_shot(unit.position, other.position + Vector3.UP,
			Rect2i(map.world_to_cell(other.position), Vector2i.ONE), [], other.is_ship())


static func movable(caster: RtsUnit, unit: RtsUnit) -> bool:
	return unit != caster and unit.side == caster.side and unit.map_index == caster.map_index \
			and unit.on_ground() and unit.aboard == null and not unit.magic.anchored() \
			and (unit.kind == "general" or unit.kind in RtsUnit.SOLDIERS)


static func recall(game: RtsMatch, caster: RtsUnit, selected: RtsUnit, radius: int) -> int:
	var region := game.maps[caster.map_index]
	var origin := region.world_to_cell(caster.position)
	var center := region.world_to_cell(selected.position)
	var post = game._gate_posts.get(caster.map_index)
	var outside: bool = post != null and post.wall.is_exterior(caster.position)
	var movers: Array[RtsUnit] = [selected]
	var blockers: Array[RtsUnit] = []
	for other in game.units:
		if other.map_index != caster.map_index or not other.on_ground() or other.aboard != null:
			continue
		blockers.append(other)
		var diff := (region.world_to_cell(other.position) - center).abs()
		if other != selected and maxi(diff.x, diff.y) <= radius and movable(caster, other):
			movers.append(other)
	var count := 0
	for unit in movers:
		var free := func(cell: Vector2i) -> bool:
			if not region.is_open(cell) or not region.playable_cells.has_point(cell):
				return false
			var point := region.cell_center(cell)
			if post != null and post.wall.is_exterior(point) != outside:
				return false
			for body in blockers:
				var gap := unit.collision_radius() + body.collision_radius()
				var d := Vector2(point.x - body.position.x, point.z - body.position.z)
				if d.length_squared() < gap * gap or region.world_to_cell(body.position) == cell:
					return false
			return true
		var cell := Cells.find_cell(region.playable_cells.size, origin, free, 1, 10)
		if cell == Cells.MISSING:
			continue
		var dest := region.cell_center(cell)
		for pos: Vector3 in [unit.position, dest]:
			if unit.side != 0 and region.scouting and not region.can_see(pos):
				continue
			var point := pos + Vector3.UP * 0.13
			var mark := Sigil.new(24, false, count > 0, pos == unit.position)
			game._animate_effect(unit.map_index, mark, point, point, Sigil.duration(24))
		unit.clear_orders()
		unit.guard_map = -1
		unit.returning_to_post = false
		unit.position = dest
		count += 1
	return count
