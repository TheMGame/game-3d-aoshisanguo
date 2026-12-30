extends "res://test/skirmish_orders_test.gd"
## Production scene with an open lane for movement and forced targeting.
var start: Vector2i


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
	var region := game.maps[0]
	start = _lane(region)
	if not check(start.x > 0, "Open test area"):
		quit(1)
		return
	center = region.cell_center(start)
	region.reveal(center, 30)
	_trap_orders()
	_windup()
	_transfer()
	_behavior()
	_gestures()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skill control %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _gestures() -> void:
	var enemy := _troop("swordsman", 1, 3)
	var horse := _troop("horse", 0, 2)
	for pair in [["MODEL-184", 2, 18], ["MODEL-024", 0, 12], ["MODEL-025", 29, 30], ["MODEL-023", 3, 12]]:
		var caster := _class(pair[0], 0)
		caster.health -= 1
		var victim := enemy if pair[1] == 29 else caster
		var mp := caster.magic.mana
		if not check(Cast.request(game, caster, pair[1], victim).is_empty(), "Order for " + pair[0]):
			continue
		Cast.advance(game, caster, game.STEP_SECONDS)
		var choice := int(caster.magic.pending.get("gesture", 0))
		var clips: Array = RtsUnit.CAST_CLIPS[caster.data.model]
		var seed_after := game.random_state
		if pair[1] == 29:
			var state := caster.magic.capture()
			var bad := state.duplicate(true)
			bad.pending.gesture = 3
			check(not RtsUnit.SkillState.valid(bad, true, 9), "Reject a fourth staff gesture")
			check(state.pending.left == 29 and state.pending.gesture == choice and caster.magic.restore(caster, state),
					"Save the selected staff gesture from the first step")
		for i in (pair[2] - 2):
			Cast.advance(game, caster, game.STEP_SECONDS)
		check(caster.magic.pending.get("left") == 1 and caster.magic.mana == mp and game.random_state == seed_after
				and caster._model.current_action == clips[choice], "No early effect or second draw for " + pair[0])
		Cast.advance(game, caster, game.STEP_SECONDS)
		check(caster.magic.pending.is_empty() and caster.magic.mana < mp and caster._model.current_action == clips[choice]
				and caster._model.anim.is_playing(), "Release at final pose for " + pair[0])
		caster.set_mount(horse)
		for i in clips.size():
			caster.cast_pose(1, i)
			check(caster._model.current_action == "mounted_" + clips[i] and is_equal_approx(
					caster._model.anim.current_animation_position, (pair[2] - 1) / 30.0), "Mounted " + clips[i])
		caster.set_mount(null)


func _lane(region: RtsRegion) -> Vector2i:
	for y in range(4, region.playable_cells.end.y - 4):
		for x in range(4, region.playable_cells.end.x - 20):
			var valid := true
			for i in range(-1, 19):
				if not region.is_open(Vector2i(x + i, y)) or not region.is_open(Vector2i(x + i, y + 1)):
					valid = false
					break
			if valid and not game.units.any(func(u): return u.map_index == 0 and u.position.distance_to(region.cell_center(Vector2i(x, y))) < 24):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _at(x: int, y := 0) -> Vector3:
	return game.maps[0].cell_center(start + Vector2i(x, y))


func _troop(kind: String, side: int, x: int, y := 0) -> RtsUnit:
	var unit := game.spawn_unit(kind, side, 0, _at(x, y))
	unit.position = _at(x, y)
	unit.set_stance(RtsUnit.Stance.MANUAL)
	unit.visible = true
	return unit


func _step(n := 1) -> void:
	for i in n:
		game._advance_step(game.STEP_SECONDS)


func _trap_orders() -> void:
	var maker := _class("MODEL-023", 0)
	maker.side = 1
	var cell := start + Vector2i(10, 0)
	var point := _at(10)
	var archer := _troop("archer", 0, 6)
	var scout := _troop("spearman", 0, 10)
	if not check(Cast.ground(game, maker, 6, cell, 1).is_empty(), "Trap cast at a live unit's cell"):
		return
	maker.side = 0
	maker.position = _at(18, 1)
	maker.set_stance(RtsUnit.Stance.MANUAL)
	check(not game.command(archer, RtsOrder.new(RtsOrder.Kind.ATTACK_TRAP, 0, point)), "Hidden traps cannot be ordered as targets")
	for tick in 85:
		scout.health = scout.data.hp
		game.fields.advance(game)
	scout.position = _at(15)
	game._update_exploration()
	check(game.fields.detected_traps(game, 0, 0).has(cell), "Depleted trap becomes targetable")
	ui._choose([archer] as Array[RtsUnit], false)
	var click := game.camera().unproject_position(point)
	ui._context(click, point, 0, false)
	if not check(not archer.orders.is_empty() and archer.orders[0].kind == RtsOrder.Kind.ATTACK_TRAP, "Context order to dismantle"):
		game.fields.clear(game)
		return
	for tick in 90:
		_step()
		if not game.combat._arrows.is_empty():
			break
	var save := Snapshot.new().capture(ui)
	var index := game.units.find(archer)
	if not check(save.arrows.size() == 1 and save.arrows[0].has("trap_stamp") and Snapshot.valid(save) \
			and Snapshot.new().restore(ui, save), "Save and reload a shot targeting a trap"):
		return
	archer = game.units[index]
	_step(12)
	check(game.fields.trap_at(game, 0, cell).get("hp", 100) < 100, "Reloaded shot damages only its original trap")
	var melee := _troop("swordsman", 0, 9)
	check(game.command(melee, RtsOrder.new(RtsOrder.Kind.ATTACK_TRAP, 0, point)), "Melee order")
	_step(240)
	check(game.fields.trap_at(game, 0, cell).is_empty() and melee.orders.is_empty() and archer.orders.is_empty(), "Trap cleared and both attack orders complete")
	game.fields.clear(game)
	for unit in game.units:
		if unit.map_index == 0 and unit.position.distance_to(center) < 20:
			unit.position = _at(18, 1)
	game.elapsed = 0.0


func _windup() -> void:
	var caster := _class("MODEL-023", 0)
	caster.restore_combat(8, 0)
	caster.health = caster.data.hp
	var patient := _troop("swordsman", 0, 17)
	var h := game.units.find(caster)
	var p := game.units.find(patient)
	patient.health = 5
	var mp := caster.magic.mana
	check(Cast.request(game, caster, 3, patient).is_empty(), "Order beyond range")
	for step in 200:
		_step()
		if caster.magic.pending.get("left", -1) > 0:
			break
	if not check(caster.position.distance_to(center) > 1 and caster.magic.pending.get("left", -1) == 11, "Walk into range before casting"):
		return
	check(caster._model.current_action == "sword_raise", "The strategist raises a sword instead of using the melee clip")
	check(caster.magic.mana == mp and patient.health == 5, "Approach and first frame are free")
	var data: Dictionary = bytes_to_var(var_to_bytes(Snapshot.new().capture(ui)))
	var bad := data.duplicate(true)
	bad.units[h].magic.pending.target = data.units.size()
	check(not Snapshot.valid(bad), "Reject invalid pending target")
	bad = data.duplicate(true)
	bad.units[h].magic.pending.left = 300
	check(not Snapshot.valid(bad), "Reject invalid contact frame")
	if not check(Snapshot.valid(data) and Snapshot.new().restore(ui, data), "Reload casting action"):
		return
	caster = game.units[h]
	patient = game.units[p]
	patient.position = _at(10)
	_step(10)
	check(patient.health == 5 and caster.magic.pending.left == 1, "Tracking a moving ally preserves contact time")
	_step()
	check(patient.health == mini(patient.data.hp, 105) and caster.magic.mana == mp - Rules.mana_cost(3, 0, caster.data) and caster.combat_xp == 1,
			"Resolve once at contact after load")
	# Stay clear of city wine treatment at step 53 and mana recovery at 78.
	game.elapsed = 104 * game.STEP_SECONDS
	caster.cooldown = 0
	patient.health = 1
	mp = caster.magic.mana
	check(Cast.request(game, caster, 3, patient).is_empty(), "Second order")
	_step(3)
	ui._choose([caster] as Array[RtsUnit], false)
	ui._stop()
	_step(18)
	check(caster.magic.pending.is_empty() and caster.magic.mana == mp and patient.health == 1, "Stop cancels windup for free")
	check(Cast.request(game, caster, 3, patient).is_empty(), "Third order")
	patient.health = patient.data.hp
	_step()
	check(caster.magic.pending.is_empty() and caster.magic.mana == mp, "Target becomes ineligible")
	patient.health = 1
	caster.magic.grant(Rules.describe(52))
	check(Cast.request(game, caster, 3, patient).is_empty(), "Cast while sluggish")
	_step(10)
	check(caster.magic.pending.get("left") == 7 and caster.magic.mana == mp, "Sluggish only advances odd action steps")
	ui._stop()
	caster.magic.effects.clear()
	check(Cast.request(game, caster, 19, patient) != "", "Slash rejects own troops")
	caster.position = _at(18)
	patient.position = _at(17)


func _transfer() -> void:
	var caster := _class("MODEL-025", 0)
	var a := _troop("spearman", 0, 9)
	var b := _troop("swordsman", 0, 10, 1)
	var other := _troop("swordsman", 1, 9, 1)
	var farther := _troop("archer", 0, 11)
	var home := a.home_city
	a.commander = caster
	a.health -= 7
	var hp := a.health
	a.magic.grant(Rules.describe(38))
	check(not Cast.execute(game, caster, 24, other).is_empty() and not Cast.execute(game, caster, 24, caster).is_empty(),
			"Recall rejects enemy and caster")
	var region := game.maps[0]
	var closed: Array[Vector2i] = []
	for x in range(-10, 11):
		for y in range(-10, 11):
			var cell := start + Vector2i(x, y)
			if cell != start and region.is_open(cell):
				closed.append(cell)
				region.path_grid.set_point_solid(cell, true)
	var original := a.position
	var mana := caster.magic.mana
	check(not Cast.execute(game, caster, 24, a).is_empty() and caster.magic.mana == mana and a.position == original,
			"No open landing leaves army and mana unchanged")
	for cell in closed:
		region.path_grid.set_point_solid(cell, false)
	check(caster.magic.improve(caster, 24) and Cast.execute(game, caster, 24, a).is_empty(), "Recall square")
	check(a.position.distance_to(center) < 3.0 and b.position.distance_to(center) < 3.0 and a.position != b.position and a.position != center,
			"Adjacent diagonal is included, landing positions distinct")
	check(other.position == _at(9, 1) and farther.position == _at(11), "Ignore opponents and next ring")
	check(a.commander == caster and a.health == hp and a.magic.effects.has(38) and a.home_city == home, "Recall preserves state")
	var warrior := _class("MODEL-184", 0)
	check(Cast.execute(game, warrior, 21, a).is_empty() and a._shadows.size() >= 2, "Live twin silhouettes")
	a.magic.effects[21].left = 1
	a.magic.advance(a, 1)
	check(a._shadows.is_empty() and not a.magic.effects.has(21), "Remove silhouettes on expiry")
	var mage := _class("MODEL-023", 1)
	check(Cast.execute(game, mage, 37, a).is_empty() and not game.can_target_unit(other, a), "Ambush prevents enemy targeting")
	check(not game.command(a, RtsOrder.new(RtsOrder.Kind.MOVE, 0, _at(5))), "Cannot walk while concealed")
	ui._choose([a] as Array[RtsUnit], false)
	ui._stop()
	check(not a.magic.anchored() and game.can_target_unit(other, a) and a.magic.effects.has(38), "Explicit stop reveals, preserving shield")
	for unit in [mage, caster, warrior, a, b, other, farther]:
		unit.position = _at(17, 1)
		unit.stance = RtsUnit.Stance.MANUAL


func _behavior() -> void:
	var caster := _class("MODEL-023", 0)
	var subject := _troop("swordsman", 1, 3)
	var friend := _troop("spearman", 1, 4)
	var victim := _troop("archer", 0, 2)
	var hp := friend.health
	check(Cast.execute(game, caster, 14, subject).is_empty(), "Betrayal cast")
	_step()
	check(subject.side == 1 and subject.transient_target == friend and friend.health < hp, "Betrayal attacks own side")
	check(not game.command(subject, RtsOrder.new(RtsOrder.Kind.MOVE, 0, center), false, 1), "Cannot override control")
	subject.magic.effects[14].left = 1
	_step()
	check(subject.transient_target == null and not subject.magic.controlled(), "Control expires")
	var warrior := _class("MODEL-184", 1)
	friend.position = _at(6)
	subject.cooldown = 0
	check(Cast.execute(game, warrior, 17, subject).is_empty(), "Frenzy cast")
	_step()
	check(subject.transient_target == victim, "Frenzy attacks nearest across factions")
	subject.magic.effects[17].left = 1
	_step()
	caster.cooldown = 0
	caster.magic.mana = caster.mana_limit()
	check(Cast.execute(game, caster, 31, subject).is_empty(), "Provoke cast")
	_step()
	check(subject.transient_target == caster and subject.magic.effects[31].defense == -2 and subject.magic.effects[31].attack_pct == 3,
			"Provoke prioritizes caster with both stat changes")
	subject.magic.effects[31].left = 1
	_step()
	var defender := _class("MODEL-024", 0)
	var guard_unit := _troop("swordsman", 0, 8)
	check(Cast.execute(game, defender, 39, guard_unit).is_empty(), "Fortify")
	var position := guard_unit.position
	_step(7)
	check(guard_unit.position == position and guard_unit.transient_target == null, "Do not chase")
	friend.position = _at(7)
	hp = friend.health
	_step(7)
	check(guard_unit.position == position and friend.health < hp, "Fight without moving")
	ui._choose([guard_unit] as Array[RtsUnit], false)
	ui._stop()
	check(not guard_unit.magic.anchored(), "Stop releases fortification")
	var archer := _troop("archer", 1, 10)
	archer.magic.grant(Rules.describe(14))
	friend.health = 1
	game.combat._shoot(archer, friend, archer.position + Vector3.UP, friend.position + Vector3.UP)
	check(game.combat._arrows.back().get("bewitched", false), "Friendly projectile recorded at launch")
	game.combat.tick_arrows(1.0)
	check(not friend.alive and archer.combat_xp == 3, "Betrayal kill uses the non-hostile soldier award")
