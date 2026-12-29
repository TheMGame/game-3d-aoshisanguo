extends "res://test/skill_control_test.gd"
## Exercise every rank through the real request, contact and release path.
## Reset health and mana between independent cases. Never inject unlocks.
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
	start = _lane(game.maps[0])
	center = _at(0)
	game.maps[0].reveal(center, 28)
	var friend := _troop("spearman", 0, 6)
	var enemy := _class("MODEL-025", 0)
	enemy.side = 1
	enemy.position = _at(3)
	var heroes := {}
	var roster := {}
	var horse: RtsUnit
	for person in game.config.generals:
		var model: String = game.config.generals[person].model_id
		var ceiling := RtsUnit.SkillState.maximum(model, 9)
		for id in RtsUnit.Skills.unlocked(person, model, 9):
			if not roster.has(id) or ceiling > roster[id][1]:
				roster[id] = [person, ceiling]
	var actual := 0
	var passive := 0
	for id in RtsUnit.Skills.NAMES:
		if not check(roster.has(id), "Roster includes skill %d" % id):
			continue
		var person: int = roster[id][0]
		if not heroes.has(person):
			heroes[person] = _hero(person, 9, 0)
		var caster: RtsUnit = heroes[person]
		caster.position = center
		caster.magic = RtsUnit.SkillState.new()
		for rank in 9:
			var label := "%s rank %d" % [RtsUnit.Skills.label(id), rank]
			if rank > 0 and not check(caster.magic.improve(caster, id), "Invest " + label):
				break
			caster.magic.effects.clear()
			caster.magic.mana = caster.mana_limit()
			caster.cooldown = 0
			caster.stamina = 100
			var info := Rules.describe(id, rank)
			var text := preload("res://ui/rts/battle_panel.gd")._describe(info)
			check(not text.is_empty() and not text.contains("未核实"), "Description " + label)
			if info.passive:
				caster.magic.advance(caster, 26)
				if check(caster.magic.effects.get(id, {}).get("rank") == rank, "Passive " + label):
					passive += 1
				continue
			var target := enemy if info.target == "enemy" else friend
			var cell := start + Vector2i(8, 0)
			friend.position = _at(6)
			for unit in [friend, enemy]:
				unit.magic = RtsUnit.SkillState.new()
				unit.clear_orders()
				unit.set_mirrors(false)
				unit.health = unit.data.hp - 1
				unit.stamina = 50
				unit.combat_condition = 50
				unit.visible = true
			if id == 4:
				var dead := _troop("swordsman", 0, 8)
				dead.fall(game.maps[0], game.elapsed, 20)
			elif id == 36:
				# Remount the same horse. Spawning one per rank would fill all
				# eight adjacent cells with dismounted horses on the ninth cast.
				if horse == null:
					horse = _troop("horse", 1, 3)
				horse.position = enemy.position
				RtsMatch.Stable.approach_mount(game, enemy, horse, game.STEP_SECONDS)
				check(enemy.mount == horse, label + " mounted target")
			var cost := Rules.mana_cost(id, rank, caster.data)
			var reason := Cast.request(game, caster, id, target, cell)
			if not check(reason.is_empty(), label + " order " + reason):
				continue
			for frame in 30:
				if caster.magic.pending.is_empty():
					break
				Cast.advance(game, caster, game.STEP_SECONDS)
			if check(caster.magic.pending.is_empty() and caster.magic.last_skill == id \
					and caster.magic.mana == caster.mana_limit() - cost, label + " release and fee"):
				actual += 1
			if id == 36:
				check(enemy.mount == null and horse.alive and horse.position != enemy.position, label + " dismounted")
			game._tick_effects(1.0)
			game.fields.clear(game)
			for tick in 20:
				if game.ice.capture().is_empty():
					break
				game.ice.advance(game)
			for copy in game.units:
				if copy.alive and copy.summon_id >= 0:
					copy.fall(game.maps[0], game.elapsed, 0.0)
			game.summons.advance(game)
		caster.position = _at(18, 1)
		await process_frame
	print("Skill roster %d/369 active releases, %d/72 passive refreshes, %d failures" % [actual, passive, failures])
	ui.queue_free()
	await process_frame
	await process_frame
	quit(int(failures > 0 or actual != 369 or passive != 72))
