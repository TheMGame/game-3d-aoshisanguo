extends SceneTree
## Godot --headless --path client --script res://test/skirmish_diplomacy_test.gd
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const State := preload("res://scripts/rts/save/match_state.gd")
const Dip := RtsMatch.Diplomacy
const STEP := Opening.STEP_SECONDS
var ui: Control
var game: Opening
var dip: Dip
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, text: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(text)
	return ok


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 4, "ai": 3, "tech": 1, "fog": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	dip = game.diplomacy
	await process_frame
	_opening()
	var initial := State.new().capture(ui)
	_negotiations()
	check(State.new().restore(ui, initial), "Return to initial diplomacy")
	_computers()
	check(State.new().restore(ui, initial), "Reset for rival relief")
	_rites()
	check(State.new().restore(ui, initial), "Reset before annexation")
	_annex()
	check(State.new().restore(ui, initial), "Reset before computer expansion")
	_second_city()
	check(State.new().restore(ui, initial), "Reset before coalition")
	_victory()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish diplomacy: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _month(i: int) -> void:
	game.elapsed = STEP * Dip.MONTH * i


func _opening() -> void:
	var icons := {}
	for action in Dip.ACTIONS:
		var icon: Texture2D = ui.battle_panel._pact_icon(action)
		check(icon != null and icon.get_width() == 80 and not icons.has(icon), "Unique diplomacy icon " + action)
		icons[icon] = true
	for tier in 3:
		var base: int = [100, 200, 300][tier]
		var row := Opening.Start.rivals(794, 1, 0, tier)[0]
		check(row.gold == 2 * [150, 300, 600][tier] and row.residents == 9000, "Rival treasury and population %d" % tier)
		check(row.goods == [2 * base, 5 * base, 3 * base, base, 2 * base, 5 * base], "Six independent stock draws %d" % tier)
	var fixed := game.skirmish.duplicate()
	fixed.diplomacy = false
	check(Dip.valid(dip.capture(), fixed, game.elapsed, STEP), "Locked opening computer pacts survive validation")
	for side in range(1, 4):
		check(dip.propose(game, side, 0, "alliance") and dip.answer(game, side, true), "Accept visiting ally %d" % side)
	check(not dip.can_share_victory(game) and not game.finished, "Mutual pacts cannot end the opening month")
	dip.start(3)


func _negotiations() -> void:
	var stock := game.stocks[2]
	var balance := game.treasury + stock.count("gold")
	check(not dip.propose(game, 0, 1, "alliance", 0) and dip.last_month == 0 and game.hostile(0, 1), "Underfunded offer declined")
	check(game.treasury + stock.count("gold") == balance and not dip.transfer_gold(game, 1, 1), "Decline spends action but no gold")
	_month(1)
	var soldier := Dip.Transfer.soldiers(game, 0)[0]
	var opponent := Dip.Transfer.soldiers(game, 1)[0]
	var village: RtsStructure = game.structures.filter(func(site): return site.kind == "village")[0]
	game.set_village_owner(village, 1)
	check(game.command(soldier, RtsOrder.new(RtsOrder.Kind.CAPTURE, 1, village.position, village)), "Cross-map capture queued")
	var price := dip.quote(game, 0, 1, "truce")
	check(dip.propose(game, 0, 1, "truce", price) and not game.hostile(0, 1) and soldier.orders.is_empty(), "Peace cancels attack")
	check(dip.relation(0, 1) == "neutral" and dip.relation(1, 0) == "neutral" and game.hostile(1, -1), "Neutral pair symmetric, independent of villages")
	_month(2)
	check(not dip.propose(game, 0, 1, "aid") and dip.last_month == 1, "No aid from neutral powers")
	price = dip.quote(game, 0, 1, "alliance")
	check(dip.propose(game, 0, 1, "alliance", price) and dip.relation(0, 1) == "ally", "Neutral becomes ally")
	check(not dip.share_victory(game), "An unrelated enemy prevents shared victory")
	_month(3)
	for status in [14, 26, 37]:
		opponent.magic.effects[status] = 1
		check(opponent not in Dip.Transfer.soldiers(game, 1), "Unavailable reinforcement %d" % status)
		opponent.magic.effects.erase(status)
	var donor := game.unit_count(1)
	var local := game.unit_count()
	check(dip.propose(game, 0, 1, "aid") and game.unit_count(1) == donor - 3 and game.unit_count() == local + 3,
			"Reinforcement transfers existing soldiers")
	check(opponent.side == 0 and opponent.research == game.research and opponent.home_city == 0 and not opponent.orders.is_empty(),
			"Reinforcement belongs to recipient and marches home")
	_month(4)
	check(dip.propose(game, 0, 1, "war") and game.hostile(0, 1), "Declared war")
	_month(5)
	check(dip.transfer_gold(game, 1, 10) and game.treasury + stock.count("gold") == balance, "Transfer conserves funds")
	_month(6)
	check(not dip.propose(game, 0, 1, "tribute", 5), "A peer rebuffs forced tribute")
	check(dip.propose(game, 1, 0, "tribute", 10) and dip.offers.has(1), "Incoming demand")
	var gold := game.treasury
	check(dip.answer(game, 1, true) and game.treasury == gold - 10 and not dip.answer(game, 1, true), "Answer settles once")
	check(game.treasury + stock.count("gold") == balance, "Both balance sheets updated")


func _computers() -> void:
	var step := Dip.DAY * 9
	game.elapsed = STEP * step
	game.paused = true
	dip.advance(game, step)
	game.paused = false
	game.config.skirmish.diplomacy = false
	dip.advance(game, step)
	check(dip.offers.is_empty() and not dip.propose(game, 1, 0, "truce"), "No diplomacy while paused or fixed")
	game.config.skirmish.diplomacy = true
	dip.advance(game, step)
	check(dip.offers.has(1) and dip.last_month == -1, "Computer sends first proposal")
	dip.advance(game, step)
	check(dip.offers.size() == 1 and not dip.propose(game, 1, 2, "truce"), "One computer action per month")
	check(dip.relation(2, 3) == "ally" and dip.propose(game, 2, 3, "war") and game.hostile(3, 2), "Computer breaks opening alliance")
	check(dip.propose(game, 3, 2, "truce", dip.quote(game, 3, 2, "truce")) and not game.hostile(3, 2), "AI bilateral neutrality")
	var data: Dictionary = bytes_to_var(var_to_bytes(State.new().capture(ui)))
	check(State.valid(data), "Pending offer serialized")
	var invalid := data.duplicate(true)
	invalid.diplomacy.offers[1].amount = -1
	check(not State.valid(invalid), "Reject negative tribute")
	invalid = data.duplicate(true)
	invalid.diplomacy.pairs[Vector2i(3,2)] = "neutral"
	check(not State.valid(invalid), "Reject reversed pair")
	invalid = data.duplicate(true)
	invalid.diplomacy.used[1] = 55
	check(not State.valid(invalid), "Reject future action")
	invalid = data.duplicate(true)
	invalid.diplomacy = {"allies": [2], "last_month": 0}
	check(State.valid(invalid) and State.new().restore(ui, invalid) and dip.relation(2, 0) == "ally" and dip.offers.is_empty(), "Read old agreement")
	check(State.new().restore(ui, data) and dip.offers.has(1) and not game.hostile(2, 3), "Restore offers and relationships")
	ui.battle_panel.open_treaties()
	for button in ui.battle_panel.find_children("*", "Button", true, false):
		if button.text == "同意":
			button.pressed.emit()
			break
	check(not dip.offers.has(1) and not game.hostile(0, 1) and dip.last_month == -1, "UI accepts without spending sender action")
	ui.battle_panel.hide()
	_month(1)
	check(dip.propose(game, 2, 0, "truce") and dip.answer(game, 2, false) and game.hostile(0, 2), "Reject incoming offer")
	dip.propose(game, 3, 0, "truce")
	_month(2)
	dip.advance(game, Dip.MONTH * 2)
	check(not dip.offers.has(3) and not dip.answer(game, 3, true), "Old messages expire")


func _rites() -> void:
	var arch := game.first_building("arch", 2, 1)
	var workers := game.units.filter(func(u): return u.kind == "worker" and u.side == 1)
	var at := game.opponents._site(game, arch, "temple", workers)
	if not check(at.is_finite(), "Temple placement"):
		return
	var shrine := game.spawn_structure("temple", 1, 2, at, true)
	var stock := game.stocks[2]
	stock.amounts.gold = 500
	game.temples.disasters[2] = {3: 20, 7: 1}
	var grain := stock.count("grain")
	var gold := game.treasury
	game.opponents._relief(game)
	if not check(game.temples.jobs.has(shrine) and game.temples.jobs[shrine].index == 3, "Automatic temple response"):
		return
	check(stock.count("grain") < grain and stock.count("gold") < 500 and game.treasury == gold, "Rival pays relief using its own stock")
	var paid := stock.amounts.duplicate()
	game.opponents._relief(game)
	check(paid == stock.amounts and game.temples.relief[2][3][2] == 100, "No second relief charge")
	var data := State.new().capture(ui)
	if not check(State.valid(data) and State.new().restore(ui, data), "Rival ritual restored"):
		return
	shrine = game.first_building("temple", 2, 1)
	var court := game.first_building("office", 2, 1)
	var morale := court.local_morale
	game.TempleDisasters.advance(game, Dip.DAY, func(): return 0)
	check(court.local_morale == morale, "Full relief prevents indirect loss")
	game.temples.jobs[shrine].elapsed = game.temples.jobs[shrine].ticks
	game.temples.tick(127)
	check(not game.temples.disasters[2].has(3) and not game.temples.jobs.has(shrine), "Rival rite ends local plague")
	var general: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 1)[0]
	game.appoint_officer(RtsMatch.Office.RITUAL, general, 1)
	shrine.incense = 100
	game.opponents._relief(game)
	if check(game.temples.jobs.get(shrine, {}).get("index") == 11, "Appointed priest can start national rite"):
		game.temples.jobs[shrine].elapsed = game.temples.jobs[shrine].ticks
		game.temples.tick(128)
		check(game.rival_factions[1].fortune == 63 and game.temples.fortune == 60, "Fortune belongs to the caster")


func _annex() -> void:
	var court := game.first_building("office", 2, 1)
	var general: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 1)[0]
	var village: RtsStructure = game.structures.filter(func(b): return b.kind == "village")[0]
	game.set_village_owner(village, 1)
	var gold := game.treasury + game.stocks[2].count("gold")
	var lab := game.research_for(1)
	var arch := game.first_building("arch", 2, 1)
	var workers := game.units.filter(func(u): return u.kind == "worker" and u.side == 1)
	var site := game.spawn_structure("academy", 1, 2, game.opponents._site(game, arch, "academy", workers), true)
	check(game.appoint_officer(game.Office.SCIENCE, general, 1) and not lab.options().is_empty()
			and lab.start(site, lab.options()[0].family), "Rival academy has a refundable job")
	check(dip.treaty(game, 1, true), "Sign prerequisite pact")
	_month(1)
	check(not dip.propose(game, 0, 1, "annex") and court.side == 1, "An equal ally can refuse annexation")
	_month(2)
	for i in 7:
		var extra := game.spawn_unit("archer", 0, 0, game.home.position)
		extra.restore_combat(5, extra.Progress.limit(false, 5))
	check(dip.strength(game, 0) >= 2 * dip.strength(game, 1), "Recipient now has twice the strength")
	game.ice._shots.append({"side": 1})
	game.fields._active.append({"side": 1})
	check(dip.propose(game, 0, 1, "annex") and court.side == 0 and village.side == 0, "Stronger ally annexes cities and villages")
	check(game.ice._shots[0].side == 0 and game.fields._active[0].side == 0, "Pending spells follow merged faction")
	game.ice._shots.clear()
	game.fields._active.clear()
	check(game.unit_count(1) == 0 and general.side == 0 and general.research == game.research, "No orphaned army")
	check(game.treasury == gold and game.stocks[2].count("gold") == 0 and not dip.active(game, 1), "No duplicate treasury or retired offers")
	var saved := State.new().capture(ui)
	check(State.valid(saved) and State.new().restore(ui, saved) and game.owns_city(2), "Annexed game survives reload")


func _second_city() -> void:
	var former := game.first_building("office", 2, 1)
	var second := game.first_building("office", 3, 2)
	Dip.Transfer.annex(game, 2, 1)
	dip.retire(2)
	game.opponents.advance(game, 4)
	check(second.side == 1 and game.opponents.cities[3].training > 0, "Secondary city gets its own labor budget")
	game.take_city(former, 0)
	check(not game.finished and Dip.Transfer.capital(game, 1) == 3, "Rival survives in remaining city")
	game.opponents.advance(game, 7 * Dip.DAY)
	check(game.appointed(game.Office.SECURITY, 1) != null, "Remaining city resumes appointments")
	var saved := State.new().capture(ui)
	check(State.valid(saved) and State.new().restore(ui, saved) and Dip.Transfer.capital(game, 1) == 3,
			"Computer expansion survives reload")


func _victory() -> void:
	check(dip.propose(game, 2, 3, "war"), "One broken link prevents early victory")
	for i in range(1, 4):
		_month(i)
		check(dip.treaty(game, i, true), "Sign player pact %d" % i)
	check(not dip.can_share_victory(game), "Player alliances are not transitive")
	game.stocks[3].amounts.gold = 1000
	check(dip.propose(game, 2, 3, "alliance", 100) and not game.hostile(3, 2), "Computers sign bilateral pact")
	check(dip.share_victory(game) and game.finished, "Last surviving coalition can claim victory")
