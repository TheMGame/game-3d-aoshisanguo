extends RefCounted
## Skirmish AI, driven by the match's saved simulation clock and random stream.
const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const Skills := preload("res://scripts/rts/units/general_skills.gd")
const DAY := 12 * 26
const CAST := 4 * 26 + 7
const TRAIN := 10 * 26 + 3


static func advance(game: RtsMatch, step: int) -> void:
	# 606E32 / 604A68. The first hour is 1, the first phase is 0.
	var phase := step % DAY
	if phase not in [CAST, TRAIN] or game.paused or game.finished:
		return
	var sides := int(game.config.get("skirmish", {}).get("ai", 0))
	var draw := Callable(game, "_draw_sample")
	if sides < 1 or not draw.is_valid():
		return
	# A cast may kill another general or change map occupancy during this pass.
	for caster: RtsUnit in game.units.duplicate():
		if not is_instance_valid(caster) or not caster.alive or caster.kind != "general" or caster.magic.locked() \
				or caster.side <= 0 or caster.side > sides or caster.unlocked_skills.is_empty():
			continue
		if caster.magic.preferred.is_empty():
			caster.magic.preferred = _preferences(caster.data.get("model_id", ""), draw)
		if phase == TRAIN:
			_spend(caster)
		elif RtsMatch.SkillCast.fighter(caster) and caster.cooldown <= 0.0:
			_cast(game, caster, draw)


static func _preferences(model: String, draw: Callable) -> Array[int]:
	# 601BF0. Pick from the whole class, including skills still to be learned.
	var category := Skills.MODELS.find(model)
	var pair: Array[int] = []
	if category < 0:
		return pair
	# Bound retries for a stalled random source. Never invent a second choice.
	for attempt in 20:
		var roll := int(draw.call()) % 100
		var offset := 0 if roll < 20 else (3 if roll < 40 else 6)
		var id: int = Skills.COMMON[category][offset + int(draw.call()) % 3]
		if id not in pair:
			pair.append(id)
			if pair.size() == 2:
				return pair
	return []


static func _choose(caster: RtsUnit, draw: Callable) -> int:
	# 6042F0. Only the preferred draw avoids repeating the previous skill.
	var active: Array[int] = []
	var preferred: Array[int] = []
	for id in caster.unlocked_skills:
		if id >= 43 and id <= 50:
			continue
		active.append(id)
		if id in caster.magic.preferred:
			preferred.append(id)
	if active.is_empty():
		return -1
	if not preferred.is_empty() and int(draw.call()) % 2 == 1:
		var pick := preferred[int(draw.call()) % preferred.size()]
		if pick != caster.magic.last_skill:
			return pick
	return active[int(draw.call()) % active.size()]


static func _spend(caster: RtsUnit) -> void:
	# 604B70 / 604C70. Spend on preferences in order. Below level 9, a
	# learned preference (even maxed) suppresses the single-point fallback.
	var matched := false
	for id in caster.magic.preferred:
		if id not in caster.unlocked_skills or id not in Rules.SUPPORTED:
			continue
		matched = true
		while caster.magic.improve(caster, id):
			pass
	if caster.combat_level < 9 and matched:
		return
	for id in caster.unlocked_skills:
		if caster.magic.points(caster.combat_level) <= 0:
			return
		if caster.combat_level < 9:
			if not caster.magic.ranks.has(id) and caster.magic.improve(caster, id):
				return
		else:
			while caster.magic.improve(caster, id):
				pass


static func _cast(game: RtsMatch, caster: RtsUnit, draw: Callable) -> void:
	var id := _choose(caster, draw)
	# 604B1D..604B64. One choice per turn, with no cheaper substitute.
	# 604A40 returns immediately. 52 uses the team selector even though
	# its effect needs an enemy, so it cannot produce a legal team target.
	if id not in Rules.SUPPORTED or id in [9, 41, 42, 52] or not RtsMatch.SkillCast.blocked(game, caster, id).is_empty():
		return
	var info := Rules.describe(id)
	var region := game.maps[caster.map_index]
	var origin := region.world_to_cell(caster.position)
	if id == 4:
		for body in game.units:
			if body.alive or body.remains == null or body.summon_id >= 0 or body.map_index != caster.map_index \
					or body.kind not in RtsUnit.SOLDIERS + ["general", "commander", "worker"]:
				continue
			var cell := region.world_to_cell(body.position)
			if Rules.in_range(origin, cell, caster.combat_level):
				RtsMatch.SkillCast.request(game, caster, id, null, cell, caster.side)
				return
		return
	if id == 6:
		var cell := preload("res://scripts/rts/map/opening_workers.gd").find_cell(region.playable_cells.size, origin, region.is_open, 1, 2)
		if cell.x >= 0:
			RtsMatch.SkillCast.request(game, caster, id, null, cell, caster.side)
		return
	var team: bool = info.target in ["ally", "own"] or id == 25
	var target := _member(game, caster, draw, id) if team else _enemy(game, caster)
	if target == null:
		return
	if info.target == "ground":
		var cell := game.maps[caster.map_index].world_to_cell(target.position)
		RtsMatch.SkillCast.request(game, caster, id, null, cell, caster.side)
	else:
		RtsMatch.SkillCast.request(game, caster, id, target, Vector2i(-1, -1), caster.side)


static func _member(game: RtsMatch, caster: RtsUnit, draw: Callable, id := -1) -> RtsUnit:
	# 4A4790 / 604750. The team includes its leader. Without a team,
	# the AI does not substitute unrelated allies or target itself.
	var team: Array[RtsUnit] = [caster]
	for unit in game.units:
		if unit.alive and unit.commander == caster and unit.side == caster.side and unit != caster:
			team.append(unit)
	if team.size() == 1:
		return null
	var pick := team[int(draw.call()) % team.size()]
	var map := game.maps[caster.map_index]
	var origin := map.world_to_cell(caster.position)
	# Try a random slot, then search the formation in order.
	team.push_front(pick)
	for unit in team:
		if id == 24 and unit == caster:
			continue
		if unit.map_index != caster.map_index or not RtsMatch.SkillCast.fighter(unit):
			continue
		var delta := (map.world_to_cell(unit.position) - origin).abs()
		if delta.x + delta.y < Rules.cast_range(caster.combat_level):
			return unit
	return null


static func _enemy(game: RtsMatch, caster: RtsUnit) -> RtsUnit:
	# 604572 / 4B3C30 / 4ADB50. Query by pixel radius, then inspect up to
	# 100 entries in map scan order, from the top row and the left column.
	var map := game.maps[caster.map_index]
	var reach := Rules.cast_range(caster.combat_level) * Rules.CELL
	var found: Array[RtsUnit] = []
	for unit in game.units:
		if unit.map_index == caster.map_index and unit.side >= 0 and game.can_target_unit(caster, unit) \
				and unit.aboard == null and Rules.pixel_distance(caster.position, unit.position) <= reach:
			found.append(unit)
	found.sort_custom(func(a: RtsUnit, b: RtsUnit) -> bool:
		var first := map.world_to_cell(a.position)
		var second := map.world_to_cell(b.position)
		return first.y < second.y if first.y != second.y else first.x < second.x)
	for i in mini(found.size(), 100):
		var unit := found[i]
		if RtsMatch.SkillCast.fighter(unit) or unit.kind in RtsUnit.ENGINES:
			return unit
	# 4B3E02 / 6045B1 / 6046D3. Without a military match the original
	# query's nearest handle remains. The ordinary cast rules still apply.
	var nearest: RtsUnit
	var best := reach + 1
	for unit in found:
		var distance := Rules.pixel_distance(caster.position, unit.position)
		if distance < best:
			nearest = unit
			best = distance
	return nearest
