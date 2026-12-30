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
	_friendship()
	check(State.new().restore(ui, initial), "Reset after affinity check")
	_send_aid()
	check(State.new().restore(ui, initial), "Reset after squad transfer")
	_intrigue()
	check(State.new().restore(ui, initial), "Reset after intrigue")
	_envoys()
	check(State.new().restore(ui, initial), "Reset after travelling envoy")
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
	check(dip.friendship(0, 1) == 0 and dip.friendship(2, 1) == 100, "Opening relationship and affinity are separate")
	for side in range(1, 3):
		check(dip.propose(game, side, 0, "alliance") and dip.answer(game, side, true), "Accept visiting ally %d" % side)
	check(not dip.can_share_victory(game) and not game.finished, "Remaining enemy prevents victory")
	check(dip.propose(game, 3, 0, "alliance"), "Final proposal is pending")
	dip._set_relation(game, 0, 3, "ally")
	check(dip.can_share_victory(game), "No additional calendar gate for an opening coalition")
	dip._set_relation(game, 0, 3, "enemy")
	game.elapsed = STEP * Dip.DAY
	dip.advance(game, Dip.DAY)
	check(not game.hostile(0, 1) and dip.envoys.size() == 2 and State.valid(State.new().capture(ui)),
			"Daily pact breaks also use the envoy queue")
	game.elapsed += 2 * STEP
	dip.deliver(game, Dip.DAY + 2)
	check(game.hostile(0, 1) and game.hostile(0, 3) and not game.finished, "Low affinity breaks changeable pacts")
	game.elapsed = 0
	dip.start(3)


func _friendship() -> void:
	check(Dip.gift_score(0, 6900, 7200) == 69, "One less than alliance threshold")
	check(Dip.gift_score(69, 689, 689) == 69 and Dip.gift_score(69, 690, 690) == 70, "Gift divisor increases with affinity")
	for ratio in range(2, 7):
		check(Dip.gift_score(0, 12800, 12801 * ratio) == [100, 1, 2, 4, 16][ratio - 2], "Treasury ratio %d" % ratio)
	game.treasury += 10000
	check(dip.transfer_gold(game, 1, 6900) and dip.friendship(1, 0) == 69, "Actual payment changes symmetric affinity")
	_month(1)
	check(not dip.propose(game, 0, 1, "alliance") and game.hostile(0, 1), "Computer refuses 69")
	var data: Dictionary = bytes_to_var(var_to_bytes(State.new().capture(ui)))
	var broken := data.duplicate(true)
	broken.diplomacy.favor[Vector2i(0, 1)] = 101
	check(not State.valid(broken), "Reject out-of-range affinity")
	broken = data.duplicate(true)
	broken.diplomacy.favor[Vector2i(1, 0)] = 50
	check(not State.valid(broken), "Reject reversed affinity")
	check(State.valid(data) and State.new().restore(ui, data) and dip.friendship(0, 1) == 69, "Restore affinity")
	broken = data.duplicate(true)
	broken.diplomacy.sent_weeks[0] += 1
	check(not State.valid(broken), "Reject future mission within current month")
	game.elapsed = STEP * (Dip.MONTH + Dip.WEEK - 1)
	check(dip.sent(game, 0) and not dip.transfer_gold(game, 1, 1), "Mission spent until end of first week")
	game.elapsed += STEP
	check(not dip.sent(game, 0) and dip.transfer_gold(game, 1, 1) and dip.last_month == 1, "New mission in second week of the same month")
	_month(2)
	dip.treaty(game, 2, true)
	data = State.new().capture(ui)
	data.diplomacy.erase("favor")
	data.diplomacy.erase("sent_weeks")
	check(State.valid(data) and State.new().restore(ui, data) and dip.friendship(0, 2) == 70 and dip.friendship(2, 3) == 100,
			"Legacy signed pacts survive score migration")
	game.elapsed += STEP * 3 * Dip.WEEK
	check(dip.sent(game, 0), "Month-only saves retain spent mission")
	_month(3)
	check(not dip.sent(game, 0), "Month-only saves unlock next month")


func _send_aid() -> void:
	check(dip.treaty(game, 1, true), "Sign ally for directed aid")
	_month(1)
	var company: Array = []
	for i in 4:
		company.append(game.spawn_unit("archer", 0, 0, game.home.position))
	var soldier := Dip.Transfer.soldiers(game, 0)[0]
	soldier.commander = company[0]
	var engine := game.spawn_unit("ballista", 0, 0, game.home.position)
	var kite := game.spawn_unit("kite_cart", 0, 0, game.home.position)
	var worker: RtsUnit = game.units.filter(func(u): return u.kind == "worker" and u.side == 0)[0]
	var general: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 0)[0]
	var rival := Dip.Transfer.soldiers(game, 1)[0]
	company.append(engine)
	check(not dip.send_aid(game, 1, [worker, general, rival, kite]), "Invalid aid does not spend the week")
	ui.groups[2] = company + [company[0], worker, general, rival, kite]
	check(Dip.Transfer.available_group(game, ui.groups[2]).size() == 5, "Deduplicate and filter by ownership and eligibility")
	ui.battle_panel._relations(1)
	for button in ui.battle_panel.find_children("*", "Button", true, false):
		if button.text == "派出援军":
			button.pressed.emit()
			break
	ui.battle_panel.hide()
	check(company.all(func(unit): return unit.side == 1 and unit.home_city == 2 and not unit.orders.is_empty()),
			"Selected squad transfers in full and heads for the ally")
	check(ui.groups[2] == [worker, general, kite] and soldier.commander == null, "Detach donor's groups and followers")
	check(not dip.sent(game, 0) and dip.transfer_gold(game, 1, 100), "Sending a squad bypasses the envoy queue")
	check(not dip.send_aid(game, 1, [soldier]) and soldier.side == 0, "Squad dispatch checks weekly eligibility")
	var data := State.new().capture(ui)
	check(State.valid(data) and State.new().restore(ui, data) and ui.groups[2].size() == 3, "Transferred units survive reload")


func _intrigue() -> void:
	game.random_state = 172 # First CRT draw is 600.
	var gold := game.treasury
	check(not dip.intrigue(game, 1, 1) and not dip.intrigue(game, 0, 2) and not dip.intrigue(game, 1, 4)
			and game.random_state == 172 and not dip.sent(game, 0), "Only two distinct active foreign powers can be targeted")
	check(not dip.intrigue(game, 1, 2) and dip.friendship(1, 2) == 100 and dip.sent(game, 0),
			"Failed intrigue consumes the envoy but leaves the target pair alone")
	game.elapsed = STEP * Dip.WEEK
	game.random_state = 1
	ui.battle_panel._relations(1)
	for button in ui.battle_panel.find_children("*", "Button", true, false):
		if button.text == "离间":
			button.pressed.emit()
			break
	check(dip.envoys.size() == 1 and dip.friendship(2, 1) == 100 and game.random_state == 1, "Intrigue is rolled only on arrival")
	check(ui.battle_panel.find_children("*", "Label", true, false).any(func(label): return label.text.contains("使者在途")),
			"Outgoing mission visible in diplomacy panel")
	ui.battle_panel.hide()
	game.elapsed += STEP * 302
	dip.deliver(game, Dip.WEEK + 302)
	check(dip.friendship(2, 1) == 95 and dip.friendship(1, 3) == 100 and dip.friendship(0, 1) == 0,
			"UI intrigue reduces only the selected pair's affinity")
	check(game.treasury == gold and dip.sent(game, 0) and not dip.intrigue(game, 2, 1), "No price or repeat intrigue")
	var data := State.new().capture(ui)
	check(State.valid(data) and State.new().restore(ui, data) and dip.friendship(2, 1) == 95, "Intrigue persists")
	game.elapsed = STEP * Dip.WEEK * 2
	game.random_state = 1
	dip.favor[Vector2i(1, 2)] = 35
	check(dip.intrigue(game, 2, 1) and dip.friendship(1, 2) == 30 and not game.hostile(1, 2), "Intrigue alone does not break the pact")
	game.elapsed += STEP * Dip.DAY
	dip.advance(game, Dip.WEEK * 2 + Dip.DAY)
	game.elapsed += STEP * 2
	dip.deliver(game, Dip.WEEK * 2 + Dip.DAY + 2)
	check(game.hostile(1, 2) and not game.hostile(2, 3), "Computer breaks the weakened pact at dawn")
	game.elapsed = STEP * Dip.WEEK * 3
	game.random_state = 1
	dip.favor[Vector2i(1, 2)] = 3
	check(dip.intrigue(game, 1, 2) and dip.friendship(1, 2) == 0, "Affinity cannot fall below zero")
	_month(1)
	game.treasury = 83
	var balance := game.stocks[2].count("gold")
	ui.battle_panel._relations(1)
	check(ui.battle_panel.find_children("*", "Label", true, false).any(func(label): return label.text == "实付83金 · 友好度0"),
			"Preview limits a tribute to the actual balance")
	for button in ui.battle_panel.find_children("*", "Button", true, false):
		if button.text == "进贡":
			button.pressed.emit()
			break
	ui.battle_panel.hide()
	check(game.treasury == 0 and game.stocks[2].count("gold") == balance, "Gold deducted when leaving, not yet delivered")
	game.elapsed += STEP * 302
	dip.deliver(game, Dip.MONTH + 302)
	check(game.treasury == 0 and game.stocks[2].count("gold") == balance + 83, "Payment uses available gold when short")


func _envoys() -> void:
	game.treasury = 2800
	game.stocks[2].amounts.gold = 300
	check(dip.dispatch(game, 0, 1, "gift", 2000) and game.treasury == 800 and dip.envoys.size() == 1,
			"Dispatch holds the paid balance")
	game.paused = true
	game.advance(302 * STEP)
	check(game.elapsed == 0 and dip.friendship(0, 1) == 0, "Pause holds a travelling mission")
	game.paused = false
	game.advance(301 * STEP)
	check(game.stocks[2].count("gold") == 300 and dip.envoys.size() == 1 and dip.friendship(0, 1) == 0,
			"Compare before incrementing the counter")
	var saved: Dictionary = bytes_to_var(var_to_bytes(State.new().capture(ui)))
	check(State.valid(saved) and State.new().restore(ui, saved) and game.treasury == 800 and dip.envoys.size() == 1,
			"No double charge on reload one tick before arrival")
	for field in ["departed", "sender", "target", "amount", "other", "action"]:
		var bad := saved.duplicate(true)
		bad.diplomacy.envoys[0][field] = "unknown" if field == "action" else -2
		check(not State.valid(bad), "Reject invalid envoy " + field)
	var duplicate := saved.duplicate(true)
	duplicate.diplomacy.envoys.append(duplicate.diplomacy.envoys[0].duplicate())
	check(not State.valid(duplicate), "Only one paid mission per sender per week")
	var excessive := saved.duplicate(true)
	excessive.diplomacy.envoys[0].amount = 2001
	check(not State.valid(excessive), "Reject excess prepaid gold")
	game.advance(STEP)
	check(game.stocks[2].count("gold") == 2300 and game.treasury == 800 and dip.envoys.is_empty() and dip.friendship(0, 1) == 20,
			"Automatic delivery on step 302 even if auto economy is off")
	game.advance(STEP)
	check(game.stocks[2].count("gold") == 2300, "No repeated delivery after reload")
	_month(1)
	dip.favor[Vector2i(0, 1)] = 69
	check(dip.dispatch(game, 0, 1, "alliance") and game.hostile(0, 1), "Alliance awaits a reply")
	dip.favor[Vector2i(0, 1)] = 70
	game.advance(STEP * 302)
	check(not game.hostile(0, 1), "Alliance checks affinity at arrival")
	_month(2)
	check(dip.dispatch(game, 0, 1, "war"), "Break agreement through envoy")
	game.advance(STEP)
	check(not game.hostile(0, 1), "Zero-limit war is still queued")
	game.advance(STEP)
	check(game.hostile(0, 1), "Zero-limit war resolves on second call")
	game.elapsed = STEP * (Dip.MONTH * 3 - 5)
	check(dip.dispatch(game, 1, 0, "truce"), "Computer departs at month end")
	game.advance(302 * STEP)
	check(dip.offers.has(1) and dip.offers[1].month == 3 and State.valid(State.new().capture(ui)), "Arrival can cross month end")
	_month(4)
	var gold := game.treasury
	check(dip.propose(game, 2, 1, "war"), "Capture requires a hostile attacker")
	check(dip.dispatch(game, 0, 1, "gift", 100), "Dispatch before a court falls")
	game.take_city(game.first_building("office", 2, 1), 2)
	game.advance(STEP)
	check(dip.envoys.is_empty() and game.treasury == gold, "Retired recipient returns payment to surviving sender")
	_month(5)
	var stock := game.stocks[3].count("gold")
	check(dip.propose(game, 2, 3, "war"), "Invader is hostile to the second rival")
	check(dip.dispatch(game, 3, 2, "gift", 100), "Rival sends gold before losing last city")
	game.take_city(game.first_building("office", 4, 3), 2)
	game.advance(STEP)
	check(dip.envoys.is_empty() and game.stocks[3].count("gold") == stock, "Retired sender cannot deliver after elimination")


func _negotiations() -> void:
	var stock := game.stocks[2]
	game.treasury += 7000
	var balance := game.treasury + stock.count("gold")
	check(not dip.propose(game, 0, 1, "alliance", 100) and dip.last_month == -1, "Alliance cannot be bought at the old price")
	check(not dip.propose(game, 0, 1, "alliance", 0) and dip.last_month == 0 and game.hostile(0, 1), "Unfriendly alliance declined")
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
	ui.battle_panel._relations(1)
	var input: SpinBox = ui.battle_panel.find_children("*", "SpinBox", true, false)[0]
	check(input.min_value == 100 and input.max_value == 2000 and input.value == 500, "Tribute limits and default")
	input.value = 7000
	check(ui.battle_panel.find_children("*", "Label", true, false).any(func(label): return label.text == "实付2000金 · 友好度20"),
			"Gold preview follows the slider")
	ui.battle_panel.hide()
	check(dip.transfer_gold(game, 1, 7000) and dip.friendship(0, 1) == 70, "Tribute reaches the threshold")
	_month(3)
	price = dip.quote(game, 0, 1, "alliance")
	var before := game.treasury
	check(price == 0 and dip.propose(game, 0, 1, "alliance", price) and dip.relation(0, 1) == "ally"
			and game.treasury == before, "Computer accepts at 70 without charging another fee")
	check(not dip.share_victory(game), "An unrelated enemy prevents shared victory")
	_month(4)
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
	_month(5)
	check(dip.propose(game, 0, 1, "war") and game.hostile(0, 1) and dip.friendship(1, 0) == 30, "Declared war caps affinity")
	_month(6)
	check(dip.transfer_gold(game, 1, 10) and game.treasury + stock.count("gold") == balance, "Transfer conserves funds")
	_month(7)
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
	check(dip.envoys.size() == 1 and dip.offers.is_empty(), "Computer envoy travels before the player receives it")
	game.elapsed += STEP * 302
	dip.deliver(game, step + 302)
	check(dip.offers.has(1) and dip.last_month == -1, "Computer sends first proposal")
	dip.advance(game, step)
	check(dip.offers.size() == 1 and not dip.propose(game, 1, 2, "truce"), "One computer action per week")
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
	game.stocks[3].amounts.gold = 12000
	check(dip.propose(game, 2, 3, "gift", 12000) and dip.friendship(2, 3) == 70, "Computers rebuild affinity after war")
	_month(4)
	check(dip.propose(game, 2, 3, "alliance") and not game.hostile(3, 2), "Computers sign bilateral pact")
	check(game.finished, "Last surviving coalition wins automatically")
