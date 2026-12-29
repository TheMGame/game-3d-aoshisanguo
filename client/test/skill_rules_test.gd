extends SceneTree
## godot --headless --path client --script res://test/skill_rules_test.gd
const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const Skills := preload("res://scripts/rts/units/general_skills.gd")
const Ice := preload("res://scripts/rts/combat/ice_projectile.gd")
const WEAK := {"intelligence": 20, "strength": 10, "leadership": 15}
const STRONG := {"intelligence": 100, "strength": 100, "leadership": 100}

var failures := 0


class FlatRegion extends "res://scripts/rts/map/skirmish_region.gd":
	func ground_position(point: Vector3) -> Vector3:
		return point


func _test_ice() -> void:
	var game := RtsMatch.new()
	game.config = {"skirmish": {"ai": 1}}
	var map := FlatRegion.new()
	game.maps.append(map)
	var ice := Ice.new()
	var cell := Vector2i(106, 100)
	var goal := map.cell_center(cell)
	for kind in ["general", "archer", "worker", "swordsman", "crossbowman", "general"]:
		var unit := RtsUnit.new()
		unit.configure(kind, 1, 0, {"model": "", "hp": 100, "label": kind})
		unit.position = goal
		game.units.append(unit)
	var caster := game.units[0]
	caster.side = 0
	caster.position = map.cell_center(Vector2i(100, 100))
	game.units[3].side = 0
	game.units[4].position.x += 2.0
	game.units[5].position.x += 3.0
	var launches := []
	ice.fired.connect(func(_map, start, _end, steps): launches.append([start, steps]))
	check(not ice.launch(game, caster, Vector2i.ZERO, 0), "Ice stays on map")
	check(not ice.launch(game, caster, Vector2i(120, 100), 0), "Ice range")
	check(ice.launch(game, caster, cell, 0) and launches.size() == 1 and launches[0][1] == 8,
			"Ice travels 6 cells in 8 steps")
	for step in 4:
		ice.advance(game)
	var rows := ice.capture()
	var bad := rows.duplicate(true)
	bad[0].left = 9
	check(not ice.restore(game, bad) and ice.capture() == rows, "Reject long flights without mutation")
	check(ice.restore(game, rows) and launches.size() == 2 and launches[1][1] == 4
			and launches[1][0] == (caster.position + goal) / 2, "Restore visual mid-flight")
	rows[0].left = 1
	game.units[1].position.x += 4.0
	game.units[5].position = goal
	caster.alive = false
	for step in 3:
		ice.advance(game)
	check(game.units[5].magic.effects.is_empty(), "Ice waits for impact")
	ice.advance(game)
	check(ice.capture().is_empty(), "Ice consumed")
	for i in game.units.size():
		check(game.units[i].magic.effects.has(40) == (i in [4, 5]), "Ice recipient %d" % i)
		game.units[i].free()
	map.free()
	game.free()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _slots() -> void:
	var soldier := RtsUnit.new()
	soldier.configure("swordsman", 0, 0, {"model": "", "hp": 180, "label": "sword"})
	var state := soldier.magic
	for id in [38, 15, 43, 44]:
		check(state.grant(Rules.describe(id)), "Grant slot %d" % id)
	state.absorb(40)
	check(state.ordered().map(func(s): return s.id) == [43, 15, 44], "A vacant slot does not compact the other bank")
	var data := state.capture()
	check(state.restore(soldier, data), "Slot round trip")
	state.grant(Rules.describe(15, 2))
	state.grant(Rules.describe(2, 2))
	check(state.ordered().map(func(s): return s.id) == [2, 43, 15, 44], "Refill earliest empty slot and refresh in place")
	var bad := state.capture()
	bad.active[-1][5] = bad.active[0][5]
	check(not RtsUnit.SkillState.valid(bad, false, 1), "Reject duplicate modifier slots")
	for row in data.active:
		row.pop_back()
	check(state.restore(soldier, data) and state.effects[15].slot == 0, "Load old five-column modifiers")
	soldier.free()


func _initialize() -> void:
	var seen := 0
	var available := 0
	var dump := "--dump" in OS.get_cmdline_user_args()
	for id in range(-1, 54):
		if Skills.label(id).is_empty():
			check(Rules.describe(id).is_empty(), "Unknown ID %d" % id)
			continue
		for rank in range(Rules.MAX_RANK + 1):
			var context := "%s rank %d" % [Skills.label(id), rank]
			var info := Rules.describe(id, rank)
			var passive := id >= 43 and id <= 50
			check(info.id == id and info.rank == rank and info.passive == passive, context)
			check(info.group == int(passive) and info.duration >= -1, context)
			if id == 24:
				check(info.count == 1 + rank and info.radius == rank, context)
			elif id not in [6, 9]:
				check(info.radius == info.count * 0.5, context)
			check(info.cost == Rules.mana_cost(id, rank, STRONG), context)
			check(info.cost == 0 if passive else info.cost > 0, context)
			if info.supported:
				check(info.target != "", context)
				available += 1
			if dump:
				print(JSON.stringify([info, Rules.mana_cost(id, rank, WEAK),
						Rules.mana_cost(id, rank, {}), Rules.attack(129, id, rank), Rules.defense(6, id, rank)]))
			seen += 1
	check(seen == 441 and available == Rules.SUPPORTED.size() * 9, "49 skills and 9 ranks")
	check(Rules.describe(3, -1).is_empty() and Rules.describe(3, 9).is_empty(), "Rank bounds")
	for id in Rules.FIELDS:
		check(Rules.describe(id).supported and Rules.describe(id).target == ("enemy" if id in [18, 19] else "ground"),
				"Field target %s" % Skills.label(id))
	check(Rules.describe(5, 8).amount == 20 and Rules.describe(5).field_steps == 2000, "Fire object damage")
	check(Rules.describe(6).radius == 0.625 and Rules.describe(6).durability == 200, "Trap contact and wear")
	check(Rules.describe(18, 8).amount == 130 and Rules.describe(19, 8).amount == 110, "Projectile damage")
	check(Rules.describe(23).radius == 5 and Rules.describe(23).field_steps == 100, "Storm field")
	check(Rules.describe(25, 8).field_steps == 930 and Rules.describe(25).radius == 2, "Barrier")
	check(Rules.describe(27).field_steps == 300 and Rules.describe(27, 8).duration == 5400
			and Rules.describe(27, 8).radius == 5, "Poison cloud and status clocks")
	check(Rules.describe(30, 8).radius == 5 and Rules.describe(30, 8).amount == 110, "Vortex")
	check(Rules.describe(42).radius == 2.5 and Rules.describe(42, 8).amount == 100, "Parent rock")
	for level in range(1, 10):
		check(Rules.cast_range(level) == [9, 10, 10, 11, 11, 12, 12, 14, 14][level - 1], "Range")
	check(Rules.in_range(Vector2i.ZERO, Vector2i(9, 3), 1), "Rounded cell range includes sqrt(90)")
	check(not Rules.in_range(Vector2i.ZERO, Vector2i(9, 4), 1), "Rounded cell range excludes sqrt(97)")
	check(Rules.distance(Vector2i(99, 12)) == 100 and Rules.distance(Vector2i(100, 12)) == 100,
			"Lookup rounds but the long-distance calculation truncates")
	check(Rules.affects(Vector3.ZERO, Vector3(0.5, 5, 0), 1)
			and not Rules.affects(Vector3.ZERO, Vector3(0.5, 0, 0.25), 1), "Effect circle ignores height")
	check(Rules.mana_cost(18, 0, WEAK) == 64 and Rules.mana_cost(24, 0, {}) == 80, "Three deficits")
	check(Rules.mana_cost(3, 0, WEAK) == 52 and Rules.mana_cost(3, 0, STRONG) == 50, "Heal cost")
	check(Rules.healed_hp(70, 250, 0) == 170 and Rules.healed_hp(70, 250, 8) == 250, "Heal cap")
	check(Rules.healed_hp(0, 150, 8) == 0 and Rules.describe(3, 8).radius == 3.0, "No revival")
	check(Rules.describe(36, 4).cost == 50 and Rules.describe(36, 5).cost == 145, "Dismount cost step")
	check(Rules.describe(36, 4).radius == 0.5 and Rules.describe(36, 5).radius == 1.0, "Dismount area")
	check(Rules.describe(41).self_centered and Rules.describe(41).target == "enemy", "Shout origin")
	check(Rules.describe(9, 8).self_centered and Rules.describe(9, 8).radius == 25.0, "Exploration area")
	check(Rules.describe(15).count == 0 and Rules.attack(100, 15, 8) == 170, "Last stand")
	check(Rules.describe(26).flags == 0x400 and Rules.describe(26, 8).duration == 720, "Immobilize")
	check(Rules.describe(38, 6).amount == 82 and Rules.describe(38).duration == -1, "Barrier")
	check(Rules.describe(51).duration == 900 and Rules.describe(51, 8).duration == 2100, "Strike duration")
	for rank in range(9):
		var count := 0
		for roll in 100:
			var damage := Rules.strike(23, rank, 1000 + roll)
			check(damage == 23 or damage == 46, "Strike multiplier")
			count += int(damage == 46)
		check(count == [5, 10, 11, 12, 13, 14, 15, 16, 17][rank], "Strike threshold")
	check(Rules.drain(8, true) == {"hp_damage": 78, "horse_damage": 77, "heal": 38}, "Mounted drain")
	check(Rules.drain(0, false) == {"hp_damage": 100, "horse_damage": 0, "heal": 25}, "Drain")
	check(Rules.attack(Rules.attack(91, 2, 0), 29, 0) == 90, "Truncate each modifier")
	check(Rules.defense(Rules.defense(3, 33, 8), 44, 0) == 1, "Clamp each modifier")
	check(Rules.describe(47).interval == 391 and Rules.describe(50, 8).interval == 91, "Passive counters")
	check(Rules.describe(52).target == "enemy" and Rules.describe(52, 8).flags == 0x80, "Sluggish")
	for step in 12:
		check(Rules.action_step(step, 20, false), "Ordinary action")
		check(Rules.action_step(step, 19, false) == (step % 2 == 0), "Exhausted action")
		check(Rules.action_step(step, 20, true) == (step % 2 == 1), "Sluggish action")
		check(Rules.action_step(step, 19, true) == (step % 4 == 1), "Exhausted and sluggish")
	_test_ice()
	_slots()
	check(available == 441 and Rules.SUPPORTED.size() == Skills.NAMES.size(), "All 49 skills in all nine ranks")
	print("Skill rules %d profiles, %d supported, %d failures" % [seen, available, failures])
	quit(1 if failures else 0)
