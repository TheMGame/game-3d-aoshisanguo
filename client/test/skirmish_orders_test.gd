extends "res://test/skirmish_progress_test.gd"
## Run on the live opening UI, clock, combat and in-place load path.
const Cast := RtsMatch.SkillCast
const Rules := Cast.Rules
const Art := preload("res://ui/rts/command_emblems.gd")
const Card := preload("res://ui/rts/combat_card.gd")
var center: Vector3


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
	center = game.units[5].position
	var healer := _hero(173, 4, 0)
	var friend := game.units[6]
	friend.position = center + Vector3(3, 0, 0)
	game.maps[0].reveal(center, 10)
	await _test_card(healer, friend)
	await _test_panel(healer, friend)
	var foe := game.spawn_unit("archer", 1, 0, center)
	foe.position = center + Vector3(3, 0, 1)
	foe.visible = true
	_test_effects(healer, friend, foe)
	_test_stance(friend)
	_test_allies(friend, foe)
	_test_ice(healer, friend, foe)
	_test_other_skills()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish commands: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _hero(id: int, level: int, offset: int) -> RtsUnit:
	var hero := game.spawn_unit("general", 0, 0, center, id)
	game.inns.pool.erase(id)
	hero.position = center + Vector3(0, 0, offset)
	hero.restore_combat(level, 0)
	hero.health = hero.data.hp
	return hero


func _class(model: String, offset: int) -> RtsUnit:
	# The 22 random inn candidates need not include every class. Pick an
	# unused non-specialist from the full roster for class skill fixtures.
	for id in game.config.generals:
		if game.config.generals[id].model_id == model and id not in RtsUnit.Skills.PERSONAL \
				and not game.units.any(func(u): return u.get_meta("person_id", -1) == id):
			return _hero(id, 9, offset)
	check(false, "Missing test general for " + model)
	return null


func _click_at(point: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func _test_card(healer: RtsUnit, friend: RtsUnit) -> void:
	var card: Card = ui.worker_hud.opening.combat_card
	healer.restore_combat(2, 36)
	healer.magic.mana = 90
	healer.stamina = 12000.0 / 170.0
	ui._choose([healer] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	var entries := card.readings(healer)
	check(card.is_visible_in_tree() and entries.size() == 9 and entries.slice(0, 7) == [
			["等级","2"], ["法力","90/100"], ["经验","36/40"], ["攻击","33–42"], ["盾","11"], ["甲","11"], ["体力","120/170"]],
			"Zhang Zhao's level-two portrait has three rows and separate defenses")
	check(entries[7] == ["士气","50/100"] and entries[8][0] == "速度", "Last two combat values")
	check(healer.magic.grant(Rules.describe(2, 8)), "Apply Brave to the selected general")
	ui._refresh_text()
	await process_frame
	check(card.readings(healer)[3] == ["攻击", "47–60"] and card._tips.values().any(
			func(note): return "攻击　47–60" in note and "基础攻击　33–42" in note),
			"Current attack on card, unchanged base attack in its tooltip")
	healer.magic.grant(Rules.describe(29, 8))
	check(card.readings(healer)[3][1] == "41–53", "Round each modifier in slot order")
	healer.magic.effects.erase(2)
	check(card.readings(healer)[3][1] == "29–37", "A penalty also changes the visible range")
	healer.magic.effects.erase(29)
	healer.magic.grant(Rules.describe(51, 8))
	var combat_seed: int = game.random_state
	check(card.readings(healer)[3][1] == "33–42" and game.random_state == combat_seed,
			"Reading the attack range never rolls a critical hit")
	healer.magic.effects.erase(51)
	for entry: Array in entries:
		check(card.Glyphs.texture(entry[0]) != null, "Unit glyph " + str(entry[0]))
	_click_at(card.get_global_transform() * Vector2(card.size.x - 53, 111))
	check(ui.battle_panel.visible and ui.battle_panel.cards.has(3), "Click unspent points to open skills")
	ui.battle_panel.hide()
	check(healer.magic.grant(Rules.describe(38)), "Can add a temporary damage shield")
	ui._refresh_text()
	await process_frame
	check(card._tips.values().any(func(note): return "气盾" in note and "可抵挡" in note),
			"Active effect icon reports remaining absorption")
	healer.magic.effects.erase(38)
	ui._refresh_text()
	await process_frame
	check(not card._tips.values().any(func(note): return "气盾" in note), "Expired effect clears the icon and tooltip")
	for i in 4:
		var button: Button = card.stances[i]
		check(button.is_visible_in_tree() and card.get_global_rect().encloses(button.get_global_rect()), "Direct stance hitbox")
		_click_at(button.get_global_rect().get_center())
		check(healer.stance == 3 - i and button.button_pressed, "Direct stance " + str(i))
	_click_at(card.get_global_transform() * Vector2(43, 60))
	check(card.details, "Clicking the portrait opens attributes")
	await process_frame
	check(card._points.has_area() and card._tips.values().any(func(note): return "攻击" in note)
			and card._tips.values().any(func(note): return RtsUnit.Skills.label(healer.unlocked_skills[0]) in note),
			"Details retain combat values, skill controls and the full skill list")
	for button: Button in ui._command_row.get_children():
		if button.get_meta("caption", "") == "查看":
			button.pressed.emit()
	check(not card.details, "View command toggles the same attributes")
	healer.restore_combat(9, 120)
	check(card.readings(healer)[2].is_empty(), "Max general hides experience")
	healer.restore_combat(4, 0)
	healer.stamina = 100.0
	var level := friend.combat_level
	var xp := friend.combat_xp
	friend.restore_combat(5, 64)
	entries = card.readings(friend)
	check(entries[1] == ["经验", "64/64"] and entries[2].is_empty(), "Max soldier keeps experience, no mana")
	friend.restore_combat(level, xp)
	card.toggle_details()
	ui._choose([friend] as Array[RtsUnit], false)
	ui._refresh_text()
	check(card.member == friend and not card.details, "Changing units resets the detail view")
	ui._choose([friend, healer] as Array[RtsUnit], false)
	ui._refresh_text()
	check(not card.visible, "Unit panel does not trap group inputs")


func _test_panel(healer: RtsUnit, friend: RtsUnit) -> void:
	check(Art.SKILL_ICON.has_all(Rules.SUPPORTED) and Art.SKILL_ICON.values().all(
			func(key): return Art.MOTIFS.has(key) and Art.SKILL_ICON.values().count(key) == 1), "Distinct icon per available skill")
	for symbol in Art.MOTIFS:
		var icon := Art.texture(symbol)
		check(icon != null and icon.get_width() == 80, "Rasterize " + symbol)
	ui._choose([healer] as Array[RtsUnit], false)
	ui._refresh_text()
	for button in ui._command_row.get_children():
		if button.get_meta("caption", "") == "武将技":
			button.pressed.emit()
			break
	await process_frame
	var panel: Control = ui.battle_panel
	if not check(panel.visible and panel.cards.has(3), "Open the skill panel from the command bar"):
		return
	check(healer.magic.mana == 130 and healer.magic.points(4) == 6, "Strategist mana and points")
	panel.cards[3][1].pressed.emit()
	check(healer.magic.ranks[3] == 1 and healer.magic.points(4) == 5, "Invest a point via UI")
	check(not panel.cards[19][0].disabled and not panel.cards[19][1].disabled and not healer.magic.improve(healer, 30),
			"Learned slash is available and unlearned hurricane cannot consume points")
	friend.health = 1
	panel.cards[3][0].pressed.emit()
	check(ui.order_mode == "skill" and is_instance_valid(ui._skill_range), "Targeting with a range ring")
	var screen := game.camera().unproject_position(friend.position + Vector3.UP * 0.8)
	ui._use_mode(screen, false)
	check(not healer.magic.pending.is_empty() and healer.magic.mana == 130 and friend.health == 1, "Windup is free")
	for step in RtsUnit.CAST_FRAME[healer.data.model]:
		game._advance_step(game.STEP_SECONDS)
	check(ui.order_mode == "" and friend.health == mini(111, friend.data.hp), "Healing clicks use real map picking")
	check(healer.magic.mana == 75 and healer.combat_xp == 1 and healer.cooldown > 0, "Charge exactly once and gain XP")
	check(not Cast.execute(game, healer, 3, friend).is_empty() and healer.magic.mana == 75, "No spell spam")
	healer.cooldown = 0
	healer.magic.advance(healer, 77)
	check(healer.magic.mana == 75, "No early regeneration")
	healer.magic.advance(healer, 78)
	check(healer.magic.mana == 79, "Recover four mana on the correct clock phase")
	var point := friend.position
	friend.position = center + Vector3(15, 0, 0)
	friend.health = 1
	check(not Cast.execute(game, healer, 3, friend).is_empty() and healer.magic.mana == 79, "Range refusal is free")
	friend.position = point
	friend.health = friend.data.hp
	check(not Cast.execute(game, healer, 3, friend).is_empty() and healer.magic.mana == 79, "Full HP refusal is free")
	var region := game.maps[0]
	var cell := region.world_to_cell(healer.position)
	for i in [14, 15]:
		region.fog_mask.set_pixelv(cell + Vector2i(i, 0), Color.BLACK)
	check(Cast.execute(game, healer, 9, healer).is_empty(), "Explore around caster")
	check(region.fog_mask.get_pixelv(cell + Vector2i(14, 0)).r > 0 and region.fog_mask.get_pixelv(cell + Vector2i(15, 0)).r == 0,
			"Explore within the strict radius")
	healer.cooldown = 0
	check(not Cast.execute(game, healer, 3, friend).is_empty() and healer.magic.mana == 29, "Insufficient mana")
	ui._choose([] as Array[RtsUnit], false)


func _test_effects(healer: RtsUnit, friend: RtsUnit, foe: RtsUnit) -> void:
	var guard := _class("MODEL-024", 1)
	var warrior := _class("MODEL-184", 2)
	var defense := friend.defense(true)
	check(Cast.execute(game, guard, 0, friend).is_empty() and friend.defense(true) == defense + 1, "Armor buff")
	guard.cooldown = 0
	check(Cast.execute(game, guard, 38, friend).is_empty(), "Grant shield")
	game.combat._hit(friend, 13)
	check(friend.health == friend.data.hp and friend.magic.effects[38].absorb == 27, "Shield absorbs first")
	game.combat._hit(friend, 30)
	check(friend.health == friend.data.hp - 3 and not friend.magic.effects.has(38), "Damage spills through when depleted")
	guard.cooldown = 0
	guard.magic.mana = guard.mana_limit()
	check(game.command(foe, RtsOrder.new(RtsOrder.Kind.MOVE, 0, center), false, 1), "Enemy starts moving")
	check(Cast.execute(game, guard, 26, foe).is_empty() and foe.orders.is_empty(), "Binding stops orders")
	check(not game.command(foe, RtsOrder.new(RtsOrder.Kind.MOVE, 0, center), false, 1), "Bound enemy cannot reissue")
	for step in Rules.describe(26).duration:
		foe.magic.advance(foe, step)
	check(not foe.magic.locked(), "Binding expires")
	foe.health = 33
	var original := friend.health
	check(Cast.execute(game, warrior, 41, warrior).is_empty() and foe.health == 1 and friend.health == original,
			"Shout affects only enemies and cannot kill")
	foe.health = foe.data.hp
	warrior.cooldown = 0
	var damage := game.combat._damage(friend, foe)
	check(Cast.execute(game, warrior, 21, friend).is_empty() and game.combat._damage(friend, foe) >= damage * 2, "Double attack before armor")
	var leader := _hero(66, 6, 3)
	friend.commander = leader
	var at := leader.position
	leader.position = friend.position + Vector3(12, 0, 9)
	friend.magic.advance(friend, 26)
	check(not friend.magic.effects.has(43), "No passive beyond Manhattan radius 20")
	leader.position = friend.position + Vector3(12, 0, 8)
	friend.magic.advance(friend, 52)
	check(friend.magic.effects.has(43) and friend.unlocked_skills.is_empty(), "Leader grants a passive without teaching it")
	friend.commander = null
	leader.position = at
	foe.magic.grant(Rules.describe(52))
	foe.stamina = 19
	for step in 4:
		game.elapsed = step * game.STEP_SECONDS
		check(game.combat.action_step(foe) == (step == 1), "Exhaustion plus sluggish attack step %d" % step)
	foe.stamina = 100
	healer.cooldown = 0
	healer.magic.mana = healer.mana_limit()
	check(not Cast.execute(game, healer, 3, foe).is_empty(), "Wrong faction refused")


func _test_stance(friend: RtsUnit) -> void:
	ui._choose([friend] as Array[RtsUnit], false)
	ui.battle_panel.open_stances()
	ui.battle_panel.choose_stance(RtsUnit.Stance.MANUAL)
	check(game.combat.idle_command(friend, game.STEP_SECONDS) and friend.intent == "手动", "Disable auto targeting")
	friend.set_stance(RtsUnit.Stance.REST)
	check(game.command(friend, RtsOrder.new(RtsOrder.Kind.MOVE, 0, center)) and friend.stance == RtsUnit.Stance.MANUAL,
			"A move wakes a resting unit")
	friend.set_stance(RtsUnit.Stance.GUARD)
	check(friend.orders.is_empty() and friend.guard_origin == friend.position, "Hold position at the new post")
	friend.home_city = 3
	ui._return_home()
	check(not friend.orders.is_empty() and friend.orders[0].map_index == 0, "Lost home city falls back to the capital")
	var court := game.first_building("office", 3, 2)
	game.take_city(court, 0)
	ui._return_home()
	var destination := friend.orders[0].point
	var cell := game.maps[3].world_to_cell(destination)
	check(friend.orders[0].map_index == 3 and game.maps[3].is_open(cell) and destination == game.maps[3].cell_center(cell),
			"After recapture, return to an open ground cell in the home city")
	friend.home_city = 0
	friend.set_stance(RtsUnit.Stance.GUARD)


func _test_allies(friend: RtsUnit, foe: RtsUnit) -> void:
	var dip := game.diplomacy
	game.config.skirmish.diplomacy = false
	check(not dip.treaty(game, 1, true), "Fixed diplomacy rejects changes")
	ui.battle_panel.open_treaties()
	game.config.skirmish.diplomacy = true
	ui.battle_panel.open_treaties()
	ui.battle_panel.hide()
	var attack := RtsOrder.new(RtsOrder.Kind.ATTACK, 0, foe.position, foe)
	check(game.command(friend, attack), "Can target enemy")
	game.combat._shoot(friend, foe, friend.position, foe.position)
	var hp := foe.health
	check(dip.treaty(game, 1, true) and friend.orders.is_empty(), "Alliance cancels attacks")
	check(not game.can_target_unit(friend, foe) and not game.can_target_unit(foe, friend) and not game.command(friend, attack),
			"No hostile command between allies")
	game.combat.tick_arrows(5.0)
	check(foe.health == hp and not dip.treaty(game, 1, false), "Mid-flight alliance prevents damage and consumes the month")
	game.elapsed = dip.MONTH * game.STEP_SECONDS
	var gold := game.treasury
	var partner := game.stocks[2].count("gold")
	check(dip.transfer_gold(game, 1, 17) and game.treasury == gold - 17 and game.stocks[2].count("gold") == partner + 17, "Transfer between real balances")


func _test_ice(healer: RtsUnit, friend: RtsUnit, foe: RtsUnit) -> void:
	var mage := _class("MODEL-024", -2)
	var cart := game.spawn_unit("ballista", 0, 0, center)
	var captain := _hero(128, 9, 4)
	ui._choose([captain, cart] as Array[RtsUnit], false)
	ui._link_troops(captain, true)
	cart.magic.advance(cart, 26)
	var vehicle := game.units.find(cart)
	check(cart.commander == captain and cart.magic.effects.has(43), "Linked artillery borrows leader skills")
	var target := game.maps[0].world_to_cell(foe.position)
	check(Cast.ground(game, mage, 40, target).is_empty(), "Launch ground spell")
	var h := game.units.find(healer)
	var f := game.units.find(friend)
	var e := game.units.find(foe)
	var data := Snapshot.new().capture(ui)
	if not check(Snapshot.valid(data) and data.ice.size() == 1, "Valid mid-spell save"):
		return
	var copy := data.duplicate(true)
	copy.units[h].magic.ranks[3] = 7
	check(not Snapshot.valid(copy), "Reject excess skill points")
	if not check(Snapshot.new().restore(ui, data), "Load a spell in flight"):
		return
	healer = game.units[h]
	friend = game.units[f]
	foe = game.units[e]
	check(game.units[vehicle].commander != null and game.units[vehicle].magic.effects.has(43),
			"Artillery keeps passive auras across save/load")
	check(healer.magic.last_skill == 9, "Save the most recently used skill")
	check(healer.magic.ranks.get(3) == 1 and healer.magic.mana == healer.mana_limit(), "Spent points and mana persisted")
	check(friend.stance == RtsUnit.Stance.GUARD and friend.magic.effects.has(21) and friend.magic.effects.has(43), "Retain stance and both status groups")
	check(not game.hostile(0, 1) and game.diplomacy.last_month == 1, "Retain alliance and action limit")
	game.elapsed = game.diplomacy.MONTH * 2 * game.STEP_SECONDS
	check(game.diplomacy.treaty(game, 1, false) and game.hostile(0, 1), "Break alliance before impact")
	for i in data.ice[0].left:
		game.ice.advance(game)
	check(foe.magic.locked() and not friend.magic.locked(), "Impact uses the current relation")


func _cast(caster: RtsUnit, id: int, target: RtsUnit) -> bool:
	caster.cooldown = 0
	caster.magic.mana = caster.mana_limit()
	var cost := Rules.mana_cost(id, 0, caster.data)
	var why := Cast.execute(game, caster, id, target)
	return check(why.is_empty() and caster.magic.mana == caster.mana_limit() - cost and caster.magic.last_skill == id,
			"Cast %s with verified cost / %s" % [RtsUnit.Skills.label(id), why])


func _test_other_skills() -> void:
	var guard := _class("MODEL-024", 0)
	var warrior := _class("MODEL-184", 1)
	var sorcerer := _class("MODEL-025", -1)
	var healer := _class("MODEL-023", -2)
	var friend := game.spawn_unit("spearman", 0, 0, center)
	var foe := game.spawn_unit("spearman", 1, 0, center)
	foe.visible = true
	foe.position = center + Vector3(4, 0, -1)
	friend.position = center + Vector3(-4, 0, 0)
	friend.stamina = 0
	var speed := friend.travel_speed()
	var armor := friend.defense(false)
	_cast(guard, 1, friend)
	_cast(warrior, 20, friend)
	_cast(warrior, 2, friend)
	_cast(warrior, 15, friend)
	_cast(warrior, 22, friend)
	check(friend.stamina == 30 and friend.combat_condition == 55 and friend.travel_speed() == speed + 1 and
			friend.defense(false) == armor - 1, "Restore stamina and morale, add speed and reduce armor")
	var striker := _hero(48, 9, 2)
	var target := game.first_building("office", 2, 1)
	game.random_state = 112
	var normal := game.combat._damage(friend, target)
	check(normal == 23 and game.random_state == 112, "Normal strike uses no random sample")
	_cast(striker, 51, friend)
	game.random_state = 112
	check(game.combat._damage(friend, target) == 46 and game.random_state == 26500467,
			"Strike roll 4 doubles 23 and consumes one sample")
	game.random_state = 51
	check(game.combat._damage(friend, target) == normal and game.random_state == 13445674,
			"Strike roll 5 is exactly the threshold and fails")
	_cast(striker, 51, warrior)
	_cast(warrior, 21, warrior)
	var state := game.random_state
	var base: int = warrior.data.min_damage + floori((warrior.data.max_damage - warrior.data.min_damage) * 0.5)
	check(game.combat._damage(warrior, target) == base * 2 and game.random_state == state,
			"Shadow takes priority over strike without rolling")
	guard.cooldown = 0
	var before := guard.magic.mana
	check(not Cast.execute(game, guard, 0, friend).is_empty() and guard.magic.mana == before and friend.magic.effects.size() == 4,
			"Fifth active status rejected without cost")
	var attack_speed := foe.travel_speed()
	var armor_before := foe.defense(false)
	_cast(sorcerer, 28, foe)
	_cast(sorcerer, 29, foe)
	_cast(guard, 32, foe)
	_cast(healer, 33, foe)
	_cast(guard, 34, foe)
	foe.magic.advance(foe, 26)
	check(foe.stamina == 97 and foe.defense(false) == armor_before - 3 and foe.travel_speed() == attack_speed - 1
			and foe.combat_condition == 40, "Stack four debuffs and an instant morale loss")
	for tick in range(1, 300):
		foe.magic.advance(foe, tick)
	check(foe.magic.effects.is_empty(), "Debuffs expire after 300 simulation steps")
	_cast(_hero(42, 9, 0), 52, foe)
	foe.stamina = 100
	_cast(_hero(84, 9, 0), 8, foe)
	check(foe.stamina == 50 and foe.magic.effects.has(52), "Drain stamina and slow actions")
	var horse := game.spawn_unit("horse", 1, 0, center)
	horse.position = foe.position
	RtsMatch.Stable.approach_mount(game, foe, horse, game.STEP_SECONDS)
	if check(foe.mount == horse, "Mount before drain"):
		var drain := _hero(94, 9, 1)
		drain.health = 5
		var hp := foe.health
		var horse_hp := horse.health
		_cast(drain, 7, foe)
		check(foe.health == hp - 50 and horse.health == horse_hp - 50 and drain.health == 30, "Split damage between horse and rider")
		_cast(healer, 36, foe)
		check(foe.mount == null and horse.alive and horse.health == horse_hp - 50, "Dismount preserves horse and remaining HP")
	var leader := _hero(191, 9, 0)
	var guard_unit := game.spawn_unit("archer", 0, 0, center)
	guard_unit.commander = leader
	guard_unit.health = 1
	guard_unit.stamina = 0
	var shield := guard_unit.defense(true)
	for tick in range(1, 421):
		guard_unit.magic.advance(guard_unit, tick)
	check(guard_unit.magic.effects.has_all([44, 47, 49, 50]) and guard_unit.health == 2 and guard_unit.stamina == 1 and
			guard_unit.defense(true) == shield + 1 and guard_unit.combat_condition == 51, "All four passive clocks survive refresh")
	leader.magic.grant(Rules.describe(40))
	leader.health = 1
	leader.magic.mana = 0
	game.barracks.advance_supply(78)
	leader.magic.advance(leader, 78)
	check(leader.health == 1 and leader.magic.mana == 0, "Frozen level-nine general skips both regeneration paths")
	var agile := game.spawn_unit("archer", 0, 0, center)
	agile.commander = _hero(41, 9, 0)
	var speed_before := agile.travel_speed()
	agile.magic.advance(agile, 26)
	check(agile.travel_speed() == speed_before + 1, "Borrow march speed")
	agile.commander = _hero(47, 9, 0)
	agile.magic.advance(agile, 52)
	check(agile.magic.effects.has(46), "Archer receives marksman passive")
	agile.commander = _hero(65, 9, 0)
	agile.magic.advance(agile, 78)
	check(agile.magic.effects.has(45), "Cavalry passive recorded even while dismounted")
