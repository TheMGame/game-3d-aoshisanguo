extends SceneTree
## Multi03. Exercise the live buttons and world clicks, then drive the recovered
## PROD-R001..003 queue through several more deliveries than it has cards.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
var game: Opening
var ui: Control
var arch: RtsStructure
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1


func click(screen: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = screen
		event.global_position = screen
		event.button_index = button
		event.pressed = down
		root.push_input(event, true)


func action(index: int, button := MOUSE_BUTTON_LEFT) -> void:
	click(ui._command_row.get_child(index).get_global_rect().get_center(), button)
	ui._refresh_text()
	await process_frame


func world_click(point: Vector3, button := MOUSE_BUTTON_RIGHT) -> void:
	game.center_camera(point)
	await process_frame
	click(game.camera().unproject_position(point), button)
	await process_frame


func work_click(item: Node3D, button := MOUSE_BUTTON_RIGHT) -> void:
	var point := item.position + Vector3.UP
	game.center_camera(point)
	await process_frame
	var screen := game.camera().unproject_position(point)
	var hand: Control = ui.hand
	hand.scan(screen, 0.0)
	check(hand.target == item and hand.icon() == hand.REACH, "Open hand over " + item.name)
	hand.scan(screen, hand.CYCLE * 0.6)
	check(hand.icon() == hand.GRIP, "Grasp work target while hovering")
	hand.scan(screen, hand.CYCLE * 0.5)
	click(screen, button)
	hand.scan(screen, 0.02)
	check(hand.icon() == hand.GRIP, "Click grips once even when the active selection changes")
	hand.scan(screen, hand.CYCLE * 0.5)
	check(hand.icon() == hand.REACH, "Open hand after click")
	hand.scan(screen, hand.CYCLE * 0.5)
	await process_frame


func site(kind: String, center: Vector2i) -> RtsStructure:
	for radius in 20:
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var point := game.maps[0].cell_center(center + Vector2i(x, y))
				if game.site_available(kind, 0, point):
					return game.spawn_structure(kind, 0, 0, point)
	return null


func dispatch() -> RtsUnit:
	var count := game.worker_count()
	for tick in 252:
		game.step_recruit(arch)
	check(game.worker_count() == count + 1 and arch.queue.size() == 10 and not arch.queue[0].started,
			"One paid delivery leaves ten unpaid cards")
	return game.units.back()


func _run() -> void:
	root.size = Vector2i(1200, 900)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate()
	setup.preferences = "user://arch-recruit-tests.cfg"
	root.add_child(setup)
	setup.lobby.select_map(2)
	setup.lobby.options.merge({"cities": 4, "ai": 0}, true)
	ui = setup.configured_match()
	setup.queue_free()
	await process_frame
	root.add_child(ui)
	current_scene = ui
	game = ui.source
	game.set_physics_process(false)
	# Drive the in-game pointer directly even in a headless viewport.
	ui.hand.set_process(false)
	arch = game.first_building("arch", 0, 0)
	var city := game.maps[0]
	var stock := game.stocks[0]
	var cards: Array = ui.worker_hud.opening._queue
	ui._choose([] as Array[RtsUnit], false)
	ui.selected_building = arch
	ui._refresh_text()
	await process_frame
	check(arch.rally == arch.default_rally and arch.rally.is_finite() and city.is_open(city.world_to_cell(arch.rally)),
			"Default flag on an open tile")
	for i in 10:
		await action(0)
	check(arch.queue.size() == 10 and not arch.repeat_recruit and cards[9].visible, "Ten regular requests")
	await action(0)
	check(arch.repeat_recruit and cards.all(func(c): return c.material.get_shader_parameter("looping")),
			"Eleventh click marks every card for looping")
	if not arch.repeat_recruit:
		quit(1)
		return
	for tick in 126:
		game.step_recruit(arch)
	await action(0, MOUSE_BUTTON_RIGHT)
	check(not arch.repeat_recruit and arch.queue[0].progress == 125 and arch.queue.size() == 10,
			"Right click stops looping without cancelling or resetting the queue")
	await action(0, MOUSE_BUTTON_RIGHT)
	check(arch.repeat_recruit and arch.queue[0].progress == 125 and stock.count("wood") == 80,
			"Resume without paying twice")
	click(cards[8].get_global_rect().get_center())
	check(not arch.repeat_recruit and arch.queue.size() == 9 and stock.count("grain") == 80, "Remove only the unpaid tail")
	click(cards[0].get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
	check(arch.queue.is_empty() and stock.count("wood") == 100 and stock.count("grain") == 100, "Cancel all refunds the head once")
	ui._refresh_text()
	await process_frame
	await action(0, MOUSE_BUTTON_RIGHT)
	stock.amounts.grain = 0
	for tick in 252:
		game.step_recruit(arch)
	check(arch.repeat_recruit and not arch.queue[0].started and stock.count("wood") == 100, "Wait for grain without charging wood")
	stock.amounts.grain = 100
	for tick in 240:
		game.advance(0.1)
	check(game.worker_count() == 8 and stock.count("grain") == 40 and stock.count("wood") == 40
			and arch.queue.size() == 10 and not arch.queue[0].started, "Population cap pauses repeat after three paid workers")
	for tick in 400:
		if game.units.slice(-3).all(func(u): return u.orders.is_empty()):
			break
		game.advance(game.STEP_SECONDS)
	var occupied := {}
	for worker: RtsUnit in game.units.slice(-3):
		occupied[city.world_to_cell(worker.position)] = true
		check(worker.orders.is_empty() and worker.position.distance_to(arch.rally) < 4.0, "Recruits reach default flag")
	check(occupied.size() == 3, "Rally arrivals do not overlap")
	game.auto_economy = false
	var house := site("house", Vector2i(108, 50))
	check(house != null and game.population_limit() == 16, "Housing restores capacity")
	var point := city.cell_center(Vector2i(80, 43))
	await world_click(point)
	check(arch.rally.distance_to(point) < 0.2 and arch.rally_target == null, "Right-click ground sets a custom flag")
	ui.hand.scan(game.camera().unproject_position(point), 0.0)
	check(ui.hand.icon() == ui.hand.POINT, "No grasp on a ground rally")
	var recruit := dispatch()
	check(not recruit.orders.is_empty() and recruit.orders[0].point == arch.rally, "Next worker follows custom flag")
	await action(1, MOUSE_BUTTON_RIGHT)
	check(arch.rally == arch.default_rally, "Right click on the flag command restores the default")
	await action(1)
	await world_click(point, MOUSE_BUTTON_LEFT)
	check(ui.order_mode.is_empty() and arch.rally.distance_to(point) < 0.2, "Flag command accepts a left-click destination")
	await world_click(arch.position + Vector3.UP)
	check(arch.rally == arch.default_rally, "Right click on arch restores its default")
	ui.hand.scan(game.camera().unproject_position(arch.position + Vector3.UP), 0.0)
	check(ui.hand.icon() == ui.hand.POINT, "The arch is a flag reset, not a work target")
	stock.add("grain", 300)
	stock.add("wood", 300)
	for resource in ["wood", "iron"]:
		var target := game.economy._nearest_source(game.units[0], resource)
		city.reveal(target.position, 6)
		if resource == "iron":
			await action(1)
		await work_click(target, MOUSE_BUTTON_LEFT if resource == "iron" else MOUSE_BUTTON_RIGHT)
		check(arch.rally_target is WoodSource and arch.rally_target.resource_kind == resource, "Mark " + resource)
		var worker := dispatch()
		check(not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.GATHER
				and worker.orders[0].option == resource and worker.orders[0].target == arch.rally_target, "Auto gather " + resource)
	var farm := site("farm", Vector2i(79, 22))
	var mill := site("workshop", Vector2i(80, 43))
	for item in [farm, mill]:
		await work_click(item)
		check(arch.rally_target == item, "Mark " + item.kind)
		var worker := dispatch()
		check(worker.assigned == item and item.reserved_jobs.has(worker), "New worker reserves a slot at " + item.kind)
		ui._choose([game.units[0]] as Array[RtsUnit], false)
		await work_click(item)
		check(ui.selected_building == item and game.units[0].assigned == item and ui.hand.icon() == ui.hand.POINT,
				"Direct order enters " + item.kind + " and returns to the pointing cursor")
		var bar: Control = ui.worker_hud.opening
		check(bar.art(bar.JOBS[""]) == preload("res://ui/assets/opening/resting.png")
				and bar.art(bar.JOBS["wine"]) == preload("res://ui/assets/opening/brewing.png"),
				"Resting and brewing use their complete job portraits")
		game.units[0].clear_orders()
		ui._choose([game.units[0]] as Array[RtsUnit], false)
		ui._set_mode("collect")
		await work_click(item, MOUSE_BUTTON_LEFT)
		check(ui.order_mode.is_empty() and game.units[0].assigned == item, "Collect cursor accepts " + item.kind)
		game.units[0].clear_orders()
		ui._choose([] as Array[RtsUnit], false)
		ui.selected_building = arch
		ui._refresh_text()
	for i in 4:
		game.command(game.units[i], RtsOrder.new(RtsOrder.Kind.WORKSHOP, 0, mill.position, mill))
	var extra := dispatch()
	check(extra.assigned == null and not extra.orders.is_empty() and extra.orders[0].kind == RtsOrder.Kind.MOVE
			and arch.rally_target == mill, "Full workshop redirects surplus arrivals to nearby open ground")
	var mill_point := game.camera().unproject_position(mill.position + Vector3.UP)
	ui.hand.scan(mill_point, 0.01)
	check(ui.hand.target == mill, "The full workshop still accepts an arch rally")
	ui._choose([extra] as Array[RtsUnit], false)
	ui.hand.scan(mill_point, 0.01)
	click(mill_point, MOUSE_BUTTON_RIGHT)
	check(ui.hand.icon() == ui.hand.POINT and extra.assigned == null, "No successful grasp on a denied sixth workplace")
	game.destroy_structure(mill)
	var orphan := dispatch()
	check(arch.rally_target == null and not orphan.orders.is_empty() and orphan.orders[0].kind == RtsOrder.Kind.MOVE,
			"Destroyed facility falls back to a ground rally")
	dispatch()
	check(game.worker_count() == 16 and arch.repeat_recruit and arch.queue.size() == 10 and stock.count("grain") == 180,
			"Eleven completions retain the full looping queue and charge exactly eleven fees")
	# The concrete delivery routine consumes an ordinary head on an empty search (gameplay.md).
	for i in arch.queue.size():
		game.cancel_job(arch)
	# This housing fixture used to rely on a few explored cells under the gatehouse.
	city.reveal(city.cell_center(Vector2i(100, 72)), 8)
	check(site("house", Vector2i(100, 72)) != null and game.recruit(arch), "Start a final ordinary request")
	var spawn_area := Rect2i(city.world_to_cell(arch.position) + Vector2i(-2, -1), Vector2i.ONE).grow(15)
	city.occupy(spawn_area, 1)
	for tick in 252:
		game.step_recruit(arch)
	city.occupy(spawn_area, -1)
	check(arch.queue.is_empty() and game.worker_count() == 16 and stock.count("grain") == 160,
			"A blocked spawn does not duplicate the job or create a remote worker")
	print("Arch recruitment and rally: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
