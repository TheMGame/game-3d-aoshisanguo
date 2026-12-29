extends SceneTree
## Godot --headless --path client --script res://test/skirmish_progress_test.gd
## Exercise the real match and save path, with combat encounters staged deterministically.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
var game: Opening
var ui: Control
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1
	return ok


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 14, "cities": 8, "ai": 7, "difficulty": 2, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	check(game.config.scenario_name == "风云再起" and game.maps.size() == 9, "Eight cities plus exterior")
	check(game.units.filter(func(u): return u.kind == "general").size() == 8, "One opening general per faction")
	var hero := game.spawn_unit("general", 0, 0, game.units[5].position, 173)
	game.inns.pool.erase(173)
	var index := game.units.find(hero)
	_test_office(hero)
	_test_link(hero)
	_test_shots(index)
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish progression: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _test_office(hero: RtsUnit) -> void:
	check(hero.data.label == "张昭" and hero.data.hp == 470 and hero.defense(true) == 9, "Zhang Zhao baseline")
	check(hero.unlocked_skills == [3], "Starts with medical skill")
	check(game.appoint_officer(game.Office.SCIENCE, hero) and hero.combat_xp == 0, "Appointment has no immediate reward")
	game.elapsed = (game.InnRecruitment.PERIOD - 2) * game.STEP_SECONDS
	game.advance(game.STEP_SECONDS)
	check(hero.combat_xp == 0, "No reward before weekly rollover")
	game.advance(game.STEP_SECONDS)
	check(hero.combat_xp == 3 and hero.combat_level == 1, "Office awards three XP")
	hero.gain_combat_xp(24)
	game.elapsed = (game.InnRecruitment.PERIOD * 2 - 1) * game.STEP_SECONDS
	game.advance(game.STEP_SECONDS)
	check(hero.combat_level == 1 and hero.combat_xp == 30, "Full gauge waits for next check")
	hero.health = 1
	hero.stamina = 24
	game.advance(game.STEP_SECONDS)
	check(hero.combat_level == 2 and hero.combat_xp == 0 and hero.defense(false) == 11
			and hero.data.min_damage == 33 and hero.data.max_damage == 42
			and hero.health == 550 and hero.stamina == 100, "L2 promotion from office XP")
	ui._choose([hero] as Array[RtsUnit], false)
	ui._refresh_text()
	check(hero.unlocked_skills == [3, 36] and "医疗、失蹄" in ui.worker_hud.opening._grid.tooltip_text,
			"Skill unlocks reach the selection panel")
	var spear := game.units[6]
	check(spear.kind == "spearman" and spear.data.min_damage == 20 and spear.data.max_damage == 25
			and spear.defense(false) == 8 and game.combat._damage(hero, spear) == 34, "Spear profile and neutral condition")
	var enemy := game.spawn_unit("archer", 1, 0, hero.position)
	enemy.health = 1
	hero.cooldown = 0
	game.combat._attack(hero, enemy, enemy.position, game.STEP_SECONDS)
	check(not enemy.alive and hero.combat_xp == 10, "Real melee attack grants ten XP")
	game.combat._hit(enemy, 50, false, 0, Vector3.INF, hero.kind, hero)
	check(hero.combat_xp == 10, "Dead target cannot award twice")
	hero.health = 213


func _test_link(hero: RtsUnit) -> void:
	var officer := game.units[5]
	var troop := game.units[6]
	ui._choose([hero, officer, troop] as Array[RtsUnit], false)
	ui._link_troops(hero, true)
	ui._refresh_text()
	check(officer.commander == null and troop.commander == hero, "Only the troop attaches")
	check(ui._command_row.get_children().any(func(b): return b.get_meta("caption", "") == "解散"),
			"Second general does not block disbanding")
	ui._link_troops(hero, false)
	check(troop.commander == null, "Disband")
	ui._choose([] as Array[RtsUnit], false)


func _test_shots(hero_index: int) -> void:
	var point := game.units[hero_index].position
	var bow := game.spawn_unit("crossbowman", 1, 0, point)
	var victim := game.spawn_unit("swordsman", 0, 0, point)
	var bow_index := game.units.find(bow)
	var victim_index := game.units.find(victim)
	bow.gain_combat_xp(80)
	victim.health = 1
	game.combat._shoot(bow, victim, bow.position, victim.position)
	var data := Snapshot.new().capture(ui)
	check(data.arrows.size() == 3 and bow.combat_xp == 80, "No XP at launch")
	if not check(Snapshot.valid(data), "Mid-flight save"):
		return
	for invalid in [Vector2i(1, 101), Vector2i(2, -1), Vector2i(5, 0), Vector2i(6, 0)]:
		data.units[bow_index].combat_level = invalid.x
		data.units[bow_index].combat_xp = invalid.y
		check(not Snapshot.valid(data), "Reject invalid soldier state %s" % invalid)
	data.units[bow_index].combat_level = 1
	data.units[bow_index].combat_xp = 80
	if not check(Snapshot.new().restore(ui, data), "Restore with three bolts in flight"):
		return
	var hero := game.units[hero_index]
	check(hero.unlocked_skills == [3, 36], "Read back unlocked skills without private data")
	check(hero.combat_level == 2 and hero.combat_xp == 10 and hero.health == 213 and hero.data.hp == 550,
			"Restoring a wounded general neither heals nor loses growth")
	bow = game.units[bow_index]
	victim = game.units[victim_index]
	check(game.combat._arrows.all(func(a): return a.shooter == bow and a.target == victim), "Restore exact shooter")
	game.combat.tick_arrows(1.0)
	check(not victim.alive and bow.combat_xp == 100, "Bolt reaches target after load")
	game.advance(game.STEP_SECONDS)
	check(bow.combat_level == 2 and bow.combat_xp == 0, "AI soldier levels in the same match")
	game.combat.tick_arrows(1.0)
	check(bow.combat_xp == 0, "Burst credits a single kill")
	for row in data.units:
		row.erase("combat_level")
		row.erase("combat_xp")
		for key in ["magic", "combat_condition", "lacks_rations", "stance", "guard_map", "guard_origin", "returning_to_post", "military_title", "military_loyalty"]:
			row.erase(key)
	for arrow in data.arrows:
		arrow.erase("shooter")
	if not check(Snapshot.valid(data) and Snapshot.new().restore(ui, data), "Restore legacy snapshot"):
		return
	game.combat.tick_arrows(1.0)
	check(game.units[hero_index].combat_level == 1 and game.units[bow_index].combat_xp == 0
			and not game.units[victim_index].alive, "Missing shooter still damages without credit")
