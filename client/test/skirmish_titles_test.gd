extends SceneTree
## Godot --headless --path client --script res://test/skirmish_titles_test.gd

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Titles := preload("res://scripts/rts/units/general_titles.gd")
const PanelScript := preload("res://ui/rts/title_panel.gd")
const Portraits := preload("res://ui/rts/officer_portraits.gd")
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
	game.skirmish.merge({"map": 2, "cities": 3, "ai": 2, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	var hero := game.units[5]
	var other := game.spawn_unit("general", 0, 0, hero.position, 173)
	game.inns.pool.erase(173)
	_test_portraits(other)
	_test_ranks(hero)
	await _test_panel(hero, other)
	_test_week(hero, other)
	_test_load()
	await _test_roster(game.units[5])
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish titles: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _test_portraits(zhang: RtsUnit) -> void:
	var used := {}
	for id in game.config.generals:
		used[Portraits.index(id)] = true
	check(game.config.generals.size() == 321 and used.size() == 157 and used.keys().all(
			func(group): return group >= 0 and group < 157), "All 321 officers use the 157 portrait groups")
	check(Portraits.index(41) == 23 and Portraits.index(173) == 125 and Portraits.index(196) == 140
			and Portraits.index(110) == Portraits.index(228), "Same class can differ, different classes can share")
	var fallback := load("res://ui/assets/inn/strategist.png")
	check(Portraits.index(-1) == -1 and Portraits.texture(-1, "strategist") == fallback,
			"Unknown general uses class art")
	var path := "res://ui/assets/officers/p125.png"
	check(Portraits.for_unit(zhang) == load(path), "Zhang Zhao uses portrait group 125")
	for group in used:
		var painting := load(Portraits.ART % group) as Texture2D
		if painting == null or painting.get_size() != Vector2(208, 330):
			check(false, "Missing or malformed group %d" % group)
			return
	check(true, "All 157 portrait files load at card resolution")


func _test_ranks(hero: RtsUnit) -> void:
	check(Titles.available(game, hero).size() == 65, "New general can be granted any unoccupied title")
	for i in 5:
		var count := Titles.available(game, hero).filter(func(t): return Titles.grade(t) == i).size()
		check(count == [9, 14, 17, 14, 11][i], "Registry size for grade %d" % i)
	check(Titles.label(45) == "积射将军" and Titles.label(46) == "城门校尉", "Title identity")
	var opponent: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side > 0).front()
	game.treasury = 500
	var seed_before := game.random_state
	check(not Titles.reward(game, game.units[6], 45, 10) and not Titles.reward(game, opponent, 45, 10),
			"Require a living general of our faction")
	opponent.military_title = 45
	check(45 in Titles.available(game, hero), "Other factions have separate titles")
	for pair in [Vector2i(65, 0), Vector2i(-2, 10), Vector2i(-1, 0), Vector2i(45, -10), Vector2i(45, 501)]:
		check(not Titles.reward(game, hero, pair.x, pair.y), "Reject invalid reward %s" % pair)
	game.paused = true
	check(not Titles.reward(game, hero, 45, 20), "Paused game")
	game.paused = false
	check(game.treasury == 500 and game.random_state == seed_before and hero.military_title == -1,
			"Rejection cannot charge, roll, or change the title")


func _test_panel(hero: RtsUnit, other: RtsUnit) -> void:
	hero.military_loyalty = 60
	var score := game.office_rating(game.Office.SECURITY, hero)
	var person_loyalty := int(hero._base_stats.loyalty)
	game.random_state = 0 # first CRT draw 38, remainder 3
	ui._choose([hero] as Array[RtsUnit], false)
	ui._refresh_text()
	for button in ui._command_row.get_children():
		if button.get_meta("caption", "") == "封赏":
			button.pressed.emit()
			break
	var panel := ui.get_node_or_null("TitlePanel") as PanelScript
	if not check(panel != null, "Open the title panel"):
		return
	check(panel._portrait.texture != null and panel._portrait.texture == Portraits.for_unit(hero),
			"Title panel shows the selected officer")
	check(panel.confirm.disabled and panel.gold.max_value == 500, "Nothing selected and budget visible")
	panel.tabs[3].pressed.emit()
	panel.choices[5].pressed.emit()
	check(panel.choices[5].text == "积射将军" and panel.choices[5].button_pressed, "Select title 45")
	panel.gold.value = 20
	check(not panel.confirm.disabled and "84～88" in panel._preview.text, "Preview includes reward and random range")
	panel.confirm.pressed.emit()
	await process_frame
	check(hero.military_title == 45 and hero.data.loyalty == 87 and game.treasury == 480,
			"Confirmation grants title, pays twenty and consumes exactly one CRT sample")
	hero.refresh_research()
	check(hero.data.loyalty == 87 and hero._base_stats.loyalty == person_loyalty
			and game.office_rating(game.Office.SECURITY, hero) > score, "Loyalty affects office rating and survives refresh")
	check(not Titles.reward(game, other, 45, 0) and not Titles.reward(game, hero, 46, 0)
			and not Titles.reward(game, hero, 55, 0), "No duplicates, lateral transfer or demotion")
	game.random_state = 0
	check(Titles.reward(game, hero, -1, 10) and hero.military_title == 45 and hero.data.loyalty == 92
			and game.treasury == 470, "Gold alone preserves the incumbent title")
	hero.military_loyalty = 10
	check(Titles.reward(game, hero, 39, 0) and hero.data.loyalty == 100, "Promotion uses previous index 45")
	var seed_before := game.random_state
	check(Titles.reward(game, hero, 3, 0) and seed_before == game.random_state
			and Titles.available(game, hero).is_empty(), "No draw at 100 and no promotion past top grade")
	check(Titles.reward(game, other, 45, 0), "Promotion released the old title")
	other.alive = false
	check(not Titles.reward(game, other, 23, 0), "A dead general cannot receive rewards")
	other.alive = true


func _test_week(hero: RtsUnit, other: RtsUnit) -> void:
	other.military_loyalty = 60
	check(game.appoint_officer(game.Office.SCIENCE, other), "A titled general may also hold a post")
	game.elapsed = (game.InnRecruitment.PERIOD - 2) * game.STEP_SECONDS
	game.advance(game.STEP_SECONDS)
	check(other.data.loyalty == 60, "No early loyalty change")
	game.advance(game.STEP_SECONDS)
	check(other.data.loyalty == 61 and other.combat_xp == 3 and hero.combat_xp == 0,
			"Posts award XP and titles adjust loyalty independently at weekly rollover")
	other.restore_combat(3, 0)
	Titles.weekly(game)
	check(other.data.loyalty == 61, "Title grade 3 matches level 3")
	other.restore_combat(5, 0)
	Titles.weekly(game)
	check(other.data.loyalty == 60, "Same grade falls short at level 5")
	other.military_loyalty = 10
	Titles.weekly(game)
	check(other.data.loyalty == 10 and hero.data.loyalty == 100, "Loyalty bounds")
	hero.military_title = -1
	hero.military_loyalty = 60
	Titles.weekly(game)
	check(hero.data.loyalty == 59, "Untitled generals lose one point")
	hero.military_title = 3


func _test_load() -> void:
	var state := Snapshot.new().capture(ui)
	if not check(Snapshot.valid(state) and state.units[5].get("military_title") == 3, "Save current title"):
		return
	state.units[5].military_title = 65
	check(not Snapshot.valid(state), "Reject invalid title ID")
	state.units[5].military_title = 3
	state.units[5].military_loyalty = 101
	check(not Snapshot.valid(state), "Reject invalid loyalty")
	state.units[5].military_loyalty = 59
	if not check(Snapshot.new().restore(ui, state), "Load titles and loyalty"):
		return
	check(game.units[5].military_title == 3 and game.units[5].data.loyalty == 59, "Restore the active score")
	state.units[5].erase("military_title")
	state.units[5].erase("military_loyalty")
	check(Snapshot.new().restore(ui, state) and game.units[5].military_title == -1
			and game.units[5].data.loyalty == game.units[5]._base_stats.loyalty, "Legacy saves use starting loyalty")


func _test_roster(hero: RtsUnit) -> void:
	var soldiers: Array[RtsUnit] = []
	for i in 23:
		soldiers.append(game.spawn_unit("spearman", 0, 0, hero.position))
	for i in [0, 12]:
		var group: Array[RtsUnit] = [hero]
		group.append_array(soldiers.slice(i, i + 12))
		ui._choose(group, false)
		ui._link_troops(hero, true)
	check(soldiers.filter(func(u): return u.commander == hero).size() == 22,
			"Roster counts the general and previously linked members")
	var full: Array[RtsUnit] = [hero]
	full.append_array(soldiers.slice(0, 22))
	ui._choose(full, false)
	ui._refresh_text()
	await process_frame
	await process_frame
	var panel: Control = ui.worker_hud.opening
	check(panel._hotspots.size() == 23 and panel._hotspots.all(
			func(box): return panel._grid.get_rect().encloses(box)), "Full team has 23 visible, clickable portraits")
	ui._choose([hero, soldiers[0]] as Array[RtsUnit], false)
	ui._link_troops(hero, false)
	ui._choose([hero, soldiers[22]] as Array[RtsUnit], false)
	ui._link_troops(hero, true)
	check(soldiers[0].commander == null and soldiers[22].commander == hero, "Reassign a freed slot")
