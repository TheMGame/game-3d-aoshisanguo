extends SceneTree
## Multi03 at 01:38 and 04:47. Queue five jobs through the live HUD before arrival.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
var game: Opening
var ui: Control
var bar: Control
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		push_error(label)
		failures += 1


func advance(seconds: int) -> void:
	for tick in seconds * 5:
		game.advance(0.2)


func wait_for(event: Callable, limit_seconds := 65) -> bool:
	for tick in limit_seconds * 5:
		if event.call():
			return true
		game.advance(0.2)
	return event.call()


func click(point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = point
		event.global_position = point
		event.pressed = down
		root.push_input(event, true)


func card(index: int, button := MOUSE_BUTTON_LEFT) -> void:
	click(bar.get_global_transform() * Vector2(280 + index * 46, 47), button)


func site(kind: String, origin: Vector2i) -> RtsStructure:
	var map := game.maps[0]
	for radius in 16:
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var at := map.cell_center(origin + Vector2i(x, y))
				if game.site_available(kind, 0, at):
					return game.spawn_structure(kind, 0, 0, at)
	return null


func dispatch(item: RtsStructure, workers: Array[RtsUnit]) -> bool:
	game.center_camera(item.position)
	ui._choose(workers, false)
	ui._refresh_text()
	await process_frame
	click(game.camera().unproject_position(item.position + Vector3.UP), MOUSE_BUTTON_RIGHT)
	await process_frame
	await process_frame
	check(ui.selected_building == item and item.reserved_jobs.size() == 5, "Right click reserves five " + item.kind + " slots")
	if item.reserved_jobs.size() != 5:
		return false
	check(item.reserved_jobs.values().all(func(job): return job == ""), "No automatic assignment")
	check(not item.facility_running(), "Reserving slots before arrival leaves the building idle")
	check(ui._command_row.get_child_count() == 0, "Idle facility has no shortcuts")
	card(0)
	await process_frame
	check(bar.pending_jobs.size() == 1 and ui._command_row.get_child_count() == 2, "First click shows only confirm and cancel")
	if bar.pending_jobs.is_empty():
		return false
	click(ui._command_row.get_child(1).get_global_rect().get_center())
	check(bar.pending_jobs.is_empty() and item.reserved_jobs[workers[0]] == "", "Cancel without paying")
	for i in 5:
		card(i)
	card(4)
	await process_frame
	var jobs := ["grain", "meat"] if item.kind == "farm" else ["food", "wine"]
	check(bar.pending_jobs.size() == 5 and bar.pending_jobs[workers[4]] == jobs[1], "Last card cycles to alternate job")
	click(ui._command_row.get_child(0).get_global_rect().get_center())
	check(item.reserved_jobs.values().count(jobs[0]) == 4 and item.reserved_jobs[workers[4]] == jobs[1], "Confirm four plus one")
	check(ui._command_row.get_child_count() == 0, "Right panel clears after accepting jobs")
	return true


func _run() -> void:
	root.size = Vector2i(1200, 900)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate()
	setup.preferences = "user://facility-play-tests.cfg"
	root.add_child(setup)
	setup.lobby.select_map(2)
	setup.lobby._select_terrain("--terrain-3d" in OS.get_cmdline_user_args())
	setup.lobby.options.merge({"ai": 0, "cities": 4, "color": 0}, true)
	ui = setup.configured_match()
	setup.queue_free()
	await process_frame
	root.add_child(ui)
	current_scene = ui
	game = ui.source
	game.set_physics_process(false)
	bar = ui.worker_hud.opening
	var workers: Array[RtsUnit] = game.units.slice(0, 5)
	var stock := game.stocks[0]
	var farm := site("farm", Vector2i(79, 22))
	var mill := site("workshop", Vector2i(80, 43))
	if farm == null or mill == null or not await dispatch(farm, workers):
		quit(1)
		return
	var extra := game.spawn_unit("worker", 0, 0, game.first_building("arch", 0, 0).position)
	check(not game.command(extra, RtsOrder.new(RtsOrder.Kind.FARM, 0, farm.position, farm)) and extra.orders.is_empty(), "Full farm refuses a sixth arrival")
	stock.amounts.wood = 0
	check(wait_for(func(): return workers.all(func(u): return u.indoors and u.intent == "缺木材"))
			and farm.plots.is_empty(), "Wait inside without plot timber")
	check(farm.farm_water.speed == 1 and farm.farm_water.spray.visible, "Wheel starts at the door even before a field opens")
	stock.add("wood", 200)
	var grain := stock.count("grain")
	var meat := stock.count("meat")
	check(wait_for(func(): return workers.all(func(u): return u.work_time > 0)), "Reach each farm plot")
	check(farm.plots.size() == 5 and stock.count("wood") == 0, "Five plots charged only once")
	check(workers.all(func(u): return u.work_time > 0 and u.visible and not u.indoors), "Farmers work outdoors")
	if farm.plots.size() != 5:
		quit(1)
		return
	var field: Dictionary = farm.plots[workers[0].plot_index]
	var areas := game.maps[0].plot_areas(field.cells)
	check(field.cells.size == Vector2i(6, 3) and areas.size() == 3 and areas[0].get_area() + areas[1].get_area() + areas[2].get_area() == 14,
			"Field reserves the 14 cells of MODEL-036")
	check(workers[0].field_stand - field.cells.position in game.economy.FIELD_STANDS, "Worker selects an open stand in the field")
	check(field.cells.has_point(game.maps[0].world_to_cell(workers[0].position)) and not game.maps[0].is_free(field.cells), "Farmer enters a reserved field")
	check(wait_for(func(): return field.grown.visible and farm.farm_water.spray.visible), "Growing field and working water wheel")
	var pen := farm.plots[workers[4].plot_index]
	check(workers[4]._model.current_action == "craft/feed%d" % pen.cells.size.x and workers[4]._model.props.SeedBasket.visible,
			"Stockman scoops from a left-hand basket at the trough")
	check(not pen.ready and not field.ready and field.growth_points == workers[0].labor_xp and workers[4].labor_xp == 0,
			"Only sowing earns experience during growth")
	advance(15)
	check(not field.ready and not pen.ready and stock.count("grain") == grain and stock.count("meat") == meat,
			"No flat 30 second production or grain fee per load")
	check(wait_for(func(): return workers[0].cargo_material > 0 and workers[0].farm_working) and field.ready
			and workers[0]._model.current_action in ["harvest", "hoe_till"]
			and field.remaining + workers[0].cargo_material == 100, "Work a mature row and collect grain incrementally")
	check(wait_for(func(): return workers[4].cargo_material == 24), "Stockman's first load")
	check(farm.farm_water.speed == 1.0, "The stockman's delivery does not slow the wheel")
	check(pen.ready and pen.remaining == 96 and workers[4].labor_xp == 24 and stock.count("meat") == meat,
			"Matching the 96/120 pen before delivering a first load")
	game.center_camera(pen.base.global_position)
	ui._click_select(game.camera().unproject_position(pen.base.global_position + Vector3.UP), false)
	ui._refresh_text()
	check(ui.selected_plot == pen and ui._command_row.get_child_count() == 0, "Click pen for stock instead of worker commands")
	check(wait_for(func(): return stock.count("grain") > grain and stock.count("meat") > meat), "Crops and livestock delivered")
	game.economy.assign_job(farm, workers[0], "meat")
	check(wait_for(func(): return workers[0].indoors and workers[0].intent == "缺木材") and workers[0].plot_index == -1,
			"Return to the farm when the new job has no available pen")
	game.economy.assign_job(farm, workers[0], "grain")
	check(wait_for(func(): return workers[0].farm_working) and farm.plots.size() == 5 and stock.count("wood") == 0,
			"Reuse the freed plot without another payment")
	for link: Dictionary in game.passages.links:
		if link.from == 0:
			var gate := game.maps[0].world_to_cell(link.entry)
			check(game.economy._overlaps_site(0, Rect2i(gate + Vector2i(2, 0), Vector2i.ONE)), "Keep the gate approach clear")
	# Let anyone already carrying a second harvest finish delivery before
	# setting up the empty-granary case. Rest lets the current delivery finish.
	ui._rest_farm(farm, true)
	check(wait_for(func(): return workers.all(func(u): return u.indoors and u.cargo_material == 0)), "Rest after all deliveries")
	# Finish the last portion of one field and one pen. Keep another
	# occupied plot as a sentinel when retiring plots shifts the array.
	var another := farm.plots[workers[1].plot_index]
	field.remaining = 1
	pen.remaining = 1
	game.economy.toggle_rest(farm, workers[0])
	game.economy.toggle_rest(farm, workers[4])
	for tick in 2400:
		if pen.retire_at > 0.0:
			break
		game.advance(game.STEP_SECONDS)
	check(is_equal_approx(pen.retire_at - game.elapsed, 997 * game.STEP_SECONDS), "997-step closing sequence begins at depletion")
	game.advance(996 * game.STEP_SECONDS)
	check(field.retire_at > game.elapsed and field.remaining == 0 and not game.maps[0].is_free(field.cells),
			"Empty field leaves stubble until its 4000 updates have elapsed")
	check(pen in farm.plots and not game.maps[0].is_free(pen.cells), "Empty pen remains during its closing sequence")
	game.advance(2 * game.STEP_SECONDS)
	check(pen not in farm.plots and game.maps[0].is_free(pen.cells), "Spent pen releases the site and its shed footprint")
	check(workers[0].plot_index == -1 and workers[4].plot_index == -1, "No harvested plot reused as a free refill")
	check(wait_for(func(): return field not in farm.plots, 105), "Stubble countdown finishes")
	# The four corners are outside this field and may belong to neighbours.
	check(field not in farm.plots and areas.all(game.maps[0].is_free), "Fallow time releases all 14 field cells")
	check(farm.plots[workers[1].plot_index] == another, "Other workers keep their original plots")
	for worker in workers:
		worker.clear_orders()
		worker.labor_level = 1
		worker.labor_xp = 0
	game.advance(game.STEP_SECONDS)
	check(not farm.facility_started and not farm.farm_water.spray.visible and farm.farm_water.speed == 0, "Last departure stops water")
	game.destroy_structure(farm)
	check(farm.plots.all(func(p): return game.maps[0].is_free(p.cells)), "Removing farm frees fields and pens")
	if not await dispatch(mill, workers):
		quit(1)
		return
	stock.amounts.grain = 0
	check(wait_for(func(): return workers.all(func(u): return u.waiting_material)), "All five wait for materials")
	check(mill.chimney.emitting and workers.all(func(u): return u.indoors and u.waiting_material and u.work_time == 0 and u.intent == "缺谷物"),
			"Failed batches reset the work clock while the staffed kiln stays lit")
	stock.add("grain", 72)
	var food := stock.count("food")
	var wine := stock.count("wine")
	meat = stock.count("meat")
	advance(5)
	check(mill.chimney.emitting and workers.all(func(u): return u.processing_goods and u.visible), "Active workshop stations")
	stock.amounts.grain = 0
	advance(1)
	check(workers.all(func(u): return u.processing_goods and u.work_time > 5), "No stock check in the middle of a batch")
	stock.amounts.grain = 72
	check(workers[0]._tools._mortar.visible and workers[0]._tools._pestle.visible and not workers[0]._model.props.Hammer.visible
			and workers[4]._tools._crock.visible and workers[4]._tools._paddle.visible, "Mortar and brewing crock match the assigned jobs")
	check(workers[0]._model.current_action == "craft/pound" and workers[4]._model.current_action == "craft/stir",
			"Two handed pestle and stirring motions use their own bone tracks")
	ui._rest_farm(mill, true)
	var saved := workers[0].work_time
	advance(5)
	check(not mill.chimney.emitting and workers[0].work_time == saved, "Rest preserves progress and stops smoke")
	check(not workers[0]._tools._mortar.visible and not workers[4]._tools._crock.visible, "Put away workshop tools during rest")
	ui._rest_farm(mill, false)
	advance(13)
	check(workers.all(func(u): return u.processing_goods and u.cargo_material == 0), "No batch after 19 seconds")
	advance(1)
	check(workers.all(func(u): return u.cargo_material > 0 and u.indoors and u._model.current_action == "carry_walk" and not u.processing_goods),
			"Workers pick up their loads in the courtyard before walking to the door")
	check(wait_for(func(): return workers.all(func(u): return not u.indoors)), "Exit the workshop through the courtyard")
	check(mill.chimney.emitting, "Kiln stays lit while the entire crew delivers goods")
	check(workers.all(func(u): return u.cargo_material > 0 and not u.indoors and u._model.position == Vector3.ZERO),
			"Walk the lane to the door before returning on the world grid")
	check(workers.all(func(u): return u.labor_xp == u.cargo_material), "Workshop grants experience on completion")
	check(stock.count("food") == food and stock.count("wine") == wine, "No credit before arrival")
	check(wait_for(func(): return workers.all(func(u): return u.cargo_material == 0)), "Deliver the last workshop load")
	check(stock.count("food") == food + 64 and stock.count("wine") == wine + 24 and stock.count("grain") == 0 and stock.count("meat") == meat - 16, "Deliver four meals batches and one brewing load")
	await process_frame
	card(0, MOUSE_BUTTON_RIGHT)
	check(mill.reserved_jobs.size() == 4 and workers[0].orders.is_empty() and workers[0].visible and workers[0]._model.position == Vector3.ZERO, "Right click dismisses the worker at the door")
	for worker in workers:
		worker.clear_orders()
	game.advance(game.STEP_SECONDS)
	check(not mill.chimney.emitting and not mill.facility_started, "Last dismissal extinguishes the kiln")
	ui.queue_free()
	await process_frame
	print("Facility play: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
