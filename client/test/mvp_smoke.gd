extends SceneTree

var game: RtsMatch
var failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var scene := preload("res://scenes/mvp/mountain_pass.tscn")
	var controller := scene.instantiate()
	(controller.get_node("Match") as RtsMatch).opening_seed = 42
	root.add_child(controller)
	current_scene = controller
	game = controller.get_node("Match")
	game.set_physics_process(false)
	await process_frame
	var arch := game.first_building("arch", 0, 0)
	var stock := game.stocks[0]
	_check(game.maps.size() == 5, "Lanxi surroundings and battlefield")
	for map_index in [0, 2, 3, 4]:
		var side := maxi(0, map_index - 1)
		var region := game.maps[map_index]
		var county := game.first_building("office", map_index, side)
		var recruitment := game.first_building("arch", map_index, side)
		var offset := Vector2(county.position.x - recruitment.position.x, county.position.z - recruitment.position.z)
		_check(region.randomized_opening and offset.length() >= 39.0 and offset.length() <= 72.0
				and region.playable_cells.encloses(county.occupied) and region.playable_cells.encloses(recruitment.occupied)
				and not county.occupied.grow(6).intersects(recruitment.occupied), "City %d draws two separated starting buildings" % map_index)
	for city: Dictionary in game.passages.cities:
		var routes_match := true
		for inside: Dictionary in game.passages.edges[int(city.map)]:
			var outside: Dictionary
			for edge: Dictionary in game.passages.edges[1]:
				var axis: Vector3 = inside.axis
				var expected := (city.center as Vector3) + axis * 13.0
				if edge.point == expected:
					outside = edge
					break
			if outside.is_empty() or outside.terrain != inside.terrain:
				routes_match = false
				continue
			var town := game.maps[int(city.map)]
			var field := game.maps[1]
			var town_link := game.exit_at(int(city.map), inside.point)
			var field_link := game.exit_at(1, outside.point)
			var town_open := town.is_open(town.world_to_cell(inside.point))
			var field_open := field.is_open(field.world_to_cell(outside.point))
			if inside.terrain == "road":
				routes_match = routes_match and town_open and field_open and not town_link.is_empty() \
					and not field_link.is_empty() and town_link.key == field_link.key and town_link.exit == field_link.entry
			else:
				routes_match = routes_match and not town_open and not field_open and town_link.is_empty() and field_link.is_empty()
		_check(routes_match, "%s matches all four directions across maps" % city.label)
	_check(game.camera_rig().position.distance_to(game.home.position) < 2.0, "Opening camera follows the randomized county office")
	_check(game.worker_count() == 5 and game.population_limit() == 8 and game.unit_count() == 9 and game.treasury == 156 and game.residents == 5084, "Opening population, labor, army and gold")
	_check(game.maps[0].is_explored(arch.position) and not game.maps[1].is_explored(Vector3(65, 0, 68)), "Unknown battlefield is covered")
	_check(game.maps[1].terrain.data.has_region(Vector2i.ZERO) and not game.maps[1].is_open(Vector2i(62, 63)), "Terrain3D region is loaded and the deep river blocks navigation")
	_check(not game.maps[1].route(Vector3(42, 0, 79), Vector2i(82, 81)).is_empty(), "Troops can cross the designated ford")
	var workers: Array[RtsUnit] = []
	var army: Array[RtsUnit] = []
	for unit in game.units:
		if unit.side != 0:
			continue
		if unit.kind == "worker":
			workers.append(unit)
		else:
			army.append(unit)
	_check(army.size() == 4 and army[0].data.label == "校尉沈衡" and army[0].health == 470, "Commander, swordsman, archer and spearman")
	game.center_camera(arch.position)
	controller._click_select(game.camera().unproject_position(arch.position + Vector3.UP * 2), false)
	controller._refresh_text()
	var recruit_button: Button
	for button: Button in controller._command_row.get_children():
		if button.text.begins_with("招募民夫"):
			recruit_button = button
	_check(recruit_button != null, "Clicking the arch exposes recruitment in the actual HUD")
	if recruit_button == null:
		quit(1)
		return
	recruit_button.pressed.emit()
	for i in 9:
		game.recruit(arch)
	_check(arch.queue.size() == 10 and not game.recruit(arch), "Ten places in recruitment queue")
	_step(1)
	_check(stock.count("grain") == 80 and stock.count("wood") == 80, "Only the active recruit pays")
	for i in 10:
		game.cancel_job(arch)
	_check(stock.count("grain") == 100 and stock.count("wood") == 100, "Cancelling returns the paid cost once")
	for i in 4:
		recruit_button.pressed.emit()
	_step(18)
	_check(game.worker_count() == 8 and arch.queue.size() == 1 and stock.count("grain") == 40 and stock.count("wood") == 40 and stock.count("food") == 85, "Three six-second recruits debit the expected supplies")
	_check(game.residents == 5276 and game.treasury == 156, "First two city growth updates at starting morale")
	var arch_route := arch.entrance
	var town_map := game.maps[0]
	var arch_entry := arch_route.model_to_world * Vector3(-0.68, 0, 0)
	var arch_interior := arch_route.model_to_world * Vector3(0.13, 0.022, 0)
	var arch_wall := arch_route.model_to_world * Vector3(0.12, 0, 0.22)
	_check(not town_map.route(arch_entry, town_map.world_to_cell(arch_interior)).is_empty()
			and not town_map.is_open(town_map.world_to_cell(arch_wall)), "Recruitment arch has a usable front entrance and blocked walls")
	var newest := game.units[-1]
	_check(newest.kind == "worker" and (arch_route.world_to_model * newest.position).x > -0.061
			and not newest.orders.is_empty(), "The recruit starts inside the arch and receives an exit order")
	var tree := _nearest_source(arch.position, "wood")
	for i in 3:
		_send(workers[i], RtsOrder.Kind.GATHER, tree)
	var mine := _nearest_source(arch.position, "iron")
	_send(workers[3], RtsOrder.Kind.GATHER, mine)
	controller._choose(army, false)
	controller._assign_troops(army[0], false)
	var empty_selection: Array[RtsUnit] = []
	controller._choose(empty_selection, false)
	game.center_camera(army[0].position)
	controller._click_select(game.camera().unproject_position(army[0].position + Vector3.UP), false)
	_check(controller.selected_units.size() == 4, "Choosing the commander also selects his assigned troops")
	controller._switch(1)
	_check(controller.selected_units.size() == 4 and game.first_expedition < 0 and army[0].map_index == 0, "Camera switch preserves selection and does not move the army")
	var field_goal := game.maps[1].surface_position(Vector3(34.5, 0, 72.5))
	controller._context(game.camera().unproject_position(field_goal), field_goal, 1, false)
	_step(45)
	var together := true
	for soldier in army:
		together = together and soldier.map_index == 1
	_check(together and game.first_expedition >= 0 and not game.finished, "All four starter troops march through the town gate before any construction or training")
	_check((arch_route.world_to_model * newest.position).x < -0.63, "Recruited worker exits via the archway")
	_check(stock.count("wood") > 50 and stock.count("iron") > 100, "City workers deliver while the field is open")
	var village := _nearest_village(army[0].position)
	for soldier in army:
		game.command(soldier, RtsOrder.new(RtsOrder.Kind.CAPTURE, 1, village.position, village))
	_step(70)
	_check(village.side == 0 and game.maps[1].is_explored(village.position), "Field exploration and village occupation")
	var departed := game.first_expedition
	game.command(army[0], RtsOrder.new(RtsOrder.Kind.MOVE, 0, arch.position + Vector3.BACK * 5))
	_step(80)
	_check(army[0].map_index == 0 and game.first_expedition == departed, "Returning through the gate preserves the first departure")
	controller._switch(0)
	var town := game.maps[0]
	var entrance := game.home.entrance
	var doorstep := entrance.model_to_world * Vector3(-0.55, 0, 0)
	var courtyard := entrance.model_to_world * Vector3(-0.03, 0.11, 0)
	var wall := entrance.model_to_world * Vector3(-0.30, 0, 0.145)
	var court_cell := town.world_to_cell(courtyard)
	_check(town.is_open(court_cell) and not town.is_open(town.world_to_cell(wall)), "County office courtyard is walkable and the gatehouse wall blocks units")
	_check(not town.is_free(Rect2i(court_cell, Vector2i.ONE)), "Open courtyard still reserves the building plot")
	var gate_route := town.route(doorstep, court_cell)
	_check(not gate_route.is_empty() and gate_route.any(func(cell: Vector2i):
		var local := entrance.world_to_model * town.cell_center(cell)
		return local.x > -0.36 and local.x < -0.24 and absf(local.z) < 0.052), "Courtyard route passes through the front gate")
	var single: Array[RtsUnit] = [army[0]]
	controller._choose(single, false)
	var screen := game.camera().unproject_position(courtyard)
	var clicked := game.ground_point(screen)
	_check(clicked.distance_to(courtyard) < 0.03, "Clicking the raised courtyard resolves to its walkable surface")
	controller._context(screen, clicked, 0, false)
	_step(35)
	_check(army[0].position.distance_to(town.cell_center(court_cell)) < 0.3, "Commander enters the gate and climbs to the raised courtyard")
	game.command(army[0], RtsOrder.new(RtsOrder.Kind.MOVE, 0, doorstep))
	_step(18)
	_check(army[0].position.distance_to(town.cell_center(town.world_to_cell(doorstep))) < 0.3, "Commander leaves through the gate and walks down the entrance")
	var builder := workers[4]
	var house := _place("house", builder)
	if house == null:
		quit(1)
		return
	var wood := stock.count("wood")
	game.cancel_structure(house)
	_check(stock.count("wood") == wood + 50 and game.maps[0].is_free(house.occupied), "Cancelling a foundation frees the plot and refunds the timber")
	house = _place("house", builder)
	_step(55)
	_check(house.is_complete() and game.population_limit() == 16 and game.worker_count() == 9, "House raises labor cap and releases waiting recruit")
	var farm := _place("farm", builder)
	var shop := _place("workshop", workers[3])
	if farm == null or shop == null:
		quit(1)
		return
	_step(65)
	var available: Array[RtsUnit] = []
	for unit in game.units:
		if game.is_idle(unit):
			available.append(unit)
	if available.size() < 5:
		_check(false, "Five free workers available for the farm")
		quit(1)
		return
	var food := stock.count("food")
	for i in 5:
		_send(available[i], RtsOrder.Kind.FARM, farm)
	_step(20)
	_check(farm.reserved_jobs.size() == 5 and food == stock.count("food"), "Five workers can staff the farm and an empty workshop produces nothing")
	for i in 5:
		game.economy.assign_farm_job(farm, available[i], "meat" if i == 1 else "grain")
	var meat := stock.count("meat")
	var grain := stock.count("grain")
	_step(70)
	_check(stock.count("meat") > meat and stock.count("grain") > grain, "Crop and livestock workers supply the town")
	for i in 5:
		available[i].clear_orders()
	_send(available[0], RtsOrder.Kind.WORKSHOP, shop)
	for second in 60:
		_step(1)
		if available[0].interior == shop:
			break
	_check(available[0].indoors and available[0].interior == shop and available[0].visible, "Indoor workshop workers retain their visual model")
	grain = stock.count("grain")
	meat = stock.count("meat")
	food = stock.count("food")
	for second in 100:
		_step(1)
		if stock.count("food") > food and available[0].cargo_material == 0:
			break
	var output := stock.count("food") - food
	_check(output > 0 and (grain - stock.count("grain")) * 4 == output * 3 and (meat - stock.count("meat")) * 4 == output, "Workshop pays three grain and one meat for four food")
	game.economy.switch_job(shop, available[0])
	var wine := stock.count("wine")
	grain = stock.count("grain")
	for i in 80:
		_step(1)
		if stock.count("wine") > wine:
			break
	_check(stock.count("wine") > wine and stock.count("wine") - wine == grain - stock.count("grain"), "Brewing converts grain to wine one for one")
	available[0].clear_orders()
	grain = stock.count("grain")
	_step(31)
	_check(shop.reserved_jobs.is_empty() and grain == stock.count("grain"), "Withdrawing staff stops production")
	var warehouse := _place("warehouse", builder)
	if warehouse == null:
		quit(1)
		return
	_step(50)
	_check(warehouse.is_complete(), "Warehouse constructed from delivered resources")
	var barracks := _place("barracks", builder)
	if barracks == null:
		quit(1)
		return
	_step(70)
	var trainee := available[2] if available[2] != builder else available[3]
	_send(trainee, RtsOrder.Kind.TRAIN, barracks, "archer")
	_step(2)
	_check(trainee.kind == "worker" and barracks.queue.is_empty(), "Sword barracks rejects archer training")
	_send(trainee, RtsOrder.Kind.TRAIN, barracks, "swordsman")
	_step(60)
	_check(trainee.kind == "swordsman" and game.worker_count() == 8, "A laborer is converted into the trained soldier")
	var expected := {"spear_barracks": "spearman", "bow_barracks": "archer"}
	for kind: String in expected:
		var cost: Dictionary = game.config.buildings[kind].cost
		for cycle in 12:
			if game.can_pay(0, cost):
				break
			_step(50)
		var camp := _place(kind, builder)
		if camp == null:
			quit(1)
			return
		_step(70)
		var next: RtsUnit
		for candidate in available:
			if candidate.kind == "worker" and candidate != builder:
				next = candidate
				break
		_send(next, RtsOrder.Kind.TRAIN, camp, expected[kind])
		_step(60)
		_check(next.kind == expected[kind], "Training in " + kind)
	_check(reload_current_scene() == OK, "Restart through main scene")
	await process_frame
	await process_frame
	game = current_scene.get_node("Match")
	_check(game.first_expedition < 0 and game.worker_count() == 5 and game.stocks[0].count("wood") == 100 and game.treasury == 156, "Restart restores the configured opening")
	var field := game.maps[1]
	var unseen := Vector3(65.5, 0, 68.5)
	var unseen_cell := field.world_to_cell(unseen)
	var unknown_ink := field.surveyed.get_pixelv(unseen_cell)
	_check(not field.is_explored(unseen) and not field.can_see(unseen), "Restart clears previous battlefield exploration")
	field.observe(unseen, 6)
	field.refresh_overview()
	var visible_ink := field.surveyed.get_pixelv(unseen_cell)
	_check(field.is_explored(unseen) and field.can_see(unseen) and field.fog_mask.get_pixelv(unseen_cell).g == 1.0,
		"Current sight reveals the battlefield in the world and minimap")
	field.refresh_overview()
	var explored_ink := field.surveyed.get_pixelv(unseen_cell)
	_check(field.is_explored(unseen) and not field.can_see(unseen) and field.fog_mask.get_pixelv(unseen_cell).g == 0.0
		and explored_ink.get_luminance() > unknown_ink.get_luminance()
		and explored_ink.get_luminance() < visible_ink.get_luminance(), "Leaving sight restores fog over explored terrain")
	quit(int(failed))


func _nearest_source(point: Vector3, kind: String) -> WoodSource:
	var choice: WoodSource
	for source: WoodSource in game.maps[0].wood_sources.get_children():
		if source.resource_kind == kind and (choice == null or source.position.distance_to(point) < choice.position.distance_to(point)):
			choice = source
	return choice


func _nearest_village(point: Vector3) -> RtsStructure:
	var choice: RtsStructure
	for item in game.structures:
		if item.kind == "village" and (choice == null or item.position.distance_to(point) < choice.position.distance_to(point)):
			choice = item
	return choice


func _place(kind: String, worker: RtsUnit) -> RtsStructure:
	var map := game.maps[0]
	var dimensions: Array = game.config.buildings[kind].footprint
	var footprint := Vector2i(dimensions[0], dimensions[1])
	for scout in [false, true]:
		for z in range(8, 76, 2):
			for x in range(8, 122, 2):
				var point := Vector3(x + 0.5, 0, z + 0.5)
				if scout and not map.is_explored(point):
					if not map.is_free(map.footprint(point, footprint)):
						continue
					var probe := map.world_to_cell(point + Vector3.BACK * (footprint.y / 2 + 1))
					if not map.is_open(probe) or map.route(worker.position, probe).is_empty():
						continue
					game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 0, map.cell_center(probe)))
					_step(70)
				if game.can_build(kind, 0, point):
					var building := game.build(kind, 0, point, [worker])
					if building != null:
						return building
	print("No eligible plot or funds for ", kind, " gold=", game.treasury, " stock=", game.stocks[0].amounts)
	_check(false, "Place " + kind)
	return null


func _send(unit: RtsUnit, action: RtsOrder.Kind, target: Node3D, option := "") -> void:
	game.command(unit, RtsOrder.new(action, 0, target.position, target, option))


func _step(seconds: int) -> void:
	for i in seconds * 8:
		game.advance(0.125)


func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok
