extends SceneTree
## Exercise the same worker, academy and technology commands as the skirmish HUD.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
var game: Opening
var ui: Control
var failures := 0
var checks := 0
var plans: GridContainer
var lab: Control
var farmers: Array[RtsUnit]


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func click(button: Control) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)
	ui._refresh_text()


func open_menu() -> void:
	ui._choose(farmers, false)
	ui._open_build_menu()
	ui._refresh_text()


func listing() -> Array:
	ui._refresh_text()
	return plans.get_children().filter(func(b): return b.visible).map(func(b): return String(b.name))


func place(kind: String, near: Vector2i) -> RtsStructure:
	var region := game.maps[0]
	for r in 40:
		for z in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(z)) != r:
					continue
				var at := region.cell_center(near + Vector2i(x, z))
				if game.site_available(kind, 0, at):
					return game.spawn_structure(kind, 0, 0, at)
	push_error("No site for " + kind)
	return null


func select_lab(building: RtsStructure) -> void:
	ui._choose([] as Array[RtsUnit], false)
	ui.selected_building = building
	game.center_camera(building.position)
	ui._refresh_text()


func finish_topic(building: RtsStructure) -> void:
	var task := game.research.current(building)
	check(not task.is_empty(), "Research started via HUD")
	if task.is_empty():
		return
	game.advance(task.ticks * game.STEP_SECONDS)
	ui._refresh_text()
	check(game.research.current(building).is_empty(), "Research settled on the game clock")


func _run() -> void:
	root.size = Vector2i(1200, 900)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate()
	setup.preferences = "user://build-tree-tests.cfg"
	root.add_child(setup)
	setup.lobby.select_map(2)
	setup.lobby.options.merge({"ai": 0, "cities": 4, "city": 2, "tech": 0, "color": 0, "fog": false}, true)
	ui = setup.configured_match()
	setup.queue_free()
	await process_frame
	root.add_child(ui)
	current_scene = ui
	game = ui.source
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui.hand.hide()
	plans = ui.worker_hud.plans
	lab = ui.worker_hud.opening.academy
	farmers = game.units.slice(0, 1)
	game.treasury = 5000
	game.stocks[0].add("wood", 6000)
	game.stocks[0].add("iron", 6000)
	open_menu()
	await process_frame
	check(listing() == ["barracks", "warehouse", "house", "farm"], "High population does not grant technology")
	click(ui.worker_hud.page)
	await process_frame
	check(listing().size() == 15 and not plans.buttons.has("house_alt"), "15 distinct plans")
	check(plans.buttons.market.tooltip_text.contains("作坊") and plans.buttons.market.tooltip_text.contains("高级"), "Missing requirements in tooltip")
	click(plans.buttons.market)
	check(ui.order_mode == "" and ui._overlay.preview == "", "Locked plan cannot be placed via all plans")
	open_menu()
	check(listing().size() == 15, "Keep selected list between visits")
	click(ui.worker_hud.page)
	var before := game.treasury
	check(game.build("academy", 0, Vector3(45.5, 0, 35.5), farmers) == null and before == game.treasury, "Direct call cannot bypass prerequisite")
	var farm := place("farm", Vector2i(75, 38))
	farm.progress = 0.9
	check(listing().size() == 4, "Unfinished farm does not count")
	farm.progress = 1.0
	check(listing() == ["barracks", "warehouse", "house", "workshop", "farm"], "Farm unlocks workshop at 03:48")
	var mill := place("workshop", Vector2i(78, 22))
	check(listing() == ["barracks", "warehouse", "academy", "house", "workshop", "farm"], "Workshop unlocks academy")
	await process_frame
	click(plans.buttons.academy)
	check(ui.order_mode == "academy", "Unlock refreshes without reopening")
	var school := place("academy", Vector2i(51, 35))
	check(listing().size() == 7 and "arsenal" in listing(), "Seventh plan is the arsenal")
	var hall := place("barracks", Vector2i(38, 20))
	place("house", Vector2i(90, 50))
	place("arsenal", Vector2i(96, 20))
	select_lab(school)
	await process_frame
	check(lab.is_visible_in_tree() and lab.selected.get("family") == 0, "Production research available")
	click(lab._action)
	check(not game.research.current(school).is_empty(), "Confirm starts research")
	click(lab._action)
	check(game.research.current(school).is_empty() and game.treasury == before, "Cancel returns funds")
	for i in 4:
		click(lab._action)
		finish_topic(school)
	check(game.research.can_upgrade() and farmers[0].carry_capacity() == 30 and farmers[0].pace() == 4, "Four research completions and worker modifiers")
	click(lab._tabs[4])
	check(lab.selected.get("family") == -1 and lab._action.visible, "Upgrade tab")
	click(lab._action)
	finish_topic(school)
	open_menu()
	check(game.research.level == 1 and listing().size() == 13 and "market" not in listing(), "Intermediate level unlocks six plans")
	var inn := place("inn", Vector2i(31, 41))
	check("temple" in listing(), "Inn unlocks temple")
	select_lab(school)
	click(lab._tabs[5])
	check(lab.category == 6 and not lab._buttons.is_empty(), "Choose technology officer")
	if not lab._buttons.is_empty():
		click(lab._buttons[0])
	check(game.research.has_officer(), "Appoint a living friendly general")
	for i in 12:
		if game.research.can_upgrade() or lab.selected.is_empty():
			break
		click(lab._action)
		finish_topic(school)
	check(game.research.can_upgrade(), "Four more projects of the current level")
	click(lab._tabs[4])
	click(lab._action)
	finish_topic(school)
	open_menu()
	await process_frame
	check(game.research.level == 2 and listing().size() == 15, "Top level unlocks the market")
	check(plans.get_global_rect().end.x <= ui.worker_hud.build_info.get_global_rect().position.x and
			plans.get_global_rect().end.y <= root.size.y, "4:3 single worker fits all plans")
	click(plans.buttons.market)
	check(ui._overlay.preview == "market", "Market is usable")
	game.destroy_structure(hall)
	check(listing().size() == 12 and "bow_barracks" not in listing(), "Losing last barracks locks its dependents")
	game.destroy_structure(inn)
	check("temple" not in listing(), "Losing inn locks temple")
	game.destroy_structure(mill)
	check("market" not in listing() and "academy" not in listing(), "Losing workshop locks market and academy")
	check(ui.order_mode.is_empty() and ui._overlay.preview.is_empty(), "Clear stale placement ghost if a prerequisite falls")
	var shortcut := InputEventKey.new()
	shortcut.physical_keycode = KEY_M
	shortcut.pressed = true
	ui._unhandled_input(shortcut)
	check(ui.order_mode.is_empty(), "Hotkey also checks the last local prerequisite")
	ui.queue_free()
	await process_frame
	print("Construction progression: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
