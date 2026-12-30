extends SceneTree
## Godot --headless --path client --script res://test/skirmish_summons_test.gd

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Summons := preload("res://scripts/rts/combat/summoned_units.gd")
const Cast := preload("res://scripts/rts/combat/skill_cast.gd")
const AI := preload("res://scripts/rts/match/military_ai.gd")
const Titles := preload("res://scripts/rts/units/general_titles.gd")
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
	game.skirmish.merge({"map": 2, "cities": 3, "ai": 2, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	_test_ai()
	_test_cast()
	# Present the original actors for multiple frames before replacing them.
	# This catches stale renderer resources on live in-place restores.
	await _test_cards()
	await _test_load()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish summons and military AI: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _test_cards() -> void:
	for id in [4, 13, 35]:
		var group := game.units.filter(func(unit): return unit.alive and unit.summon_id == id)
		if not check(not group.is_empty(), "Temporary actors available for selection"):
			continue
		var body: RtsUnit = group.back()
		ui._choose([body] as Array[RtsUnit], false)
		ui._refresh_text()
		check(ui._linkable_troops().is_empty() and ui._command_row.get_children().all(
				func(button): return button.get_meta("caption", "") not in ["结队", "出城", "返回本城"]),
				"Temporary actors cannot be linked or given unavailable commands")
		await process_frame
		var status := game.summons.status(body)
		check(not status.is_empty() and status.seconds > 0 and status.hero == (id == 13) \
				and status.level == {4: 1, 13: 7, 35: 3}[id], "Selected temporary card shows the right template and clock")
	ui._choose([] as Array[RtsUnit], false)


func _test_ai() -> void:
	var first: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 1).front()
	var second: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 2).front()
	var loyalty := int(first.data.loyalty)
	var gold := game.treasury
	game.random_state = 0
	check(not Titles.auto_title(game, second) and second.ai_title_checked, "CRT sample 38 loses the one-time check")
	game.random_state = 1
	AI.advance(game, 1)
	check(first.military_title == 54 and first.ai_title_checked, "CRT sample 41 assigns the first fifth-grade title")
	check(first.data.loyalty == loyalty and game.treasury == gold, "Automatic commission has no cash or instant loyalty")
	check(game.units.all(func(u): return u.commander == null), "Title check does not start an army")
	check(game.units.all(func(u): return u.side != 0 or (not u.ai_title_checked and u.commander == null)), "No player changes")
	var seed_before := game.random_state
	var engine := game.spawn_unit("ballista", 1, first.map_index, first.position)
	var troops: Array[RtsUnit] = []
	for i in 17:
		troops.append(game.spawn_unit("swordsman", 2, second.map_index, second.position))
	# 4F4E70 rebuilds the reserve list on the day boundary, 4F3623 then
	# dispatches 4F3FC0 once per week, on day 5, hour 10, tick 10.
	AI.advance(game, 1248)
	AI.advance(game, 1492)
	check(game.units.filter(func(u): return u.commander == first and u.kind in RtsUnit.SOLDIERS).size() == 6
			and engine.commander == first, "Computer links six opening soldiers and a spare ballista")
	check(troops.front().commander == second and troops.back().commander == null
			and game.units.filter(func(u): return u.commander == second).size() == 22, "23rd follower rejected")
	check(second.military_title == -1 and game.random_state == seed_before, "A losing draw is final")
	troops.front().fall(game.maps[second.map_index], game.elapsed, 1)
	AI.advance(game, 1509)
	check(troops.back().commander == null and game.units.filter(func(u): return u.commander == second).size() == 21,
			"A single reserve does not silently join an existing squad on the next title check")


func _spawn_hero(model: String, level: int) -> RtsUnit:
	for person in game.config.generals:
		if game.config.generals[person].model_id == model and game.inns.pool.has(person):
			game.inns.pool.erase(person)
			var hero := game.spawn_unit("general", 0, 0, game.units[5].position, person)
			hero.restore_combat(level, 0)
			return hero
	return null


func _test_cast() -> void:
	var mystic := _spawn_hero("MODEL-025", 8)
	var warrior := _spawn_hero("MODEL-184", 7)
	if not check(mystic != null and warrior != null, "Real skirmish roster supplies the two casting classes"):
		return
	var map := game.maps[0]
	var fallen := game.spawn_unit("swordsman", 1, 0, mystic.position)
	var cell := map.world_to_cell(fallen.position)
	var mana := mystic.magic.mana
	check(not Cast.ground(game, mystic, 4, cell).is_empty() and mystic.magic.mana == mana, "No corpse, no mana spent")
	fallen.fall(map, game.elapsed, 1)
	if not check(Cast.ground(game, mystic, 4, cell).is_empty(), "Post Mortem accepts an enemy corpse"):
		return
	var ghost: RtsUnit = game.units.back()
	check(ghost.summon_id == 4 and ghost.health == 180 and ghost.data.min_damage == 30
			and ghost.side == 0 and ghost.has_node("SummonSeal"), "Phantom uses caster ownership, combat stats and seal")
	check(mystic.magic.mana == mana - Cast.Rules.mana_cost(4, 0, mystic.data) and fallen.remains == null
			and not fallen.visible and not game.summons.launch(game, mystic, 4, 0, cell), "One cast consumes one body exactly once")
	var before := game.units.size()
	warrior.magic.ranks[13] = 4
	if not check(Cast.execute(game, warrior, 13, warrior).is_empty() and game.units.size() == before + 2,
			"Rank four creates two physical copies"):
		return
	var copy: RtsUnit = game.units.back()
	check(copy.summon_id == 13 and copy.data.model == warrior.data.model and copy.data.hp == warrior.data.hp \
			and copy.data.min_damage == warrior.data.min_damage and game.combat._damage(copy, ghost) > 0, "Level-seven template")
	check(not game.can_hold_office(copy) and not copy.has_meta("person_id") and not Summons.can_copy(game, warrior, copy),
			"No second historical general or recursive clone")
	var archer := game.spawn_unit("archer", 0, 0, mystic.position)
	archer.restore_combat(3, 0)
	mystic.cooldown = 0
	mystic.magic.ranks[35] = 3
	before = game.units.size()
	if not check(Cast.execute(game, mystic, 35, archer).is_empty() and game.units.size() == before + 4,
			"Rank three creates four puppets"):
		return
	var cells := {}
	for i in range(before, game.units.size()):
		var puppet := game.units[i]
		var foot := map.world_to_cell(puppet.position)
		puppet.refresh_research()
		check(map.is_open(foot) and not cells.has(foot) and puppet.kind == "archer" and puppet.combat_level == 3 \
				and puppet.data.damage == 0 and not RtsCombat.can_take_village(puppet), "Distinct legal cell and no attack after refresh")
		cells[foot] = true
	var victim := game.spawn_unit("spearman", 1, 0, ghost.position)
	var hp := victim.health
	game.combat._hit(victim, 20000, false, 0, Vector3.INF, "archer", game.units[before])
	check(victim.health == hp and not game.command(game.units[before], RtsOrder.new(RtsOrder.Kind.ATTACK,
			0, victim.position, victim)), "Puppets cannot order or resolve an attack")
	game.combat._hit(victim, 20000, false, 0, Vector3.INF, copy.kind, copy)
	check(not victim.alive and copy.combat_xp == 0, "Physical copy may kill but cannot gain XP")
	var enemy := game.spawn_unit("spearman", 1, 0, ghost.position)
	game.combat._hit(game.units[before], 20000, false, 1, Vector3.INF, enemy.kind, enemy)
	check(enemy.combat_xp == 0 and game.units[before].remains == null, "No XP or new body from a temporary casualty")
	copy.health -= 57
	var city := game.stocks[0]
	city.amounts.wine = 13
	city.amounts.food = 100
	var serving := game.units.filter(func(u): return u.alive and u.side == 0 and u.map_index == 0 and u.summon_id == -1 \
			and (u.kind == "general" or u.kind in RtsUnit.SOLDIERS)).size()
	game.barracks.advance_supply(1)
	game.barracks.advance_supply(53)
	check(city.count("food") == 100 - serving and copy.health == copy.data.hp - 57, "No temporary rations or wine treatment")
	game.summons.advance(game)
	check(game.summons.capture(game).size() == 6, "Registry discards the fallen puppet")


func _test_load() -> void:
	var data := Snapshot.new().capture(ui)
	if not check(data.summons.size() == 6 and Snapshot.valid(data) and Summons.valid(data.summons, data.units), "Valid snapshot"):
		return
	var bad: Array = data.summons.duplicate(true)
	bad[0].left = 0
	check(not Summons.valid(bad, data.units), "Reject expired saved unit")
	bad[0] = bad[1]
	check(not Summons.valid(bad, data.units) and not Summons.valid([], data.units), "Reject duplicate or missing records")
	var ghost: Dictionary = data.summons[0]
	var copy: Dictionary = data.summons[2]
	check(ghost.left == 899 and copy.left == (100 * 26 - 9 - 1), "Phantom and phase-aligned copy clocks")
	if not check(Snapshot.new().restore(ui, data), "Load registered actors and AI"):
		return
	var seed_before := game.random_state
	AI.advance(game, 79)
	check(game.random_state == seed_before, "Restored AI does not reroll titles")
	var restored := game.units[copy.unit]
	check(restored.data.model == game.config.generals[copy.person].model and restored.health == restored.data.hp - 57 \
			and restored.has_node("SummonSeal") and not restored.has_meta("person_id"), "Template, current HP and seal restored")
	check(game.summons.capture(game) == data.summons, "Every registry clock round trips")
	await _test_cards()
	for i in ghost.left - 1:
		game.summons.advance(game)
	check(game.units[ghost.unit].alive, "Ghost present until final step")
	game.advance(game.STEP_SECONDS)
	check(not game.units[ghost.unit].alive and game.units[ghost.unit].remains == null and restored.alive, "Match tick expires only phantom")
	for i in copy.left - ghost.left:
		game.summons.advance(game)
	check(not restored.alive and restored.remains == null and game.summons.capture(game).is_empty(), "Remaining force expires")
	var after := Snapshot.new().capture(ui)
	check(Snapshot.valid(after) and Summons.valid([], after.units), "Expired bodies leave no orphan save entries")
