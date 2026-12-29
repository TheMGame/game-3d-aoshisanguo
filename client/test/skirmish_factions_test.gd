extends SceneTree
## Godot --headless --path client --script res://test/skirmish_factions_test.gd
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Calendar := Opening.Calendar
const STEP := Opening.STEP_SECONDS
var ui: Control
var game: Opening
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
	game.skirmish.merge({"map": 14, "cities": 8, "ai": 7, "difficulty": 2, "tech": 2, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	_opening()
	_city_clock()
	_appointments()
	_disasters()
	_research()
	_reload_week()
	_diplomacy()
	_upgrade()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish factions: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _opening() -> void:
	check(game.rival_factions.size() == 7 and game.research_for(-1) == null, "Seven computers, no neutral tech")
	check(game.temples.fortune == 60 and game.public_order == 80 and game.rival_factions[1].fortune == 60
			and game.first_building("office", 2, 1).local_order == 80, "Skirmish fortune and order")
	var distinct := {}
	for side in 8:
		var lab := game.research_for(side)
		check(not distinct.has(lab) and lab.level == 2 and lab.completed_count() == 47, "Independent tier %d" % side)
		distinct[lab] = true
		var units := game.units.filter(func(u): return u.side == side)
		check(units.all(func(u): return u.research == lab), "Opening ownership %d" % side)
		var worker: RtsUnit = units.filter(func(u): return u.kind == "worker")[0]
		var bow := game.spawn_unit("archer", side, worker.map_index, worker.position)
		check(worker.carry_capacity() == 36 and bow.data.damage == 14.5 and bow.data.range == 7.5
				and bow.sight_radius() == 14, "Worker and archer parity %d" % side)
		var court := game.first_building("office", worker.map_index, side)
		check(court.data.hp == game.home.data.hp and court.data.sight == game.home.data.sight, "Court parity %d" % side)


func _city_clock() -> void:
	game.residents = 29990
	game.tax_rate = 100
	game.morale = 85
	game.public_order = 77
	var gold := game.treasury
	var draw := func(): return 0
	Calendar.advance(game, Calendar.DAY - 1, draw)
	check(game.residents == 29990, "Wait for the daily rollover")
	Calendar.advance(game, Calendar.DAY, draw)
	check(game.residents == 30074 and game.treasury == gold and game.morale == 85, "Growth before taxes")
	game.paused = true
	Calendar.advance(game, Calendar.WEEK, draw)
	check(game.residents == 30074 and game.public_order == 77, "Pause")
	game.paused = false
	var court := game.first_building("office", 2, 1)
	court.local_order = 55
	court.local_morale = 40
	Calendar.advance(game, Calendar.WEEK, draw)
	check(game.residents == 30158 and game.public_order == 74 and game.morale == 65
			and game.treasury == gold + 402, "Post-growth population band, high tax, income")
	check(court.local_morale == 80 and court.local_order == 80 and game.city_morale(2) == 80,
			"Computer recovery and local morale query")
	check(Calendar.morale_change(0, 74) == 7 and Calendar.morale_change(100, 74) == -20, "Rate sensitivity")
	check(Calendar.morale_change(2, 50, 59) == 5 and Calendar.morale_change(20, 50, 100) == 1
			and Calendar.morale_change(13, 50, 59) == 1 and Calendar.morale_change(13, 50, 60) == 2,
			"Ruler +266 only moves the rate baseline in full tens above 50")
	check(Calendar.order_change(80, 30000, 59, 1) == 8 and Calendar.order_change(29, 30000, 60, 0) == -3,
			"Security score, boundary bonus and parity")
	game.tax_rate = 10


func _appointments() -> void:
	var court := game.first_building("office", 2, 1)
	for n in 3:
		var id: int = game.inns.pool.keys()[0]
		game.inns.pool.erase(id)
		game.spawn_unit("general", 1, 2, court.position, id)
	game.opponents.advance(game, Calendar.WEEK)
	var assigned := {}
	for role in game.Office.values():
		var officer := game.appointed(role, 1)
		check(officer != null and not assigned.has(officer) and game.appointed(role) == null, "Distinct office %d" % role)
		assigned[officer] = true
	for side in range(2, 8):
		check(game.appointed(game.Office.SECURITY, side) != null and not game.research_for(side).has_officer(),
				"Single general takes first vacancy %d" % side)
	var scientist := game.appointed(game.Office.SCIENCE, 1)
	check(not game.appoint_officer(game.Office.SCIENCE, scientist), "Player cannot appoint a rival")
	game.elapsed = (Calendar.WEEK - 1) * STEP
	game.advance(STEP)
	check(scientist.combat_xp == 3 and game.appointed(game.Office.SECURITY, 7).combat_xp == 3, "Weekly experience")


func _disasters() -> void:
	game.temples.fortune = 100
	game.rival_factions[2].fortune = 100
	var draw := func(): return 0
	game.TempleDisasters.advance(game, 5 * Calendar.WEEK, draw)
	var active := game.temples.disasters
	check(active[0].is_empty() and active[3].is_empty() and active[2].has(6), "Fortune per faction")
	for item in game.research_for(1).completed_projects():
		var topic := game.research_for(1).topic_id(item)
		for index in game.TempleDisasters.RULES.size():
			if game.TempleDisasters.RULES[index][3] == topic:
				check(not active[2].has(index), "Tech excludes disaster %d" % index)
	check(not game.TempleDisasters.contribute(game, 2, 6), "No player relief payment to rival")
	active.clear()
	active[2] = {6: 1, 7: 1}
	var court := game.first_building("office", 2, 1)
	var before := court.villagers
	var home := game.residents
	game.stocks[2].amounts.grain = 100
	game.TempleDisasters.advance(game, 6 * Calendar.WEEK, draw)
	check(game.stocks[2].count("grain") == 90 and court.villagers == before - floori(before / 30.0)
			and home == game.residents and court.local_order == 54, "Local losses and settlement")
	active[2] = {6: 2}


func _research() -> void:
	var lab := game.research_for(1)
	var arch := game.first_building("arch", 2, 1)
	var workers := game.units.filter(func(u): return u.kind == "worker" and u.side == 1)
	var at := game.opponents._site(game, arch, "academy", workers)
	if not check(at.is_finite() and not lab.options().is_empty(), "Find a location and advanced project"):
		return
	var site := game.spawn_structure("academy", 1, 2, at, true)
	var plan := lab.options()[0]
	var stock := game.stocks[2]
	var gold := game.treasury
	for key in plan.cost:
		stock.amounts[key] = 2 * plan.cost[key]
	stock.amounts.gold -= 1
	var draw := func(): return 0
	game.opponents._research(game, arch, game.opponents.cities[2], draw)
	check(lab.current(site).is_empty() and not game.research.start(site, plan.family), "Reserve and ownership gates")
	stock.amounts.gold += 1
	game.opponents._research(game, arch, game.opponents.cities[2], draw)
	if not check(not lab.current(site).is_empty() and stock.count("gold") == plan.cost.gold and game.treasury == gold,
			"Reserve twice but charge once"):
		return
	game._advance_research(lab, 23 * STEP)
	var data := Snapshot.new().capture(ui)
	if not check(Snapshot.valid(data), "Save AI project, appointment and disaster"):
		return
	var invalid := data.duplicate(true)
	invalid.rival_factions[1].fortune = 101
	check(not Snapshot.valid(invalid), "Reject out-of-range fortune")
	invalid = data.duplicate(true)
	invalid.rival_factions[1].jobs[0][3] = -1
	check(not Snapshot.valid(invalid), "Reject negative progress")
	var decoded: Dictionary = bytes_to_var(var_to_bytes(data))
	if not check(Snapshot.new().restore(ui, decoded), "Restore serialized active research"):
		return
	lab = game.research_for(1)
	site = game.first_building("academy", 2, 1)
	check(lab.current(site).elapsed_ticks == 23 and lab.has_officer() and lab.officer.combat_xp == 3
			and game.rival_factions[2].fortune == 100 and game.temples.disasters[2][6] == 2, "Restore local state")
	check(lab.cancel(site) and stock.count("gold") == 2 * plan.cost.gold and game.treasury == gold, "Local refund")
	if not check(lab.start(site, plan.family), "Restart research"):
		return
	game._advance_research(lab, plan.ticks * STEP)
	check(lab.has_project(plan.family, plan.slot) and not game.research.has_project(plan.family, plan.slot)
			and not game.research_for(2).has_project(plan.family, plan.slot), "Independent completion")
	var done := Snapshot.new().capture(ui)
	check(Snapshot.valid(done) and Snapshot.new().restore(ui, done) and game.research_for(1).completed_count() == 48,
			"Restore completed project")
	lab = game.research_for(1)
	site = game.first_building("academy", 2, 1)
	for key in ["gold", "food", "iron", "wood"]:
		game.stocks[2].amounts[key] = 10000
	check(lab.start(site, lab.options()[0].family), "Research before conquest")
	game.take_city(game.first_building("office", 2, 1), 0)
	check(lab.current(site).is_empty() and not lab.has_officer() and site.side == 0 and game.treasury == gold
			and not game.temples.disasters.has(2), "Last city loss clears jobs, officers and disaster")
	check(game.units.all(func(u): return u.research == game.research_for(u.side)), "Transferred workers switch research")
	data.erase("rival_factions")
	data.temple.fortune = 50
	data.running.public_order = 77
	check(Snapshot.valid(data) and Snapshot.new().restore(ui, data) and game.research_for(1).completed_count() == 47
			and not game.research_for(1).has_officer() and game.temples.fortune == 50 and game.public_order == 77,
			"Legacy save keeps fortune and public order")


func _reload_week() -> void:
	game.auto_economy = true
	game.elapsed = (2 * Calendar.WEEK - 1) * STEP
	game.residents = 29990
	game.tax_rate = 100
	game.morale = 85
	game.public_order = 77
	var gold := game.treasury
	var data: Dictionary = bytes_to_var(var_to_bytes(Snapshot.new().capture(ui)))
	game.advance(STEP)
	var result := [game.residents, game.morale, game.public_order, game.treasury, game.random_state]
	check(game.residents == 30074 and game.treasury == gold + 400, "One growth and tax at week boundary")
	if check(Snapshot.valid(data) and Snapshot.new().restore(ui, data), "Restore on final step before tax"):
		game.advance(STEP)
		check(result == [game.residents, game.morale, game.public_order, game.treasury, game.random_state],
				"Deterministic weekly reload")
		game.advance(STEP)
		check(game.residents == 30074 and game.treasury == gold + 400, "No duplicate payout")


func _diplomacy() -> void:
	var state: Dictionary = game.opponents.cities[2]
	var soldier: RtsUnit = game.units.filter(func(u): return u.side == 1 and u.kind == "spearman")[0]
	var village: RtsStructure = game.structures.filter(func(s): return s.kind == "village")[0]
	game.set_village_owner(village, 0)
	var cell := game.maps[village.map_index].world_to_cell(village.position)
	state.scores[cell] = 1000
	check(game.diplomacy.treaty(game, 1, true), "Start alliance")
	game.opponents._campaign(game, 2, state, true)
	check(not state.scores.has(cell) and not game.opponents._siege(game, soldier, 0), "Discard allied objectives")
	game.elapsed += game.diplomacy.MONTH * STEP
	check(game.diplomacy.treaty(game, 1, false) and game.opponents._siege(game, soldier, 0),
			"Siege possible after alliance ends")


func _upgrade() -> void:
	var match_game := RtsMatch.new()
	var rivals := Opening.Opponents.new()
	match_game.config = {"skirmish": {"ai": 1, "tech": 0}}
	match_game.stocks[2] = RtsStock.new({"wood": 10000, "iron": 10000, "gold": 10000, "food": 10000})
	rivals.setup_factions(match_game, match_game.config.skirmish)
	var lab := match_game.research_for(1)
	var arch := RtsStructure.new()
	var site := RtsStructure.new()
	arch.kind = "arch"
	site.kind = "academy"
	for building in [arch, site]:
		building.map_index = 2
		building.side = 1
		building.progress = 1
		match_game.structures.append(building)
	for i in lab.REQUIRED:
		rivals._research(match_game, arch, {}, func(): return 0)
		if not check(not lab.current(site).is_empty(), "Basic AI project %d" % i):
			break
		lab.advance(lab.current(site).ticks * STEP)
	var before := match_game.stocks[2].count("gold")
	rivals._research(match_game, arch, {}, func(): return 0)
	check(lab.current(site).get("family") == lab.UPGRADE and match_game.stocks[2].count("gold") == before - 200,
			"AI prioritizes the tier upgrade")
	lab.advance(2000 * STEP)
	check(lab.level == 1 and match_game.config.skirmish.tech == 0, "Tier advances independently of lobby")
	site.free()
	arch.free()
	match_game.free()
