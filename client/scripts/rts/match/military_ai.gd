extends RefCounted
## Computer rosters and idle stragglers. Active campaign orders take priority.

const Titles := preload("res://scripts/rts/units/general_titles.gd")
const DAY := 26 * 12
const WEEK := DAY * 7
const FORM := 4 * DAY + 9 * 26 + 10
const REGROUP := 4 * 26 + 8
const ENGINE_REGROUP := 3 * DAY + 4 * 26 + 10
const MAX_WAITING := 46
const MIN_SOLDIERS := 5
const MAX_SQUADS := 23
const RADIUS := 12


static func advance(game: RtsMatch, step: int) -> void:
	var week := step % WEEK
	var day := step % DAY
	if step % 26 != 1 and day not in [0, REGROUP] and week not in [FORM, ENGINE_REGROUP]:
		return
	if game.paused or game.finished or game.rival_factions.is_empty():
		return
	if day == REGROUP or week == ENGINE_REGROUP:
		_regroup(game, week == ENGINE_REGROUP)
		return
	var leaders := {}
	for unit in game.units:
		if not unit.alive or unit.summon_id >= 0 or not game.rival_factions.has(unit.side):
			continue
		if unit.kind == "general" and step % 26 == 1:
			Titles.auto_title(game, unit)
		if unit.commander == null:
			continue
		if not _leader_valid(unit) or leaders.get(unit.commander, 0) >= Titles.MAX_FOLLOWERS:
			unit.commander = null
			continue
		leaders[unit.commander] = leaders.get(unit.commander, 0) + 1
	if day == 0:
		_muster(game, leaders)
	elif week == FORM:
		_form(game, leaders)


static func _leader_valid(unit: RtsUnit) -> bool:
	var leader := unit.commander
	return is_instance_valid(leader) and leader != unit and leader.side == unit.side and leader.alive \
			and leader.summon_id < 0 and (leader.kind == "general" or leader.kind in RtsUnit.SOLDIERS)


static func _available(unit: RtsUnit) -> bool:
	return unit.summon_id < 0 and unit.on_ground() and unit.aboard == null and not unit.deployed and unit.flight <= 0 \
			and not unit.magic.controlled() and not unit.magic.anchored() and not unit.magic.locked()


static func _muster(game: RtsMatch, leaders: Dictionary) -> void:
	# 4F4B43 -> 4F4E70. Each city rebuilds a class-105 list at the start
	# of the day. 4503E0 stops at 46. Unit order survives save/restore.
	var counts := {}
	for unit in game.units:
		if unit.has_meta("muster_city"):
			unit.remove_meta("muster_city")
		if unit.kind not in RtsUnit.SOLDIERS or not game.rival_factions.has(unit.side) or not _available(unit) \
				or unit.commander != null or leaders.has(unit) or counts.get(unit.map_index, 0) >= MAX_WAITING:
			continue
		if game.first_building("office", unit.map_index, unit.side) != null:
			unit.set_meta("muster_city", unit.map_index)
			counts[unit.map_index] = counts.get(unit.map_index, 0) + 1


static func _form(game: RtsMatch, leaders: Dictionary) -> void:
	# 4F3623 -> 4F3FC0. One new squad per city on weekday 5, hour 10,
	# step 10. The queue is consumed from the front, not by proximity.
	var squads := {}
	for leader: RtsUnit in leaders:
		squads[leader.side] = squads.get(leader.side, 0) + 1
	var queues := {}
	var generals := {}
	var engines: Array[RtsUnit] = []
	for unit in game.units:
		var city := int(unit.get_meta("muster_city", -1))
		if city >= 0:
			unit.remove_meta("muster_city")
		if not game.rival_factions.has(unit.side) or not _available(unit) or unit.commander != null or leaders.has(unit):
			continue
		if unit.kind == "general":
			var key := Vector2i(unit.side, unit.map_index)
			if not generals.has(key):
				generals[key] = unit
		elif unit.kind in ["catapult", "ballista"]:
			engines.append(unit)
		elif unit.kind in RtsUnit.SOLDIERS and city >= 0:
			if not queues.has(city):
				queues[city] = []
			queues[city].append(unit)
	for city: int in queues:
		var waiting: Array = queues[city]
		var side: int = waiting[0].side
		if squads.get(side, 0) >= MAX_SQUADS or game.first_building("office", city, side) == null:
			continue
		waiting = waiting.filter(func(u): return u.side == side)
		if waiting.size() < MIN_SOLDIERS:
			continue
		var captain: RtsUnit = generals.get(Vector2i(side, city), waiting[0])
		squads[side] = squads.get(side, 0) + 1
		var count := 0
		for recruit: RtsUnit in waiting:
			if recruit == captain:
				continue
			recruit.commander = captain
			count += 1
			if count == Titles.MAX_FOLLOWERS:
				break
		if count < Titles.MAX_FOLLOWERS:
			var engine := _engine(engines, captain, city)
			if engine != null:
				engine.commander = captain


static func _engine(engines: Array[RtsUnit], captain: RtsUnit, city: int) -> RtsUnit:
	# 4F4280 and 4F42CE request class 108 first, then 111. 4F6070 uses
	# 4A0CB0 to rank eligible vehicles of the requested class by distance.
	for kind: String in ["catapult", "ballista"]:
		var best: RtsUnit
		var distance := 0x7fffffff
		for unit in engines:
			if unit.kind != kind or unit.side != captain.side or unit.map_index != city or unit.commander != null:
				continue
			var offset := (captain.position.floor() - unit.position.floor()).abs()
			var gap := int(offset.x + offset.z)
			if gap < distance:
				best = unit
				distance = gap
		if best != null:
			return best
	return null


static func _regroup(game: RtsMatch, engines: bool) -> void:
	# 5039E0 and 4EF800. The radius is Manhattan distance in map
	# cells. A distant idle member receives a move to the leader's cell,
	# even if its leader has already finished moving.
	for unit in game.units:
		if not game.rival_factions.has(unit.side) or not _leader_valid(unit) or not _available(unit):
			continue
		if (unit.kind not in RtsUnit.ENGINES if engines else unit.kind not in RtsUnit.SOLDIERS):
			continue
		if not unit.orders.is_empty() or unit.transient_target != null or not unit.magic.pending.is_empty() \
				or unit.stance != RtsUnit.Stance.ATTACK:
			continue
		var leader := unit.commander
		if not leader.on_ground():
			continue
		var region := game.maps[leader.map_index]
		var goal := region.world_to_cell(leader.position)
		var gap := (region.world_to_cell(unit.position) - goal).abs()
		if unit.map_index != leader.map_index or gap.x + gap.y > RADIUS:
			game.command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, leader.map_index, region.cell_center(goal)), false, unit.side)
