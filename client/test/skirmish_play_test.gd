extends SceneTree
## The filmed four-city Langzhong opening, using real 3D scene nodes and the actual order queue.
const Setup := preload("res://ui/rts/game_setup.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
var ui: Control
var game: Opening
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		push_error(label)
		failures += 1


func click(item: Control) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = item.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func _pick(site: RtsStructure) -> void:
	ui._choose([] as Array[RtsUnit], false)
	ui.selected_building = site
	ui._refresh_text()


func _run() -> void:
	root.size = Vector2i(1200, 900)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate() as Setup
	setup.preferences = "user://skirmish-play-tests.cfg"
	root.add_child(setup)
	setup.lobby.select_map(2)
	setup.lobby._select_terrain("--terrain-3d" in OS.get_cmdline_user_args())
	setup.lobby.options.merge({"ai": 3, "cities": 4, "color": 5, "portrait": 2}, true)
	ui = setup.configured_match()
	setup.queue_free()
	await process_frame
	root.add_child(ui)
	current_scene = ui
	game = ui.source
	game.set_physics_process(false)
	var hud: Control = ui.worker_hud
	var troops := game.units.slice(5, 9)
	check(game.residents == 5000 and game.config.maps[0].label == "阆中" and troops[0].data.label == "皇甫嵩", "Recorded start")
	check(game.worker_count() == 5 and game.treasury == 150 and hud.commander.visible, "Initial state")
	_pick(game.home)
	check(hud.visible and not ui._bottom_strip.visible and ui._command_row.get_parent() == hud.bar, "Same command strip for the court")
	await process_frame
	click(ui._command_row.get_child(0))
	ui._refresh_text()
	check(hud.opening._tax.visible, "Tax editor")
	hud.opening._tax.value = 15
	ui._command_row.get_child(0).pressed.emit()
	check(game.tax_rate == 15, "Commit tax from the icon palette")
	var arch := game.first_building("arch", 0, 0)
	_pick(arch)
	await process_frame
	for i in 10:
		click(ui._command_row.get_child(0))
		ui._refresh_text()
		await process_frame
	check(arch.queue.size() == 10 and hud.opening._queue[9].visible, "Arch shows two rows of five recruits")
	click(hud.opening._queue[8])
	check(arch.queue.size() == 9, "Click queue card to remove last recruit")
	game.step_recruit(arch)
	check(game.stocks[0].count("grain") == 80 and game.stocks[0].count("wood") == 80, "Payment when training starts")
	for i in 1000:
		game.step_recruit(arch)
	check(game.worker_count() == 8 and arch.queue.size() == 6, "Full population pauses recruitment")
	check(game._recruit_warning == "民夫名额已满（8/8）。", "The full worker queue reports the population cap")
	hud._toggle_stock()
	ui._refresh_text()
	check(hud.opening._stock.visible, "Six resource drawer")
	ui._choose(game.units.slice(0, 1), false)
	ui._refresh_text()
	check(hud.opening.visible and not hud.portraits.visible and hud.commands.visible, "Single worker portrait and commands")
	ui._open_build_menu()
	ui._refresh_text()
	check(hud.plans.position.x == 260 and hud.plans.buttons.house.visible, "Single worker keeps portrait beside plans")
	ui._close_build_menu()
	ui._choose(troops, false)
	ui._refresh_text()
	check(ui._command_row.get_children().all(func(b): return b.text.is_empty() and b.icon != null), "Troop icons")
	ui._link_troops(troops[0], true)
	check(troops[1].commander == troops[0], "Attach soldiers to commander")
	ui._group(1, true)
	ui._switch(1)
	ui._refresh_text()
	check(ui.selected_units == troops and hud.stats.map.text == "争雄岁月" and not hud.opening._stock.visible, "Field keeps selection and hides city resources")
	var villages := game.structures.filter(func(b): return b.kind == "village")
	check(villages.size() == 7 and villages.all(func(b): return b.side == -1), "Neutral villages from the exterior map")
	var village: RtsStructure = villages[0]
	for unit in troops:
		check(game.command(unit, RtsOrder.new(RtsOrder.Kind.CAPTURE, 1, village.position, village)), "Travel to a village")
	for i in 340:
		game.advance(0.2)
		if village.side == 0:
			break
	check(village.side == 0 and village.visible and troops.all(func(u): return u.map_index == 1), "Walk through gate and occupy village")
	ui._refresh_text()
	click(hud.treasury_button)
	check(hud.ledger.visible and hud.ledger.entries.size() == 2, "Tax ledger includes occupied village")
	var gold := game.treasury
	var income: int = hud.ledger.entries[0].amount + hud.ledger.entries[1].amount
	game._tax_time = 50.0
	game._growth_time = 0.0
	game._tick_city(0)
	check(game.treasury == gold + income, "Ledger and actual payout agree")
	hud.ledger.hide()
	for i in 490:
		game.advance(0.2)
	check(game.units.any(func(u): return u.side > 0 and u.map_index == 1), "Computer players leave their cities")
	check(villages.any(func(v): return v.side > 0), "Computer players can claim villages")
	ui.queue_free()
	await process_frame
	print("Skirmish play: %d/%d checks passed" % [checks - failures, checks])
	quit(0 if failures == 0 else 1)
