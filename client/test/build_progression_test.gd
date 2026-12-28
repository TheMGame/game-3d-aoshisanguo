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


func menu_keys() -> String:
	var result := ""
	for kind in listing():
		result += OS.get_keycode_string(plans.hotkeys.find_key(kind))
	return result


func shortcut(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	ui._unhandled_input(event)
	ui._refresh_text()


func preview(stage: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		ui._refresh_text()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../temp/build_order_" + stage + ".png"))


func hover(button: Button) -> void:
	var event := InputEventMouseMotion.new()
	event.position = button.get_global_rect().get_center()
	event.global_position = event.position
	root.push_input(event, true)
	lab.hint._process(0.25)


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
	check(menu_keys() == "WQHF" and plans.available == 4, "Initial command slots")
	await preview("opening")
	var initial := game.treasury
	game.treasury = 0
	check(menu_keys() == "WQHF" and plans.available == 1 and plans.unlocked_count == 4
			and plans.buttons.farm.disabled and plans.buttons.farm.tooltip_text.contains("25 金钱"),
			"Unaffordable plans keep their positions and explain the shortage")
	shortcut(KEY_F)
	check(ui.order_mode.is_empty() and ui._overlay.preview.is_empty(), "Hotkeys cannot start an unfunded building")
	game.treasury = initial
	shortcut(KEY_F)
	check(ui.order_mode == "farm" and not plans.buttons.farm.disabled, "Funds enable the plan without rebuilding the menu")
	game.treasury = 0
	ui._refresh_text()
	check(ui.order_mode.is_empty() and ui._overlay.preview.is_empty(), "Losing funds clears the placement preview")
	game.treasury = initial
	click(ui.worker_hud.page)
	await process_frame
	check(menu_keys() == "WPCQYAHKISMOTFU" and not plans.buttons.has("house_alt"), "All 15 slots in original order")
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
	# Reproduce the Langzhong state with a completed house and 74 gold.
	var house := place("house", Vector2i(90, 50))
	game.treasury = 74
	shortcut(KEY_I)
	var tip: String = plans.buttons.inn.tooltip_text
	check(menu_keys() == "WQAHOF" and ui.order_mode.is_empty() and tip.contains("势力科技达到中级")
			and tip.contains("建造费还缺 6 金钱") and not tip.contains("本城建成民居"),
			"The house is already complete, show both remaining inn blockers")
	check(tip.contains("4 项初级研究") and tip.contains("200 金") and ui.worker_hud.build_status.text.contains("研究 0/4"),
			"Explain how to reach intermediate technology and distinguish the upgrade fee")
	var notes: Array = ui.worker_hud.opening._notes
	check(notes.size() >= 2 and notes[-2].message.contains("6 金钱") and notes[-1].message.contains("翰林院"),
			"The shortcut gives the same information when the plan is hidden")
	game.treasury = before
	ui._refresh_text()
	check(not plans.buttons.inn.tooltip_text.contains("建造费还缺") and not plans.buttons.inn.visible,
			"More gold clears only the price warning")
	await process_frame
	click(plans.buttons.academy)
	check(ui.order_mode == "academy", "Unlock refreshes without reopening")
	var school := place("academy", Vector2i(51, 35))
	check(menu_keys() == "WQAHKOF", "An academy inserts the arsenal between house and workshop")
	var hall := place("barracks", Vector2i(38, 20))
	check("inn" not in listing() and plans.buttons.inn.tooltip_text.contains("势力科技达到中级")
			and not plans.buttons.inn.tooltip_text.contains("翰林院"),
			"A house and an academy at low technology still lack intermediate faction technology")
	var arsenal := place("arsenal", Vector2i(96, 20))
	select_lab(school)
	await process_frame
	check(lab.is_visible_in_tree() and lab.category == 0 and lab._tabs.size() == 5 and not lab._action.visible,
			"Open the academy on the completed-project overview and the four categories plus upgrade")
	check(lab._tabs[4].disabled and lab._demolish.visible, "Only idle academies offer demolition")
	hover(lab._tabs[4])
	check(lab.hint.visible and lab.hint._cost == {"gold": 200}, "Disabled upgrade still quotes the price")
	check(lab.hint.position.distance_to(lab._tabs[4].position + Vector2(-18, -26)) <= 2,
			"The quote is directly above the hovered upgrade control")
	click(lab._tabs[4])
	check(game.research.current(school).is_empty() and game.treasury == before, "Locked upgrade cannot start")
	click(lab._demolish)
	check(not school.destroyed and lab._action.visible and lab._back.visible, "Demolition requests confirmation first")
	click(lab._back)
	check(not school.destroyed and lab.category == 0, "Cancel demolition")
	await preview("academy_start")
	click(lab._tabs[0])
	check(lab.selected.get("family") == 0 and not lab._tabs[0].visible and lab._back.visible,
			"Production preselects the first topic and replaces the commands with confirm and back")
	click(lab._buttons[1])
	check(lab.selected.get("family") == 1 and game.research.current(school).is_empty(), "Selection alone does not spend")
	var stored_wood := game.stocks[0].count("wood")
	game.stocks[0].add("wood", 110 - stored_wood)
	ui._refresh_text()
	check(lab._buttons[0].disabled and not lab._buttons[1].disabled, "Per-topic material checks update without reopening")
	hover(lab._buttons[0])
	check(lab.hint.visible and lab.hint._caption == "斗鸡" and lab.hint._cost.wood == 180, "Locked project hover quote")
	await preview("academy_quote")
	click(lab._buttons[0])
	check(lab.selected.family == 1, "Gray project cannot replace the selection")
	game.stocks[0].add("wood", stored_wood - 110)
	ui._refresh_text()
	check(not lab._buttons[0].disabled, "New supplies restore project colors")
	click(lab._back)
	check(lab.category == 0 and game.treasury == before, "Back leaves the overview idle")
	click(lab._tabs[0])
	await preview("academy_topics")
	click(lab._action)
	check(not game.research.current(school).is_empty() and lab._stop.visible and not lab._back.visible, "Confirm starts research")
	check(school._academy_lights.visible and not lab._demolish.visible, "Work lights during research")
	game.research.advance(120 * game.STEP_SECONDS)
	await preview("academy_research")
	click(lab._stop)
	check(game.research.current(school).is_empty() and game.treasury == before and not school._academy_lights.visible, "Cancel returns funds and extinguishes lights")
	for i in 4:
		click(lab._tabs[0])
		click(lab._action)
		finish_topic(school)
		if i < 3:
			check(game.ConstructionRules.research_hint(game, "inn").contains("%d 项初级研究" % (3 - i)),
					"Only completed research reduces the remaining project count")
	check(game.research.can_upgrade() and farmers[0].carry_capacity() == 30 and farmers[0].pace() == 4, "Four research completions and worker modifiers")
	check(lab._buttons.size() == 4 and lab._tabs[4].material == null, "Completed projects and available upgrade")
	click(lab._buttons[0])
	check(lab.detail.visible and lab.detail.heading.text == "斗鸡" and lab.detail.body.text.contains("夏朝")
			and lab.category == 0 and not lab._action.visible, "Review completed research in a separate window")
	await preview("academy_detail")
	click(lab.detail.back)
	check(not lab.detail.visible and lab._buttons.size() == 4, "Closing a topic restores its overview")
	var funds := game.treasury
	game.treasury = 74
	click(lab._tabs[4])
	check(game.research.current(school).is_empty() and ui.worker_hud.opening._notes.back().message.contains("126 金钱"),
			"The 200-gold upgrade reports its own shortfall")
	game.treasury = funds
	hover(lab._tabs[4])
	await preview("academy_upgrade_cost")
	click(lab._tabs[4])
	check(game.treasury == funds - 200 and lab._stop.visible and school._academy_lights.visible, "Upgrade starts with a single click")
	game.research.advance(1430 * game.STEP_SECONDS)
	await preview("academy_upgrading")
	click(lab._stop)
	check(game.treasury == funds and game.research.level == 0 and not school._academy_lights.visible
			and lab._buttons.size() == 4 and not lab._tabs[4].disabled, "Stopping the upgrade returns all gold and keeps the projects")
	click(lab._tabs[4])
	check(game.ConstructionRules.research_hint(game, "inn").contains("正在升至中级"), "An upgrade still in progress does not unlock the inn")
	finish_topic(school)
	check(not school._academy_lights.visible and ui.worker_hud.opening._notes.back().message == "翰林院升级成功！",
			"Finish message, lights and buttons update together")
	hover(lab._tabs[4])
	check(lab.hint.visible and lab.hint._cost == {"gold": 600} and lab._tabs[4].disabled, "The second upgrade costs 600")
	await preview("academy_intermediate")
	open_menu()
	check(game.research.level == 1 and menu_keys() == "WPCQYAHKISOFU", "Intermediate level inserts six plans in table order")
	check(not plans.buttons.inn.tooltip_text.contains("研究") and not plans.buttons.inn.disabled,
			"Completed upgrade clears the research hint and enables the funded inn")
	check(plans.buttons.shipyard.disabled and plans.buttons.shipyard.tooltip_text.contains("本城不支持造船")
			and plans.unlocked_count == 13 and plans.available == 12, "Multi03 shows the disabled shipyard between Q and A")
	shortcut(KEY_Y)
	check(ui.order_mode.is_empty() and not game.worker_can_build("shipyard")
			and game.build("shipyard", 0, Vector3(40.5, 0, 25.5), farmers) == null,
			"Neither a shortcut nor a direct order bypasses the city shipyard restriction")
	var inn := place("inn", Vector2i(31, 41))
	check(menu_keys() == "WPCQYAHKISOTFU", "Inn inserts temple before farm")
	funds = game.treasury
	game.treasury = 128
	shortcut(KEY_M)
	tip = plans.buttons.market.tooltip_text
	check(not plans.buttons.market.visible and ui.order_mode.is_empty() and tip.contains("高级")
			and tip.contains("建造费还缺 172 金钱") and tip.contains("升级还差 472 金")
			and tip.contains("4 项中级研究") and tip.contains("任命科技官"),
			"Market tooltip separates the two costs and points to the officer and current tier")
	await preview("market_locked")
	game.treasury = funds
	ui._choose([] as Array[RtsUnit], false)
	ui._refresh_text()
	click(ui.worker_hud._office_labels[RtsMatch.Office.SCIENCE])
	var appointment: Control = ui.worker_hud.appointments
	check(appointment.visible and appointment.role == RtsMatch.Office.SCIENCE and not appointment.buttons.is_empty(),
			"Clicking the science office opens its roster")
	if not appointment.buttons.is_empty():
		click(appointment.buttons[0])
		click(appointment.confirm)
	check(game.research.has_officer(), "Appoint a living friendly general")
	select_lab(school)
	for i in 12:
		if game.research.can_upgrade():
			break
		click(lab._tabs[0])
		if lab.selected.is_empty():
			break
		var prior: bool = lab.selected.slot == 0
		var count := game.research.tier_count()
		click(lab._action)
		finish_topic(school)
		check(game.research.tier_count() == count + int(not prior), "Only middle-tier projects count toward advanced technology")
	check(game.research.can_upgrade(), "Four more projects of the current level")
	click(lab._tabs[4])
	finish_topic(school)
	check(not lab._tabs[4].visible, "No upgrade command at the highest tier")
	if game.research.completed_count() >= lab._columns * 2:
		click(lab._buttons.back())
		check(lab._page == 1 and lab._buttons.front().name == "previous", "Navigate completed research")
		click(lab._buttons.front())
		check(lab._page == 0, "Return to the first page")
	open_menu()
	await process_frame
	check(game.research.level == 2 and menu_keys() == "WPCQYAHKISMOTFU", "Top level inserts market before workshop")
	check(listing() == ["barracks", "spear_barracks", "bow_barracks", "warehouse", "shipyard", "academy",
			"house", "arsenal", "inn", "stable", "market", "workshop", "temple", "farm", "elite_barracks"],
			"All plans match the original slots and keys")
	await preview("complete")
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
	shortcut(KEY_M)
	check(ui.order_mode.is_empty(), "Hotkey also checks the last local prerequisite")
	select_lab(school)
	click(lab._demolish)
	click(lab._action)
	check(school.destroyed, "Confirmed demolition removes the idle academy")
	open_menu()
	check(game.first_building("academy", 0, 0) == null and "inn" in listing() and game.worker_can_build("inn"),
			"Losing the academy keeps the faction's technology and the inn plan")
	check(menu_keys() == "WQYHISOF" and not ui.worker_hud.build_status.text.contains("翰林院"),
			"An existing arsenal keeps Y listed, while losing the academy hides only K")
	game.destroy_structure(arsenal)
	var home_site := house.position
	game.destroy_structure(house)
	check(menu_keys() == "WQHSOF", "High technology and just a farm unlock stable and workshop")
	place("workshop", Vector2i(78, 22))
	check(menu_keys() == "WQAHSMOF" and game.worker_can_build("market"), "Workshop opens market without an academy")
	place("barracks", Vector2i(38, 20))
	check(menu_keys() == "WPCQAHSMOFU", "All three advanced barracks appear without an academy")
	# Some scenarios use the alternate house. It has no extra worker button.
	game.spawn_structure("house_alt", 0, 0, home_site)
	check(menu_keys() == "WPCQAHISMOFU", "Either model in class 5 opens the inn")
	place("inn", Vector2i(31, 41))
	check(menu_keys() == "WPCQAHISMOTFU" and plans.available == 13, "Temple appears while arsenal and shipyard remain locked")
	game.advance(6.2)
	await preview("without_academy")
	ui.queue_free()
	await process_frame
	print("Construction progression: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
