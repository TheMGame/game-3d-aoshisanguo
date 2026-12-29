extends RefCounted
## Keep the computer's field troops linked to real, live generals. Orders
## remain the responsibility of the campaign and combat systems.

const Titles := preload("res://scripts/rts/units/general_titles.gd")


static func advance(game: RtsMatch, step: int) -> void:
	# Local scheduling. Recruit before the first march, then once per hour.
	if step % 26 != 1 or game.paused or game.finished or game.rival_factions.is_empty():
		return
	var leaders := {}
	var members := {}
	var recruits: Array[RtsUnit] = []
	for unit in game.units:
		if not unit.alive or unit.summon_id >= 0 or not game.rival_factions.has(unit.side):
			continue
		if unit.kind == "general":
			Titles.auto_title(game, unit)
			if unit.on_ground() and unit.aboard == null:
				var key := Vector2i(unit.side, unit.map_index)
				if not leaders.has(key):
					leaders[key] = []
				leaders[key].append(unit)
			continue
		if unit.kind not in RtsUnit.SOLDIERS and unit.kind not in RtsUnit.ENGINES:
			continue
		# A marching squad can straddle two maps at a gate. Preserve its link
		# and count occupied seats before assigning additional soldiers.
		var captain := unit.commander
		if game.can_hold_office(captain, unit.side) and members.get(captain, 0) < Titles.MAX_FOLLOWERS:
			members[captain] = members.get(captain, 0) + 1
			continue
		unit.commander = null
		if unit.on_ground() and unit.aboard == null and not unit.deployed and unit.flight <= 0:
			recruits.append(unit)
	for recruit in recruits:
		var nearest: RtsUnit
		var distance := INF
		for leader: RtsUnit in leaders.get(Vector2i(recruit.side, recruit.map_index), []):
			if members.get(leader, 0) >= Titles.MAX_FOLLOWERS:
				continue
			var gap := game._flat_distance(leader.position, recruit.position)
			if gap < distance:
				nearest = leader
				distance = gap
		if nearest != null:
			recruit.commander = nearest
			members[nearest] = members.get(nearest, 0) + 1
