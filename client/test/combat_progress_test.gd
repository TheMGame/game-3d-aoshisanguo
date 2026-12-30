extends SceneTree
## Godot --headless --path client --script res://test/combat_progress_test.gd
const Research := preload("res://scripts/rts/economy/academy_research.gd")
const Troops := preload("res://scripts/rts/map/opening_troops.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _unit(kind: String, stats: Dictionary) -> RtsUnit:
	var unit := RtsUnit.new()
	root.add_child(unit)
	unit.configure(kind, 0, 0, stats)
	return unit


func _progress(unit: RtsUnit, level: int, xp: int, label: String) -> void:
	check(unit.combat_level == level and unit.combat_xp == xp
			and unit.data.get("level", -1) == level and unit.data.get("experience", -1) == xp,
			"%s (expected L%d, XP %d)" % [label, level, xp])


func _run() -> void:
	var units: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/mission.json")).units
	var game := RtsMatch.new()
	var research := Research.new(game, 2)
	_check_rules()
	_check_general(units, research)
	_check_soldier(units, research)
	_check_streak(units)
	_check_worker(units)
	game.free()
	print("Combat progress: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _check_rules() -> void:
	for general in [false, true]:
		var limits := [30, 40, 50, 60, 70, 80, 90, 100, 120] if general else [100, 32, 40, 48, 64]
		check(RtsUnit.Progress.max_level(general) == limits.size(), "Level cap")
		for i in limits.size():
			check(RtsUnit.Progress.limit(general, i + 1) == limits[i], "XP limit %s L%d" % [general, i + 1])
	for kind in RtsUnit.SOLDIERS:
		check(RtsUnit.Progress.award(kind, "general") == 20 and RtsUnit.Progress.award(kind, "archer") == 20
				and RtsUnit.Progress.award("general", kind) == 10, "Kill awards for " + kind)
		check(RtsUnit.Progress.award(kind, "general", false) == 1 and RtsUnit.Progress.award(kind, "archer", false) == 3
				and RtsUnit.Progress.award("general", kind, false) == 1, "Non-hostile awards for " + kind)
	check(RtsUnit.Progress.award("general", "general", false) == 1, "Non-hostile officer casualty")
	check(RtsUnit.Progress.award("worker", "general", false) == 0 and RtsUnit.Progress.award("archer", "worker", false) == 0,
			"No non-hostile awards for or from workers")
	check(RtsUnit.Progress.award("general", "general") == 20, "General defeats general")
	check(RtsUnit.Progress.award("worker", "general") == 0 and RtsUnit.Progress.award("archer", "worker") == 0
			and RtsUnit.Progress.award("ballista", "archer") == 0, "No combat XP outside troops and generals")


func _check_general(units: Dictionary, research: Research) -> void:
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json"))
	config.commander_stats = units.commander
	var pool: Array = JSON.parse_string(FileAccess.get_file_as_string(Troops.POOL_PATH))
	var people := Troops.general_definitions(pool, config, Color.WHITE)
	var stats: Dictionary = people[173]
	var classes := {}
	for profile in people.values():
		classes[profile.model] = [profile.min_damage, profile.max_damage, profile.armour, profile.shield]
	check(classes == {"warrior": [35, 44, 8, 8], "defender": [29, 37, 10, 10],
			"mystic": [27, 36, 7, 7], "strategist": [31, 40, 9, 9]}, "Four distinct general profiles")
	var original := stats.duplicate(true)
	var hero := _unit("general", stats)
	var peer := _unit("general", stats)
	check(stats.label == "张昭" and hero.data.hp == 470 and hero.data.intelligence == 91
			and hero.data.strength == 34 and hero.data.leadership == 61, "Zhang Zhao starting profile")
	_progress(hero, 1, 0, "New general")
	hero.health = 51
	hero.gain_combat_xp(29)
	check(not hero.advance_combat_level() and hero.health == 51, "Below threshold does not heal")
	_progress(hero, 1, 29, "General below threshold")
	hero.gain_combat_xp(1)
	check(hero.advance_combat_level(), "Exact threshold promotes general")
	_progress(hero, 2, 0, "General after promotion")
	check(hero.data.hp == 550 and hero.health == 550 and hero.data.intelligence == 95
			and hero.data.strength == 36 and hero.data.leadership == 63, "L2 HP, intelligence, strength, leadership")
	check(hero.data.damage == 37 and hero.data.min_damage == 33 and hero.data.max_damage == 42
			and hero.defense(false) == 11 and hero.defense(true) == 11, "Strategist L2 combat bonuses")
	hero.health = 224
	hero.restore_combat(2, 39)
	hero.research = research
	hero.refresh_research()
	hero.refresh_research()
	_progress(hero, 2, 39, "Research retains restored experience")
	check(hero.health == 224 and hero.data.hp == 550 and hero.data.damage == 43
			and hero.data.intelligence == 95, "Restore and research neither heal nor stack bonuses")
	hero.gain_combat_xp(20)
	check(hero.advance_combat_level() and not hero.advance_combat_level(), "Overflow grants one level")
	_progress(hero, 3, 0, "Extra XP discarded")
	check(hero.health == 630 and hero.data.intelligence == 99 and hero.data.strength == 38
			and hero.data.leadership == 65, "L3 cumulative growth")
	hero.restore_combat(8, 99)
	hero.gain_combat_xp(1)
	check(hero.advance_combat_level(), "Reach general cap")
	hero.gain_combat_xp(20)
	check(not hero.advance_combat_level(), "General cannot promote past L9")
	_progress(hero, 9, 120, "General at cap")
	check(hero.data.min_damage == 47 and hero.data.max_damage == 56 and hero.data.armour == 29,
			"L9 strategist growth plus attack research")
	check(hero.health == 1110 and hero.data.hp == 1110 and hero.data.intelligence == 100
			and hero.data.strength == 50 and hero.data.leadership == 77, "L9 growth and attribute ceiling")
	check(stats == original and peer.data.hp == 470 and peer.data.damage == 35
			and peer.data.intelligence == 91, "Shared general template unchanged")
	_progress(peer, 1, 0, "Other general untouched")
	peer.free()
	hero.free()


func _check_soldier(units: Dictionary, research: Research) -> void:
	var original: Dictionary = units.archer.duplicate(true)
	var soldier := _unit("archer", units.archer)
	var peer := _unit("archer", units.archer)
	soldier.health = 1
	soldier.gain_combat_xp(99)
	check(not soldier.advance_combat_level() and soldier.health == 1, "Recruit needs 100 XP")
	_progress(soldier, 1, 99, "Recruit below threshold")
	soldier.gain_combat_xp(1)
	check(soldier.advance_combat_level() and soldier.health == 170 and soldier.data.damage == 10.5,
			"L2 promotion heals and preserves fractional attack")
	_progress(soldier, 2, 0, "New soldier level")
	soldier.gain_combat_xp(32)
	check(soldier.advance_combat_level(), "L2 soldier needs 32 XP")
	soldier.gain_combat_xp(17)
	soldier.change_role("crossbowman", units.crossbowman)
	_progress(soldier, 3, 17, "Elite promotion retains combat progression")
	check(soldier.data.damage == 8 and soldier.data.min_damage == 6 and soldier.data.max_damage == 10
			and soldier.data.armour == 8 and soldier.data.shield == 10, "L3 bonuses use elite base values")
	soldier.research = research
	soldier.refresh_research()
	_progress(soldier, 3, 17, "Elite retains experience after research")
	check(soldier.data.damage == 14 and soldier.data.min_damage == 12 and soldier.data.max_damage == 16,
			"Research stacks once with elite and combat bonuses")
	soldier.restore_combat(4, 47)
	soldier.gain_combat_xp(20)
	check(soldier.advance_combat_level() and not soldier.advance_combat_level(), "Reach soldier cap once")
	_progress(soldier, 5, 64, "Soldier full final gauge")
	check(soldier.data.damage == 20 and soldier.data.armour == 20 and soldier.data.shield == 22,
			"L5 combat bonuses")
	check(units.archer == original and peer.data.damage == 8.5 and units.crossbowman.damage == 6,
			"Regular and elite definitions unchanged")
	_progress(peer, 1, 0, "Other soldier untouched")
	peer.free()
	soldier.free()


func _check_streak(units: Dictionary) -> void:
	var after := {5: [2, 0], 7: [3, 0], 9: [4, 0], 12: [5, 64]}
	for kind in RtsUnit.REGULARS:
		var troop := _unit(kind, units[kind])
		for kills in range(1, 15):
			troop.gain_combat_xp(RtsUnit.Progress.award(kind, "swordsman"))
			check(troop.advance_combat_level() == after.has(kills), "%s kill %d" % [kind, kills])
			if after.has(kills):
				_progress(troop, after[kills][0], after[kills][1], "Kill streak")
		_progress(troop, 5, 64, "No overflow beyond L5")
		troop.free()


func _check_worker(units: Dictionary) -> void:
	var worker := _unit("worker", units.worker)
	worker.gain_labor(100)
	worker.gain_combat_xp(100)
	check(not worker.advance_combat_level() and worker.combat_xp == 0 and worker.labor_level == 1
			and worker.labor_xp == 100, "Combat XP ignores workers and labor requires strictly over 100")
	worker.gain_labor(1)
	check(worker.labor_level == 2 and worker.labor_xp == 0, "Labor still advances independently")
	worker.change_role("spearman", units.spearman)
	_progress(worker, 1, 0, "New soldier does not inherit labor level")
	worker.free()
