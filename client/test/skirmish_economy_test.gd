extends "res://test/skirmish_diplomacy_test.gd"
## Godot --headless --path client --script res://test/skirmish_economy_test.gd
const Calendar := Opening.Calendar
const Market := Opening.Market


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 4, "ai": 3, "tech": 2, "fog": false, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	dip = game.diplomacy
	await process_frame
	var initial := State.new().capture(ui)
	_taxes_and_healing()
	if check(State.new().restore(ui, initial), "Reset before caravan checks"):
		_caravans()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish economy: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _building(kind: String, side: int, city: int) -> RtsStructure:
	var arch := game.first_building("arch", city, side)
	var workers := game.units.filter(func(u): return u.kind == "worker" and u.side == side and u.map_index == city)
	var point := game.opponents._site(game, arch, kind, workers)
	if not check(point.is_finite(), "Build " + kind):
		return null
	return game.spawn_structure(kind, side, city, point, true)


func _taxes_and_healing() -> void:
	var former := game.first_building("office", 2, 1)
	var second := game.first_building("office", 3, 2)
	var village: RtsStructure = game.structures.filter(func(s): return s.kind == "village")[0]
	game.set_village_owner(village, 1)
	village.tax_rate = 10
	village.villagers = 5000
	former.tax_rate = 0
	var gold := game.stocks[2].count("gold")
	Calendar.advance(game, Calendar.WEEK, func(): return 0)
	check(game.stocks[2].count("gold") == gold + 20, "No computer multiplier on village taxes")
	Dip.Transfer.annex(game, 2, 1)
	dip.retire(2)
	var shrine := _building("temple", 1, 2)
	if shrine == null:
		return
	var here: RtsUnit = game.units.filter(func(u): return u.kind == "worker" and u.map_index == 2)[0]
	var away: RtsUnit = game.units.filter(func(u): return u.kind == "worker" and u.map_index == 3)[0]
	var other := game.spawn_unit("worker", 0, 2, here.position)
	var general: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.map_index == 3)[0]
	for person in [here, away, other, general]:
		person.health = 1
	for key in ["food", "meat", "wine"]:
		game.stocks[2].amounts[key] = 500
	shrine.incense = 100
	if check(game.appoint_officer(RtsMatch.Office.RITUAL, general, 1) and game.temples.start(shrine, 10, -1, 1),
			"Start the national healing rite in the first city"):
		game.temples.jobs[shrine].elapsed = game.temples.jobs[shrine].ticks
		game.temples.tick(127)
		check(here.health == here.data.hp and away.health == 1 and other.health == 1 and general.health == general.data.hp,
				"Heal local workers and nationwide troops of the caster only")
	game.take_city(former, 0)
	second.tax_rate = 10
	second.local_morale = 50
	second.villagers = 7500
	gold = game.stocks[3].count("gold")
	var lost := game.stocks[2].count("gold")
	Calendar.advance(game, 2 * Calendar.WEEK, func(): return 0)
	check(game.stocks[3].count("gold") == gold + 20 + 20 and game.stocks[2].count("gold") == lost,
			"Only the surviving capital collects double city taxes and single village taxes")


func _caravans() -> void:
	var rival := _building("market", 1, 2)
	var home := _building("market", 0, 0)
	if rival == null or home == null:
		return
	var court := game.first_building("office", 2, 1)
	court.merchant_block_until = Market.WEEK + 1
	game.exchange.dispatch(game, Market.WEEK)
	var visit := game._visits[rival]
	var ours := game._visits[home]
	check(not visit.attackable() and ours.attackable(), "Block just the computer city")
	var soldier := game.spawn_unit("archer", 0, 0, ours.location() + Vector3.RIGHT * 4)
	check(game.command(soldier, RtsOrder.new(RtsOrder.Kind.ATTACK, 0, ours.location(), ours)), "Target player caravan")
	# Simulate an old save where the earlier computer market did not own an ID.
	game._visits.erase(rival)
	var legacy := State.new().capture(ui)
	game._visits[rival] = visit
	if not check(State.valid(legacy) and State.new().restore(ui, legacy), "Restore legacy computer market"):
		return
	rival = game.first_building("market", 2, 1)
	home = game.first_building("market", 0, 0)
	visit = game._visits[rival]
	ours = game._visits[home]
	soldier = game.units.back()
	check(not visit.attackable() and not soldier.orders.is_empty() and soldier.orders[0].target == ours,
			"Legacy caravan target ID is unchanged")
	soldier.clear_orders()
	game.exchange.dispatch(game, Market.WEEK + Market.MONTH)
	check(visit.attackable() and not game.exchange.submit(game, rival, true, [100, 0, 0, 0, 0, 0]),
			"Rival welcomes its own visitor without access to player orders")
	visit.step(STEP)
	visit.health -= 7
	var data: Dictionary = bytes_to_var(var_to_bytes(State.new().capture(ui)))
	var invalid := data.duplicate(true)
	invalid.structures[game.structures.find(rival)].visit.buy[0] = 100
	check(not State.valid(invalid), "Computer visit cannot inherit player orders")
	var expected := visit.capture()
	if not check(State.valid(data) and State.new().restore(ui, data), "Restore computer visit"):
		return
	rival = game.first_building("market", 2, 1)
	visit = game._visits[rival]
	check(visit.capture() == expected and visit.visible, "Preserve phase, clock and damage")
	visit.step(30)
	check(visit.present(), "Caravan arrives after reload")
	game.take_city(game.first_building("office", 2, 1), 0)
	check(game._visits[rival] == visit and visit.present(), "Neutral visitor survives transfer")
	visit.withdraw()
	check(game.exchange.submit(game, rival, true, [100, 0, 0, 0, 0, 0]), "Queue order under player ownership")
	game.take_city(game.first_building("office", 2, 0), 3)
	game.exchange.dispatch(game, Market.WEEK + 2 * Market.MONTH)
	check(rival.side == 3 and game._visits[rival].attackable() and game._visits[rival].buy == Market.EMPTY,
			"Rival recapture discards orders and allows a new caravan")
