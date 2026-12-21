extends SceneTree

const Opening := preload("res://scripts/rts/map/opening_workers.gd")
const SourceMatch := preload("res://scripts/rts/map/multi03_opening.gd")
const SCENE := preload("res://scenes/mvp/multi03_opening.tscn")
const NONE := Opening.MISSING
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func _run() -> void:
	# WORLD-T001 uses an explicit eligibility set for each invocation.
	var center := Vector2i(3, 3)
	var tr := Vector2i(4, 2)
	var tl := Vector2i(2, 2)
	var bl := Vector2i(2, 4)
	for row: Array in [
		[center, [tr, tl, Vector2i(4, 4)], 3, tr],
		[center, [tl, bl], 3, tl],
		[center, [bl, Vector2i(3, 4)], 3, bl],
		[center, [center], 20, NONE],
		[Vector2i.ONE, [Vector2i.ZERO], 20, NONE],
		[center, [Vector2i(6, 1)], 2, NONE]]:
		var cells: Array = row[1]
		_check(Opening.find_cell(Vector2i(7, 7), row[0], cells.has, 1, row[2]) == row[3],
				"WORLD-T001: " + str(row))
	var at_limit := [Vector2i(41, 21)]
	_check(Opening.find_cell(Vector2i(50, 50), Vector2i(21, 21), at_limit.has) == at_limit[0],
			"Radius 20 included")
	var outside := [Vector2i(42, 21)]
	_check(Opening.find_cell(Vector2i(50, 50), Vector2i(21, 21), outside.has) == NONE,
			"Radius 21 excluded")

	var arch := Vector2i(97, 32)
	var office := Vector2i(59, 30)
	# SCENARIO-T001 fixes search outcomes independently of grid state.
	for row: Array in [
		[false, arch, office, [true, true, true, true, true], NONE, 0],
		[true, arch, office, [true, true, true, true, true], Vector2i(89, 36), 5],
		[true, NONE, office, [false, true, false, true, false], Vector2i(50, 36), 2],
		[true, NONE, NONE, [false, false, false, false, false], Vector2i.ONE, 0]]:
		var centers: Array[Vector2i] = []
		var created: Array[Vector2i] = []
		var search := func(origin: Vector2i) -> Vector2i:
			centers.append(origin)
			return Vector2i(4, centers.size()) if row[3][centers.size() - 1] else NONE
		Opening.populate(row[0], row[1], row[2], search, created.append)
		var expected_created: Array[Vector2i] = []
		if row[0]:
			for i in 5:
				if row[3][i]:
					expected_created.append(Vector2i(4, i + 1))
		_check(centers.size() == (5 if row[0] else 0) and centers.all(func(v): return v == row[4])
				and created.size() == row[5] and created == expected_created, "SCENARIO-T001: " + str(row))

	root.size = Vector2i(1440, 900)
	var controller := SCENE.instantiate()
	root.add_child(controller)
	current_scene = controller
	var game: SourceMatch = controller.get_node("Match")
	game.set_physics_process(false)
	await process_frame
	var city := game.maps[0]
	_check(city.playable_cells.size == Vector2i(128, 128) and city.layout.ground.all(func(r): return r.length() == 128),
			"Langzhong 128 x 128")
	_check(city.terrain.data_directory == "res://scenes/maps/langzhong_cells" and city.terrain.data.has_region(Vector2i.ZERO),
			"Editable Terrain3D region loaded")
	_check(city.world_to_cell(game.home.position) == office and city.world_to_cell(game.first_building("arch", 0, 0).position) == arch,
			"City building anchors")
	var arch_node := game.first_building("arch", 0, 0)
	_check(game.home.occupied == Rect2i(48,22,23,16) and arch_node.occupied == Rect2i(88,25,15,12), "Model mask origins, asymmetric bounds")
	_check(game.config.profiles.size() == 273 and game.config.profiles["MODEL-007"].geometry.marked_cells == 276, "Complete model catalog")
	_check(game.config.profiles["MODEL-037"].geometry.joint_cells == 52 and game.config.profiles["MODEL-016"].geometry.marked_cells == 97, "Arch and market masks")
	_check(city.layout.source_objects.objects.size() == 380, "All city placements")
	_check(game.units.size() == 9 and game.worker_count() == 5 and game.maps.size() == 5 and game.can_view(1), "Workers, general and regular soldiers")
	var counts := [380, 320, 453, 759, 572]
	for i in counts.size():
		controller._group_tabs[i].pressed.emit()
		_check(game.active_map == i and game.views[i].visible and game.maps[i].layout.source_objects.objects.size() == counts[i], "Multi03 terrain and placements %d" % i)
	controller._group_tabs[0].pressed.emit()
	var roster: Array[String] = []
	var occupied: Array[Vector2i] = []
	for unit in game.units:
		roster.append(unit.kind)
		var cell := city.world_to_cell(unit.position)
		_check(not occupied.has(cell), "No duplicate opening cells")
		occupied.append(cell)
	_check(roster.slice(5) == ["general", "spearman", "archer", "swordsman"], "Original troop order")
	var general := game.units[5]
	_check(general.get_meta("person_id") == 330 and general.data.label == "骆统" and general.data.model_id == "MODEL-023"
			and general.data.model == "strategist" and general._model.skeleton != null
			and general._model.anim.has_animation("walk") and general.find_child("Placeholder", true, false) == null,
			"Named opening general uses the animated intelligence-general asset")
	for id: String in ["MODEL-023", "MODEL-024", "MODEL-025", "MODEL-184"]:
		controller._prepare_study(id, -1)
		controller.show_study_at(office)
		var actor := controller.study.get_child(-1) as RtsUnit
		_check(actor != null and actor._model.skeleton != null and actor._model.anim.has_animation("idle"),
				"Rigged general catalog preview " + id)
	for item: RtsStructure in [game.home, arch_node]:
		controller._prepare_study(item.data.model_id, -1)
		controller.show_study_at(city.world_to_cell(item.position))
		await process_frame
		var replica := controller.study.get_child(-1) as RtsStructure
		_check(is_equal_approx(item._model.rotation_degrees.y, 45.0) and
				replica._model.global_transform.is_equal_approx(item._model.global_transform),
				"Calibrated city orientation, same mesh transform in both views: " + item.kind)
	controller.study.free()
	controller.order_mode = ""
	_check(game.treasury == 150 and game.residents == 6000 and game.morale == 85 and game.tax_rate == 10, "Low tier, synthetic CRT seed 1 -> draw 41")
	_check(game.STORES.all(func(k): return game.stocks[0].count(k) == 100), "Six city store fields")
	game.auto_economy = false
	game.advance(180)
	_check(game.residents == 6000 and game.treasury == 150, "Manual mode holds population and tax steady")
	game.step_population()
	_check(game.residents == 6084, "Explicit original population step")
	controller.selected_building = game.home
	controller._refresh_text()
	_check(controller.office_panel.visible and not controller._dossier.visible, "Office opens the city panel")
	controller._command_row.get_child(0).pressed.emit()
	_check(controller.editing_tax and controller.office_panel.slider.value == 10, "Inline tax editor starts at current rate")
	await process_frame
	await process_frame
	var slider_rect: Rect2 = controller.office_panel.slider.get_global_rect()
	_click(MOUSE_BUTTON_LEFT, slider_rect.get_center())
	_check(absf(controller.office_panel.slider.value - 50) <= 1, "Clicking the slider previews a new rate")
	_check(game.tax_rate == 10, "Preview does not change the simulation")
	controller._command_row.get_child(1).pressed.emit()
	_check(not controller.editing_tax and game.tax_rate == 10, "Cancel discards preview")
	controller._edit_tax()
	_check(controller.office_panel.slider.value == 10, "Reopening discards previous draft")
	controller.office_panel.slider.value = 41
	controller._command_row.get_child(0).pressed.emit()
	_check(game.tax_rate == 41 and not controller.editing_tax, "Tax confirmation commits")
	controller._edit_tax()
	controller.office_panel.slider.value = 90
	controller.selected_building = null
	controller._refresh_text()
	_check(not controller.editing_tax and not controller.office_panel.visible and game.tax_rate == 41, "Deselect cancels edit")
	var worker := game.units[0]
	var start := worker.position
	var camera := game.camera()
	var screen := camera.unproject_position(start + Vector3.UP)
	var bounds := Rect2(screen, Vector2.ZERO)
	for unit in game.units.slice(0, 5):
		bounds = bounds.expand(camera.unproject_position(unit.position + Vector3.UP * 0.85))
	bounds = bounds.grow(8)
	_mouse_button(MOUSE_BUTTON_LEFT, bounds.position, true)
	_mouse_button(MOUSE_BUTTON_LEFT, bounds.end, false)
	_check(controller.selected_units.size() == 5, "Drag selects the five workers")
	_click(MOUSE_BUTTON_LEFT, screen)
	_check(controller.selected_units == [worker], "Left click selects a worker through the viewport")
	var goal := city.cell_center(Vector2i(80, 43))
	_click(MOUSE_BUTTON_RIGHT, camera.unproject_position(goal))
	_check(not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.MOVE, "Right click issues MOVE")
	_step(game, 12)
	_check(worker.position.distance_to(goal) < 1.5 and worker.position.distance_to(start) > 4, "Worker reaches destination")
	var stock := game.stocks[0]
	controller._choose([] as Array[RtsUnit], false)
	controller.selected_building = arch_node
	_check(arch_node.rally.is_finite() and city.is_open(city.world_to_cell(arch_node.rally)), "Arch has an open rally point")
	controller._context(Vector2.ZERO, goal, 0, false)
	_check(arch_node.rally == goal, "Right click relocates the arch rally point")
	for i in 10:
		_check(game.recruit(arch_node), "Enqueue slot %d" % i)
	_check(not game.recruit(arch_node) and stock.count("grain") == 100, "Queue limit and no payment at enqueue")
	controller._refresh_text()
	var queue_view = controller._recruits
	_check(queue_view.visible and queue_view.cards[9].visible and not controller._dossier.visible, "All ten recruit portraits")
	game.step_recruit(arch_node)
	_check(stock.count("grain") == 80 and stock.count("wood") == 80 and arch_node.queue[0].progress == 0, "Start update pays once")
	for i in 9:
		game.cancel_job(arch_node)
	_check(stock.count("grain") == 80 and arch_node.queue.size() == 1, "Removing tail preserves active head")
	game.cancel_job(arch_node)
	_check(stock.count("grain") == 100 and stock.count("wood") == 100, "Cancel sole active job refunds its fee")
	game.recruit(arch_node)
	for i in 126:
		game.step_recruit(arch_node)
	controller._refresh_text()
	_check(queue_view.cards[0].material.get_shader_parameter("progress") == 0.5 and not queue_view.cards[1].visible, "Half-colored active portrait")
	for i in 125:
		game.step_recruit(arch_node)
	_check(game.worker_count() == 5 and arch_node.queue[0].progress == 250, "Threshold is tested before increment")
	game.step_recruit(arch_node)
	_check(game.worker_count() == 6 and arch_node.queue.is_empty(), "Following update delivers and removes normal head")
	var recruit := game.units.back() as RtsUnit
	_check(not recruit.orders.is_empty() and recruit.orders[0].point == goal, "Recruit moves to rally point")
	controller._refresh_text()
	_check(not queue_view.cards[0].visible, "Delivery clears the last portrait")
	controller._choose([worker] as Array[RtsUnit], false)
	controller._refresh_text()
	_check(not queue_view.visible and controller.worker_hud.visible and controller.worker_hud.cards.get_child_count() == 1,
			"Selecting a worker restores the portrait panel")
	var structures_before_study := game.structures.size()
	controller.catalog.open_for("MODEL-016")
	_check(controller.catalog.chosen == "MODEL-016" and controller.catalog.details.text.contains("12 × 12"), "Market catalog lookup")
	controller.catalog.hide()
	controller._prepare_study("MODEL-016", -1)
	controller.show_study_at(Vector2i(80,48))
	var market_meshes: Array[Node] = controller.study.find_children("*", "MeshInstance3D", true, false)
	_check(market_meshes.size() > 1 and controller.study.find_child("Placeholder", true, false) == null, "Delivered market model loaded")
	controller._prepare_study("MODEL-016", 2)
	controller.show_study_at(Vector2i(80,48))
	_check(controller.study.get_child_count() == 9, "Market construction: eight source slots plus the mask")
	_check(game.structures.size() == structures_before_study and stock.count("wood") == 80, "Visual study makes no construction purchase")
	for material: String in ["wood", "iron"]:
		var target: WoodSource
		for item: WoodSource in city.wood_sources.get_children():
			if item.resource_kind == material and (target == null or worker.position.distance_squared_to(item.position) < worker.position.distance_squared_to(target.position)):
				target = item
		var before_source := target.remaining
		var before_stock := stock.count(material)
		var request := RtsOrder.new(RtsOrder.Kind.GATHER, 0, target.position, target)
		_check(game.command(worker, request), "Accept " + material + " target")
		_step(game, 100)
		_check(worker.intent == "采集步进" and target.remaining == before_source, "Arrive without time-based extraction")
		game.step_harvest(worker, true)
		_check(target.remaining == before_source - 1 and worker.cargo_material == 1 and stock.count(material) == before_stock,
				"One extracted " + material + " stays on the worker")
		var wrong_depot := RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, 0, game.home.position, game.home)
		_check(not game.command(worker, wrong_depot), "County office does not receive worker cargo")
		var return_order := RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, 0, arch_node.position, arch_node)
		_check(game.command(worker, return_order), "Arch accepts incoming cargo order")
		_step(game, 100)
		_check(worker.cargo_material == 0 and stock.count(material) == before_stock + 1, "Deposit " + material)
	controller._prepare_study("MODEL-007", 0)
	controller.show_study_at(office)
	_check(controller.study.get_child_count() == 1, "Office public construction path draws zero parts")
	controller.catalog.open_for("spear_rack")
	_check(controller.catalog.stage.disabled and controller.catalog.chosen == "spear_rack", "Separate prop catalog")
	controller.catalog.study_requested.emit("spear_rack", -1, 12)
	controller.catalog.hide()
	controller.show_study_at(Vector2i(78,48))
	_check(controller.study.scene_file_path.ends_with("/spear_rack.glb"), "Catalog signal instantiates delivered prop")
	controller._prepare_study("MODEL-004", -1)
	controller.show_study_at(Vector2i(78,48))
	var temple := controller.study.get_child(-1) as RtsStructure
	_check(temple != null and temple._model.scene_file_path.ends_with("/temple.glb"), "Temple uses the completed building")
	var world := game.maps[1]
	var city_models := world.placements.find_children("*", "Node3D", true, false).filter(func(n): return n.scene_file_path.ends_with("/world_city.glb"))
	_check(city_models.size() == 4 and world.world_cities.size() == 4, "Four original city anchors use delivered GLB")
	controller._switch(0)
	var gate := game.city_gate(0)
	var body := gate.get_node("Gatehouse/gate") as MeshInstance3D
	var body_mesh := body.mesh
	var closed_left := gate.left_door.transform
	var closed_right := gate.right_door.transform
	_check(not gate.is_open and not gate.locked and closed_left.basis.is_equal_approx(Basis.IDENTITY)
		and closed_right.basis.is_equal_approx(Basis.IDENTITY), "Both leaves start shut and unlocked")
	game.center_camera(gate.global_position)
	var gate_screen := game.camera().unproject_position(gate.global_position + Vector3.UP * 6.4)
	controller._click_select(gate_screen, false)
	controller._refresh_text()
	var buttons: Array = controller._command_row.get_children()
	_check(controller.prop_id == "MODEL-051" and buttons.map(func(b): return b.tooltip_text)
		== ["集结点", "城门上锁", "离营", "全体离营"], "Picking the gate shows the four gate commands")
	if buttons.size() == 4:
		_check(buttons[2].disabled and buttons[3].disabled, "No troops can leave an empty gate")
		buttons[1].pressed.emit()
	_check(gate.locked and not gate.is_open, "Locking secures the closed gate")
	var party: Array[RtsUnit] = [general]
	controller._choose(party, false)
	controller._depart_city()
	for i in 600:
		game.advance(0.1)
		if general.intent == "等待开门":
			break
	_check(general.map_index == 0 and general.intent == "等待开门" and not general.orders.is_empty(),
		"March orders issued while locked wait at the gate")
	var key := InputEventKey.new()
	key.keycode = KEY_G
	key.physical_keycode = KEY_G
	key.pressed = true
	controller._key(key)
	controller._refresh_text()
	buttons = controller._command_row.get_children()
	_check(controller.prop_id == "MODEL-051" and buttons.size() == 4 and buttons[1].tooltip_text == "城门开锁",
		"G reselects the gate and the same button now unlocks it")
	if buttons.size() == 4:
		buttons[1].pressed.emit()
	for i in 600:
		game.advance(0.1)
		if gate.is_open:
			break
	game.advance(gate.SWING_SECONDS + game.STEP_SECONDS)
	_check(gate.is_open and not gate.locked and body.mesh == body_mesh
		and is_equal_approx(gate.left_door.rotation.y, PI / 2.0)
		and is_equal_approx(gate.right_door.rotation.y, -PI / 2.0)
		and gate.left_door.position == closed_left.origin and gate.right_door.position == closed_right.origin,
		"Passing troops open both leaves inward without moving the hinges or gatehouse")
	_step(game, 200)
	_check(not gate.is_open and gate.left_door.transform.is_equal_approx(closed_left)
		and gate.right_door.transform.is_equal_approx(closed_right), "Both leaves close again after passage")
	controller._refresh_text()
	_check(general.map_index == 1 and game.active_map == 1, "March through Langzhong gate and follow unit outside")
	var landmark: Dictionary = world.world_cities.filter(func(c): return c.map == 0)[0]
	game.center_camera(landmark.center)
	var landmark_screen := game.camera().unproject_position(landmark.center + Vector3.UP)
	var link := game.city_entry_at(1, landmark_screen, landmark.center)
	_check(not link.is_empty() and link.to == 0, "World model picks its source city")
	controller._context(landmark_screen, landmark.center, 1, false)
	_step(game, 200)
	_check(general.map_index == 0, "Right-click world city returns traveler to Langzhong")
	for marker: Dictionary in world.world_cities:
		var city_index := int(marker.map)
		var enter := game._city_gate(1, city_index, marker.center)
		if enter.is_empty():
			_check(false, "Missing field entrance %d" % city_index)
			continue
		var visitor := game.spawn_unit("spearman", 0, 1, enter.entry)
		var entrance_order := RtsOrder.new(RtsOrder.Kind.MOVE, city_index, enter.exit)
		game.command(visitor, entrance_order)
		_step(game, 12)
		_check(visitor.map_index == city_index and game.maps[city_index].is_open(game.maps[city_index].world_to_cell(visitor.position)), "Field to interior via gate %d" % city_index)
		game.command(visitor, RtsOrder.new(RtsOrder.Kind.MOVE, 1, enter.entry))
		_step(game, 12)
		_check(visitor.map_index == 1 and world.is_open(world.world_to_cell(visitor.position)), "Interior to field via gate %d" % city_index)
	print("Multi03 source scene: %d/%d checks passed" % [checks - failures, checks])
	controller.free()
	quit(1 if failures else 0)


func _click(button: MouseButton, position: Vector2) -> void:
	for pressed: bool in [true, false]:
		_mouse_button(button, position, pressed)


func _mouse_button(button: MouseButton, position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = position
	event.global_position = position
	event.pressed = pressed
	root.push_input(event, true)


func _step(game: RtsMatch, seconds: int) -> void:
	for i in seconds * 8:
		game.advance(0.125)
