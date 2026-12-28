extends SceneTree
## Godot --headless --path client --script res://test/inn_recruitment_test.gd
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Inn := Opening.InnRecruitment
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
var ui: Control
var game: Opening
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _site(kind: String, near: Vector2i, builders: Array[RtsUnit] = []) -> RtsStructure:
	var map := game.maps[0]
	for r in 50:
		for z in range(-r, r + 1):
			for x in range(-r, r + 1):
				if maxi(absi(x), absi(z)) != r:
					continue
				var point := map.cell_center(near + Vector2i(x, z))
				if not game.site_available(kind, 0, point):
					continue
				if builders.is_empty():
					return game.spawn_structure(kind, 0, 0, point)
				var site := game.build(kind, 0, point, builders)
				if site != null:
					return site
	return null


func _click(button: Control) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)
	ui._refresh_text()


func _hotkey(code: Key) -> void:
	var shortcut := InputEventKey.new()
	shortcut.physical_keycode = code
	shortcut.pressed = true
	ui._unhandled_input(shortcut)
	ui._refresh_text()


func _run() -> void:
	root.size = Vector2i(1600 if "--wide" in OS.get_cmdline_user_args() else 1200, 900)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"ai": 0, "tech": 1, "fog": false, "terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	_freeze()
	await process_frame
	await _play()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Inn recruitment: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _freeze() -> void:
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui.hand.hide()


func _play() -> void:
	var opening := game.units[5]
	var generals: Dictionary = game.config.generals
	check(game.inns.pool.size() == 22 and not game.inns.pool.has(opening.get_meta("person_id")), "Neutral opening pool")
	check(Inn.fee(generals[65], 85) == 769 and Inn.fee(generals[41], 85) == 748
			and Inn.fee(generals[66], 100) == 794, "Price from personal abilities and city morale")
	check(Inn.fee(generals[221], 95) == 617 and Inn.fee(generals[203], 95) == 679,
			"Jiangling reference prices for Xin Ping and Fei Guan")
	var veteran: Dictionary = generals[65].duplicate()
	veteran.level = 9
	check(Inn.fee(veteran, 85) == 5000, "High-level price cap")
	var center := game.maps[0].world_to_cell(game.home.position)
	var builders := game.units.slice(0, 1)
	ui._choose(builders, false)
	_hotkey(KEY_Z)
	var plan: Button = ui.worker_hud.plans.buttons.inn
	check(not plan.visible and plan.tooltip_text.contains("民居") and not plan.tooltip_text.contains("翰林院"),
			"At intermediate technology the only missing prerequisite is a completed house")
	var house := _site("house", center + Vector2i(14, 0))
	if not check(house != null, "Locate house site"):
		return
	house.progress = 0.9
	_hotkey(KEY_I)
	check(not game.worker_can_build("inn") and ui.order_mode.is_empty(), "Construction in progress does not count")
	house.progress = 1.0
	_hotkey(KEY_I)
	check(game.first_building("academy", 0, 0) == null and plan.visible and ui.order_mode == "inn"
			and ui._overlay.preview == "inn", "Z, I selects an inn without an academy at intermediate tech")
	var gold_before_build := game.treasury
	var a := _site("inn", center + Vector2i(-12, 11), builders)
	check(a != null and not a.is_complete() and game.treasury == gold_before_build - int(a.data.cost.gold)
			and not builders[0].orders.is_empty() and builders[0].orders.front().target == a,
			"Pay for the inn and start construction without an academy")
	ui._close_build_menu()
	var b := _site("inn", center + Vector2i(4, 14))
	if not check(a != null and b != null, "Locate both city sites"):
		return
	game.inns.refresh(func(): return 0)
	check(a.inn_guests.is_empty() and not game.inns.recruit(a, 255) and b.inn_guests.size() == 3, "Only completed inns admit guests")
	game.inns.refresh(func(): return 1)
	check(b.inn_guests.is_empty() and not b._inn_lights.visible, "No visits extinguish the lamps")
	game.economy.work_hp[a] = a.data.hp
	game._tick_structures(game.STEP_SECONDS, true)
	game.economy.work_hp.clear()
	check(a.is_complete() and a.rally.is_finite() and a.rally == a.default_rally and a.inn_guests.is_empty(),
			"Construction sets a rally point without rerolling the pool")
	ui._switch(1)
	_hotkey(KEY_I)
	var panel: Control = ui.worker_hud.opening.inn
	check(ui.selected_building == a and game.active_map == 0 and panel.is_visible_in_tree() and not panel._confirm.visible,
			"I returns from the field to a friendly inn")
	game.advance((Inn.PERIOD - 1) * game.STEP_SECONDS)
	game.paused = true
	game.advance(1.0)
	check(game.inns.seconds_left() == 1 and a.inn_guests.is_empty(), "Pause just before the first refresh")
	game.paused = false
	game.advance(game.STEP_SECONDS)
	ui._refresh_text()
	if not check(a.inn_guests == [310, 62] and b.inn_guests == [231, 60, 126],
			"Seed 1 visits in pool order, at most three guests, no duplicate placements"):
		return
	check(a._inn_lights.visible and b._inn_lights.visible and panel.selected == 310 and panel._confirm.visible,
			"Select the first guest by default, as in the Jiangling save")
	check(a._inn_lights.get_child_count() == 6 and b._inn_lights.get_child_count() == 6,
			"Two strands of three small lights mark each available inn")
	_hotkey(KEY_I)
	await process_frame
	check(ui.selected_building == b and panel._cards[2].is_visible_in_tree(), "I cycles through inns")
	var person := b.inn_guests[1]
	var price := Inn.fee(generals[person], game.morale)
	game.treasury = 1200
	_click(panel._cards[1])
	if "--preview" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/inn_recruitment.png")
	game.treasury = price - 1
	ui._refresh_text()
	_click(panel._confirm)
	check(panel.selected == person and not panel._confirm.disabled and panel._confirm.text.contains("还差")
			and game.treasury == price - 1 and b.inn_guests.size() == 3, "Insufficient gold preserves slot and guests")
	game.treasury = price
	game.paused = true
	check(not game.inns.recruit(b, person), "Pause blocks recruitment")
	game.paused = false
	check(not game.inns.recruit(a, person) and game.treasury == price, "Cannot recruit a different inn's guest")
	var rally := game.units[1].position
	ui._context(Vector2.ZERO, rally, 0, false)
	check(b.rally == rally, "Right click sets the inn rally")
	game.advance(6.2)
	ui._refresh_text()
	var before := game.units.size()
	check(ui._command_row.get_child_count() == 2, "Rally and recruit commands available")
	_click(ui._command_row.get_child(1))
	if not check(game.units.size() == before + 1 and game.treasury == 0 and b.inn_hired and not a.inn_hired,
			"Confirm with exact gold charges once and consumes only this inn's quota"):
		return
	var recruit := game.units.back() as RtsUnit
	var greeting: Control = ui.worker_hud.greeting
	check(greeting.is_visible_in_tree() and greeting.speaker == "李丰" and greeting.line in greeting.LINES
			and ui._command_row.get_child_count() == 1, "Joining greeting and removal of the spent recruit action")
	if "--preview" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/inn_joined.png")
	check(recruit.data.label == "李丰" and recruit.data.model == "warrior" and recruit._model.skeleton != null
			and recruit.health == 500 and recruit.research == game.research and opening.data.label == "骆统",
			"Recruit keeps his class, appearance and abilities without replacing the starter")
	check(not recruit.orders.is_empty() and recruit.orders[0].point == rally and game.maps[0].is_open(
			game.maps[0].world_to_cell(recruit.position)), "Open spawn tile and march to rally")
	check(not b._inn_lights.visible and a._inn_lights.visible and b.inn_guests == [231, 126] and not panel._confirm.visible,
			"Remove just the chosen guest, extinguish only the spent inn")
	game.treasury = 50000
	check(not game.inns.recruit(b, 231) and game.treasury == 50000, "Reject second hire")
	if not await _save_and_resume():
		return
	a = game.first_building("inn", 0, 0)
	b = ui.selected_building
	recruit = game.units.back()
	check(a._inn_lights.visible and a.inn_guests == [310, 62] and b.inn_hired and b.inn_guests == [231, 126]
			and b.rally == rally and not game.inns.pool.has(person), "Restore quota, pool, guests, lights and rally")
	check(recruit.data.label == "李丰" and recruit.data.model == "warrior" and recruit.get_meta("person_id") == person
			and game.units[5].data.label == "骆统" and game.treasury == 50000, "Restore different generals without another payment")
	# The rally point chosen above is occupied by a stationary worker. Keep
	# the original order across the save, then occupy the adjacent free slot.
	check(not recruit.orders.is_empty() and recruit.orders[0].point == rally, "Restore the exact rally destination")
	game.advance(game.STEP_SECONDS)
	var arrival := recruit.move_slot
	var diff := (arrival - game.maps[0].world_to_cell(rally)).abs()
	check(maxi(diff.x, diff.y) == 1 and game.maps[0].is_open(arrival), "Reserve a free neighboring tile")
	game.advance(20.0)
	check(recruit.position.is_equal_approx(game.maps[0].cell_center(arrival)) and recruit.orders.is_empty()
			and game.units[1].position.is_equal_approx(rally), "Restored general rallies without displacing the worker")
	check(game.inns.recruit(a, 62), "Second inn's quota remains available")
	ui._choose([] as Array[RtsUnit], false)
	ui._refresh_text()
	check(ui.worker_hud._commander_counts[2].text == "3", "Commander page counts new generals")
	var hud: Control = ui.worker_hud
	var appointments: Control = hud.appointments
	check(hud.appoint_button.is_visible_in_tree() and hud.lord_commands.get_child(3) == hud.appoint_button
			and hud.lord_commands.get_child(7).tooltip_text == "帮助", "Ruler's appointment and help commands")
	_click(hud.appoint_button)
	check(appointments.visible and appointments.role == RtsMatch.Office.SECURITY
			and not appointments.next_page.visible and not appointments.previous_page.visible,
			"Start on security without page controls for a short roster")
	_click(appointments.tabs[RtsMatch.Office.SCIENCE])
	_click(appointments.buttons[1])
	game.combat._hit(recruit, 10000)
	ui._refresh_text()
	check(ui.worker_hud._commander_counts[2].text == "2", "Commander page excludes fallen generals")
	check(appointments.confirm.disabled and not appointments.buttons[2].visible, "Fallen candidate clears the selection")
	_click(appointments.cancel)
	check(hud.appoint_button.is_visible_in_tree() and not game.research.has_officer(), "Cancel leaves the post vacant")
	check(not recruit.alive and game.inns.pool[person] == 8, "Fallen general starts the return delay")
	for i in 7:
		game.inns.refresh(func(): return 0)
		check(person not in a.inn_guests and person not in b.inn_guests, "No early return %d" % (i + 1))
	game.inns.refresh(func(): return 0)
	check(game.inns.pool[person] == 0 and not a.inn_hired and not b.inn_hired, "Available again after eight periods")
	for i in 7:
		game.inns.refresh(func(): return 0)
		check(game.inns.recruit(a, a.inn_guests[0]), "Recruit through successive independent visits")
	_site("farm", center + Vector2i(20, 8))
	_site("workshop", center + Vector2i(-15, 5))
	var lab := _site("academy", center + Vector2i(14, 18))
	ui._choose([] as Array[RtsUnit], false)
	ui._refresh_text()
	_click(hud.appoint_button)
	if not check(appointments.next_page.is_visible_in_tree() and appointments.previous_page.disabled,
			"Nine living generals require a second page"):
		return
	_click(appointments.next_page)
	check(appointments.next_page.disabled and appointments.buttons[0].text == game.units.back().data.label
			and not appointments.buttons[1].visible, "Last page only shows the last recruit")
	_click(appointments.buttons[0])
	ui.selected_building = lab
	ui._refresh_text()
	check(not appointments.visible and not game.research.has_officer(), "Changing selection exits without assigning")
	ui._choose([] as Array[RtsUnit], false)
	ui._refresh_text()
	_click(hud.appoint_button)
	check(appointments.role == RtsMatch.Office.SCIENCE and appointments.previous_page.disabled and appointments.confirm.disabled,
			"Reopen the selected office at page one with no pending choice")
	_click(appointments.next_page)
	_click(appointments.buttons[0])
	check(not game.research.has_officer(), "Selecting a candidate awaits confirmation")
	_click(appointments.confirm)
	check(game.research.officer == game.units.back() and hud.appoint_button.is_visible_in_tree(),
			"Confirm appoints the newest general from page two and returns to the ruler")
	_click(hud._office_icons[RtsMatch.Office.SECURITY])
	_click(appointments.buttons[0])
	_click(appointments.confirm)
	var incumbent := game.appointed(RtsMatch.Office.SECURITY)
	check(incumbent != null and incumbent != game.research.officer and game.research.has_officer(),
			"Different generals can serve at the same time")
	_click(hud._office_labels[RtsMatch.Office.SECURITY])
	_click(appointments.next_page)
	_click(appointments.buttons[0])
	_click(appointments.confirm)
	check(game.appointed(RtsMatch.Office.SECURITY) == game.units.back() and not game.research.has_officer(),
			"Transferring the science officer replaces the incumbent and clears science")
	game.inns.refresh(func(): return 0)
	var former := a.inn_guests[0]
	game.destroy_structure(a)
	check(not a._inn_lights.visible and not game.inns.recruit(a, former) and game.inns.pool.has(former),
			"Destroyed inn releases visitors and rejects stale orders")
	var rolls := [0]
	game.inns.refresh(func(): return 1 if rolls.is_empty() else rolls.pop_back())
	_hotkey(KEY_I)
	check(ui.selected_building == b and b.inn_guests.size() == 1 and ui.worker_hud.opening.inn.selected == b.inn_guests[0],
			"One guest is preselected, recruitment still needs confirmation")
	var guest := b.inn_guests[0]
	game.inns.refresh(func(): return 1)
	ui._refresh_text()
	check(not game.inns.recruit(b, guest) and not ui.worker_hud.opening.inn._confirm.visible,
			"Departed guest cannot be hired with a stale command")


func _save_and_resume() -> bool:
	var store := Store.new()
	store.directory = "user://inn_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var state := Snapshot.new().capture(ui)
	state.structures.back().inn_guests.append(310)
	check(not Snapshot.valid(state), "Duplicate visitor in another inn invalidates a save")
	var saved := store.write(ui, "客栈")
	if not check(not saved.is_empty(), "Save the match " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load into a fresh scene " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	return true
