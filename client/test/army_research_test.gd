extends SceneTree
## Real academy completions and combat, including conversion from worker to soldier.
const Research := preload("res://scripts/rts/economy/academy_research.gd")
const Arsenal := preload("res://scripts/rts/economy/arsenal_production.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var game := RtsMatch.new()
	game.treasury = 10000
	game.stocks[0] = RtsStock.new({"wood": 10000, "iron": 10000})
	var academy := RtsStructure.new()
	academy.kind = "academy"
	academy.progress = 1
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/mission.json")).units
	var soldier := RtsUnit.new()
	var general := RtsUnit.new()
	var enemy := RtsUnit.new()
	for unit in [soldier, general, enemy]:
		root.add_child(unit)
	soldier.configure("archer", 0, 0, stats.archer)
	general.configure("general", 0, 0, stats.commander)
	enemy.configure("archer", 1, 0, stats.archer)
	var combat := RtsCombat.new(game)
	var attacker := RtsUnit.new()
	attacker.kind = "archer"
	attacker.data = {"damage": 100}
	check(combat._damage(attacker, soldier) == 100 and soldier.sight_radius() == 12, "Baseline combat")
	var research := Research.new(game, 2)
	research.officer = general
	soldier.research = research
	general.research = research
	check(soldier.data.damage == 14.5 and soldier.data.min_damage == 12 and soldier.data.max_damage == 17,
			"Starting technologies apply to attack and both bounds")
	check(soldier.data.range == 7.5 and soldier.sight_radius() == 14 and soldier.data.speed == 4.5,
			"Bow range and vision increase together")
	check(enemy.data.damage == 8.5 and enemy.data.range == 5.5 and enemy.sight_radius() == 12,
			"Shared definitions and enemy unaffected")
	for family in range(11, 16):
		var started := research.start(academy, family)
		check(started, "Start military research family %d" % family)
		if not started:
			continue
		research.advance(research.current(academy).ticks * Research.STEP)
		soldier.refresh_research()
		general.refresh_research()
		if family == 13:
			check(combat._damage(attacker, soldier) == 91, "Arrows use shields")
			attacker.kind = "swordsman"
			check(combat._damage(attacker, soldier) == 94, "Melee uses armour")
	soldier.refresh_research()
	check(soldier.data.speed == 5.5 and soldier.data.min_damage == 14 and soldier.data.max_damage == 19
			and soldier.data.range == 8.5 and soldier.sight_radius() == 15, "Recalculation is idempotent")
	check(general.data.range == stats.commander.range and general.data.damage == 43 and general.sight_radius() == 15,
			"General gets attack and vision without bow range")
	attacker.data.damage = 9
	check(combat._damage(attacker, general) == 8, "Defence truncates retained damage")
	attacker.data.damage = 1
	check(combat._damage(attacker, general) == 1, "Defence cannot cancel a hit")
	soldier.change_role("worker", stats.worker)
	check(soldier.sight_radius() == 13 and soldier.data.damage == 0 and soldier.research_defense(true) == 0,
			"Worker receives sight only from military technology")
	soldier.change_role("spearman", stats.spearman)
	check(soldier.data.hp == 230 and soldier.data.damage == 20 and soldier.data.range == 2.0
			and combat._damage(soldier, enemy) == 20, "Training applies military research to fixed attacks")
	soldier.research = null
	check(soldier.data.damage == 12 and soldier.sight_radius() == 12, "Removing research restores base values")
	_check_equipment(game, academy, research, combat, attacker, enemy)
	for node in [attacker, enemy, general, soldier, academy, game]:
		node.free()
	print("Army research: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _check_equipment(game: RtsMatch, academy: RtsStructure, research: Research,
		combat: RtsCombat, attacker: RtsUnit, enemy: RtsUnit) -> void:
	var stats := {"label": "三弓床弩", "model": "ballista", "hp": 600, "damage": 40, "speed": 2.6,
			"range": 12.0, "min_range": 2.5, "period": 2.3, "seconds": 24.0,
			"cost": {"gold": 30, "wood": 100, "iron": 50}}
	game.config = {"units": {"ballista": stats}}
	var site := RtsStructure.new()
	site.kind = "arsenal"
	site.progress = 1.0
	game.structures.append(site)
	var operator := RtsUnit.new()
	operator.assigned = site
	operator.indoors = true
	site.reserved_jobs[operator] = ""
	game.research = Research.new(game, 2)
	check(Arsenal.enqueue(game, site) and Arsenal.enqueue(game, site), "Queue two vehicles")
	game.research = null
	Arsenal.advance(game, site, 1.0)
	check(site.queue[0].remaining == 23.0, "No research keeps the base rate")
	game.research = Research.new(game, 1)
	Arsenal.advance(game, site, 1.0)
	check(is_equal_approx(site.queue[0].remaining, 21.8), "First 25 percent adds two whole work points")
	game.research = research
	Arsenal.advance(game, site, 1.0)
	check(is_equal_approx(site.queue[0].remaining, 20.3), "Two tiers add five work points")
	var vehicle := RtsUnit.new()
	root.add_child(vehicle)
	vehicle.research = research
	vehicle.configure("ballista", 0, 0, stats)
	check(is_equal_approx(vehicle.travel_speed(), 4.6) and combat._damage(vehicle, enemy) == 48
			and vehicle.sight_radius() == 14 and vehicle.data.range == 14,
			"New ballista uses two equipment tiers independently of three army tiers")
	attacker.data.damage = 100
	attacker.kind = "archer"
	check(combat._damage(attacker, vehicle) == 95, "Equipment shield resists arrows")
	attacker.kind = "swordsman"
	check(combat._damage(attacker, vehicle) == 97, "Equipment armour resists melee")
	for family in range(7) + range(16, 22):
		if research.start(academy, family):
			research.advance(research.current(academy).ticks * Research.STEP)
		else:
			check(false, "Start research family %d" % family)
	Arsenal.advance(game, site, 1.0)
	check(is_equal_approx(site.queue[0].remaining, 18.5) and site.queue[0].duration == 24.0
			and site.queue[1].remaining == 24.0, "New technology advances only the active vehicle")
	vehicle.refresh_research()
	vehicle.refresh_research()
	check(is_equal_approx(vehicle.travel_speed(), 5.6) and combat._damage(vehicle, enemy) == 52
			and vehicle.sight_radius() == 15 and vehicle.data.range == 15 and vehicle.data.min_range == 2.5
			and vehicle.research_defense(true) == 8 and vehicle.research_defense(false) == 4
			and is_equal_approx(vehicle.data.period, 2.3 + 3 * Research.STEP), "Equipment refresh is idempotent")
	vehicle.research = null
	check(vehicle.data.damage == 40 and vehicle.data.period == 2.3 and vehicle.sight_radius() == 12
			and vehicle.research_defense(true) == 0, "Removing equipment research restores base stats")
	game.structures.erase(site)
	operator.free()
	site.free()
	vehicle.free()
