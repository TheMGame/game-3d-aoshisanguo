extends SceneTree

const CityMatch := preload("res://scripts/rts/map/multi03_opening.gd")
var game: CityMatch
var workers: Array[RtsUnit]
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func place(kind: String) -> RtsStructure:
	var region := game.maps[0]
	for y in range(8, 120, 2):
		for x in range(8, 120, 2):
			var point := region.cell_center(Vector2i(x, y))
			if not game.can_build(kind, 0, point):
				continue
			# This scenario builds all 15 plans in sequence. Keep a lane around
			# the test sites so the first rows don't box the two workers in.
			var runs := game.build_areas(kind, 0, point)
			if not runs.all(func(run: Rect2i): return region.is_free(run.grow(1))):
				continue
			var site := game.build(kind, 0, point, workers)
			if site != null:
				check(site.occupied == game.build_bounds(kind, 0, point), kind + " preview")
				check(not game.can_build(kind, 0, point), kind + " overlap")
				return site
	return null


func step(seconds: int) -> void:
	for i in seconds * 5:
		game.advance(0.2)


func hotkey(code: Key, ctrl := false, alt := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.ctrl_pressed = ctrl
		event.alt_pressed = alt
		event.pressed = down
		root.push_input(event, true)


func click(button: Button) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = button.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, true)


func check_groups(ui: Control) -> void:
	var strip: Control = ui.group_bar
	var first := game.units.slice(0, 2)
	var second := game.units.slice(2, 5)
	check(not strip.visible and strip.unit_numbers.is_empty() and ui.groups.is_empty(), "No opening control groups")
	ui._choose(first, false)
	hotkey(KEY_1, true)
	ui._choose(second, false)
	hotkey(KEY_7, true)
	ui._refresh_text()
	check(strip.buttons.filter(func(b): return b.visible).size() == 2 and strip.buttons[1].visible
			and strip.buttons[7].visible, "Only assigned groups appear")
	check(strip.buttons[1].get_global_rect().end.is_equal_approx(ui.play_rect().end)
			and is_equal_approx(strip.buttons[7].position.x + strip.SLOT, strip.buttons[1].position.x), "Group slots pack from the right")
	check(strip.unit_numbers[first[0]] == 1 and strip.unit_numbers[second[0]] == 7, "Unit labels follow their groups")
	ui._choose([] as Array[RtsUnit], false)
	ui._refresh_text()
	click(strip.buttons[1])
	ui._refresh_text()
	check(ui.selected_units == first and game.speed == 1.0 and strip.buttons[1].icon == strip._active[1],
			"Click selects and highlights a group without changing speed")
	hotkey(KEY_7)
	check(ui.selected_units == second, "Keyboard selects the same members")
	var center := game.camera_rig().position
	hotkey(KEY_1, false, true)
	check(ui.selected_units == first and game.camera_rig().position.is_equal_approx(first[0].position), "Alt and number centers group")
	game.center_camera(center)
	ui._choose([] as Array[RtsUnit], false)
	hotkey(KEY_7, true)
	ui._refresh_text()
	check(not strip.buttons[7].visible and strip.buttons[1].visible, "Clearing a group frees its slot")
	hotkey(KEY_1, true)
	ui._choose([first[0], game.units[5]] as Array[RtsUnit], false)
	hotkey(KEY_0, true)
	check(not ui.groups.has(0), "Workers and troops use separate control groups")
	ui._choose([first[0]] as Array[RtsUnit], false)
	hotkey(KEY_0, true)
	ui._refresh_text()
	check(strip.buttons[0].visible and strip.unit_numbers[first[0]] == 0, "Zero is a valid group index")
	first[0].alive = false
	ui._prune_selection()
	ui._refresh_text()
	check(not ui.groups.has(0) and not strip.visible, "A group disappears when the last unit is lost")
	first[0].alive = true
	ui._choose(game.units.slice(0, 5), false)
	ui._refresh_text()
	check(not strip.visible and strip.unit_numbers.is_empty(), "No residual group labels")


func check_placement(overlay: RtsMapView, site: RtsStructure) -> void:
	game.center_camera(site.position)
	overlay.preview = site.kind
	overlay.cursor = game.camera().unproject_position(site.position + Vector3(0.18, 0, 0.14))
	overlay._sync_ghost()
	var ghost := overlay._ghost_node
	check(ghost != null and ghost.kind == site.kind and ghost._model.global_transform.is_equal_approx(
			site._model.global_transform), "Preview and completed mesh align " + site.kind)
	check(overlay._ghost_materials.any(func(m): return m.albedo_texture != null and m.albedo_color.a < 1.0),
			"Translucent textured preview " + site.kind)
	overlay.preview = ""
	overlay._sync_ghost()


func check_stage(site: RtsStructure, stage: int) -> void:
	var path := "res://assets/buildings/%s/%s_stage_%d.glb" % [site.data.asset, site.data.asset, stage]
	var frame := site._frame
	check(frame != null and frame.scene_file_path == path, "Dedicated construction model " + path)
	if frame == null or frame.scene_file_path != path:
		return
	var indices := 0
	for mesh: MeshInstance3D in frame.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as BaseMaterial3D
			check(material != null and material.albedo_texture != null, "Baked color texture " + path)
			indices += mesh.mesh.surface_get_array_index_len(surface)
	check(indices > 0 and indices <= 3 * 22000, "Construction triangle budget " + path)
	var bounds := site._vertex_bounds(frame, site.transform * site._foundation.transform)
	check(absf(bounds.size.x - float(site.data.stage_widths[stage])) < 0.01, "Calibrated construction width " + path)
	var center := Vector2(site.occupied.position) + Vector2(site.occupied.size) * 0.5
	check(Vector2(bounds.get_center().x, bounds.get_center().z).distance_to(center) < 0.01
			and absf(bounds.position.y - site.position.y) < 0.01
			and bounds.size.x <= site.occupied.size.x and bounds.size.z <= site.occupied.size.y,
			"Grounded and centered inside the building footprint " + path)


func _run() -> void:
	root.size = Vector2i(1440, 900)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate()
	setup.preferences = "user://worker-build-test-defaults.cfg"
	root.add_child(setup)
	setup.lobby.options = setup.lobby.DEFAULTS.duplicate()
	# Four Seas allows construction of all fifteen buildings, including the shipyard.
	setup.lobby.select_map(3)
	setup.lobby.player.text = "测试"
	setup.lobby.cycle("color", 2)
	setup.lobby.cycle("stock", 2)
	setup.lobby.cycle("city", 1)
	var configured: Node = setup.configured_match()
	var sim := configured.get_node("Match") as CityMatch
	check(sim.resource_level == 2 and sim.city_level == 1 and sim.player_name == "测试", "Lobby settings")
	check(sim.team_color == Color(setup.lobby.Maps.COLORS[2]), "Team selection")
	sim.resource_level = 0
	sim.city_level = 0
	setup.queue_free()
	await process_frame
	var ui := configured
	root.add_child(ui)
	current_scene = ui
	game = ui.get_node("Match")
	game.set_physics_process(false)
	await process_frame
	var hud: Control = ui.worker_hud
	check(hud.commander.visible and ui.selected_units.is_empty(), "Opening commander panel")
	hud._select_workers()
	ui._refresh_text()
	await process_frame # Let the command grid lay out after leaving the commander panel.
	check(game.units[0]._model.find_child("farmer", true, false).get_surface_override_material(0) is ShaderMaterial, "Team material")
	check(ui.selected_units == game.units.slice(0, 5) and hud.cards.get_child_count() == 5, "Opening worker selection")
	check(hud.commands.get_children().filter(func(b): return b.visible).size() == 7
			and not hud.commands.get_node("unhitch").visible and hud.commands.get_children().all(
			func(b): return b.text.is_empty() and b.icon != null), "Icon-only worker controls")
	check_groups(ui)
	check(game.maps[0].can_see(game.home.position) and not game.maps[0].is_explored(Vector3(10, 0, 102)), "Opening visibility")
	var opening_camera := game.camera_rig().position
	var target := game.economy._nearest_source(game.units[0], "wood")
	game.center_camera(target.position + Vector3.BACK * 3.0)
	var crown := game.camera().unproject_position(target.position + Vector3.UP * float(target.get_meta("canopy_height")) * 0.9)
	check(ui._tree_at(crown) == target, "Tree canopy selects the visible front tree")
	var trunk := game.camera().unproject_position(target.position + Vector3.UP)
	var hovered: WoodSource = ui._tree_at(trunk)
	ui._context(trunk, game.ground_point(trunk), 0, false)
	ui._refresh_text()
	check(hovered != null and ui.selected_units.all(func(u): return not u.orders.is_empty() and u.orders[0].target == hovered)
			and hud._icons.all(func(icon): return icon.texture == hud._textures.logger), "Right-click and hand agree for five loggers")
	hud.commands.get_node("stop").pressed.emit()
	ui._refresh_text()
	check(hud._icons.all(func(icon): return icon.texture == hud._textures.portrait), "Stopping restores worker portraits")
	game.center_camera(opening_camera)
	workers = game.units.slice(0, 2)
	ui._choose(workers, false)
	check(hud.commands.get_child(1).name == "build" and hud.commands.get_child(5).name == "repair", "Z and R icon positions")
	click(hud.commands.get_child(1))
	ui._refresh_text()
	await process_frame
	await process_frame
	var panel := ui.construction_panel as GridContainer
	check(panel.visible and not hud.portraits.visible and hud.build_info.visible, "Build menu replaces unit portraits")
	check(panel.get_children().filter(func(b): return b.visible).map(func(b): return String(b.name)) ==
			["barracks", "warehouse", "house", "farm"], "Opening W Q H F menu")
	hud.page.pressed.emit()
	await process_frame
	check(panel.get_parent_control().get_global_rect().encloses(panel.get_global_rect()), "Menu fits panel")
	check(panel.columns == 8 and panel.get_child_count() == 15, "Fifteen commands in two rows")
	check(not game.worker_can_build("office") and not game.worker_can_build("arch"), "Starting landmarks are not worker commands")
	for kind: String in game.ConstructionRules.PLANS:
		var button: Button = ui.construction_panel.buttons[kind]
		check(button.visible and button.text.is_empty() and button.icon != null and button.tooltip_text.contains(game.config.buildings[kind].label), "Icon " + kind)
		button.pressed.emit()
		var expected := kind if game.worker_can_build(kind) else ""
		check(ui.order_mode == expected and ui._overlay.preview == expected, "Button respects requirements " + kind)
	var shortcut := InputEventKey.new()
	shortcut.physical_keycode = KEY_M
	shortcut.pressed = true
	ui._unhandled_input(shortcut)
	ui._refresh_text()
	check(ui.order_mode == "" and panel.buttons.market.material != null, "Market shortcut cannot skip research")
	ui.construction_panel.buttons.house.pressed.emit()
	check(ui.order_mode == "house" and ui._overlay.preview == "house", "Placement mode")
	hud.build_info.get_node("back").pressed.emit()
	ui._refresh_text()
	check(not panel.visible and hud.portraits.visible and ui._overlay.preview == "", "Return to units")
	hotkey(KEY_Z)
	ui._refresh_text()
	check(panel.visible and ui.order_mode.is_empty(), "Z opens the build panel")
	hotkey(KEY_H)
	check(ui._overlay.preview == "house", "Z then H previews a house")
	ui._close_build_menu()
	ui._refresh_text()
	hotkey(KEY_R)
	check(ui.order_mode == "repair" and not ui._build_menu, "R selects repair")
	var arch := game.first_building("arch", 0, 0)
	var arch_screen := game.camera().unproject_position(arch.position + Vector3.UP)
	ui._use_mode(arch_screen, false)
	check(workers[0].orders.is_empty(), "A healthy building doesn't accept repair work")
	arch.health -= 200
	ui._use_mode(arch_screen, false)
	check(not workers[0].orders.is_empty() and workers[0].orders[0].kind == RtsOrder.Kind.REPAIR, "Target damaged friendly building")
	step(10)
	check(arch.health == arch.data.hp and workers[0].orders.is_empty(), "Repairs finish at maximum health")
	# Expose the entire test grid before exercising each construction command.
	game.maps[0].reveal(game.home.position, 180)
	game._update_exploration()
	var stock := game.stocks[0]
	var lumber := stock.count("wood")
	var funds := game.treasury
	game.exchange.submit(game, game.home, false, [0, 0, 100, 0, 0, 0])
	check(stock.count("wood") == lumber and game.treasury == funds, "Office rejects wood sales")
	var start := stock.count("wood")
	var site := place("house")
	check(site != null and stock.count("wood") == start - 50, "Pay once")
	if site == null:
		quit(1)
		return
	for i in 500:
		game.advance(0.2)
		if site.progress >= 0.35:
			break
	check(site.progress >= 0.35 and site._frame.scene_file_path.ends_with("house_stage_1.glb"), "Construction frame")
	var empty: Array[RtsUnit] = []
	ui._choose(empty, false)
	ui.selected_building = site
	ui._refresh_text()
	check(ui._selection_meter.visible and ui._selection_icon.texture != null, "Site UI")
	ui._choose(workers, false)
	ui._stop()
	var progress := site.progress
	step(3)
	check(site.progress == progress, "Stop builders")
	game.command(workers[0], RtsOrder.new(RtsOrder.Kind.BUILD, 0, site.position, site))
	step(2)
	check(site.progress > progress, "Resume")
	progress = site.progress
	game.cancel_structure(site)
	check(stock.count("wood") == start - 50 + floori(50 * (1.0 - progress)), "Partial refund")
	check(site.areas.all(func(area): return game.maps[0].is_free(area)), "Release all marked cells")
	check(not site.covers(Rect2i(site.occupied.position, Vector2i.ONE)), "Unused corner")
	stock.add("wood", -stock.count("wood"))
	check(not game.can_build("house", 0, site.position) and game.site_available("house", 0, site.position), "Free site, insufficient wood")
	var mini: RtsMinimap = hud.town_map
	var at := Vector3(61.5, 0, 33.5)
	check(mini._world(mini._map(at, game.maps[0].playable_cells)).is_equal_approx(at), "Minimap click round trip")
	check(ui.play_rect().size.y < root.size.y and ui.play_rect().size.y > root.size.y * 0.5, "Visible play area")
	var sealed := Rect2i(55, 49, 4, 4)
	game.maps[0].occupy(sealed.grow(1), 1)
	check(not game.approach(workers[0], sealed, 1.0), "No remote work on sealed site")
	game.maps[0].occupy(sealed.grow(1), -1)
	game.treasury = 7000
	stock.add("wood", 6000)
	stock.add("iron", 6000)
	var limit := game.population_limit()
	var build_order := ["barracks", "warehouse", "house", "farm", "workshop", "academy",
			"arsenal", "spear_barracks", "bow_barracks", "inn", "stable", "market",
			"temple", "elite_barracks", "shipyard"]
	check(build_order.size() == game.ConstructionRules.PLANS.size() and
			game.ConstructionRules.PLANS.keys().all(func(k): return k in build_order), "Exercise every worker plan")
	for kind: String in build_order:
		if kind in ["spear_barracks", "market"]:
			var school := game.first_building("academy", 0, 0)
			game.research.officer = game.units.filter(func(u): return u.side == 0 and u.kind == "general")[0]
			for i in 20:
				if game.research.can_upgrade() or game.research.options().is_empty():
					break
				var topic := game.research.options()[0]
				check(game.research.start(school, topic.family), "Begin " + str(topic.label))
				game.advance(topic.ticks * game.STEP_SECONDS)
			check(game.research.start(school, -1), "Begin technology upgrade")
			game.advance(2000 * game.STEP_SECONDS)
		check(game.worker_can_build(kind), "Unlocked " + kind)
		var before_build := {"gold": game.treasury, "wood": stock.count("wood"), "iron": stock.count("iron")}
		site = place(kind)
		check(site != null, "Place " + kind)
		if site == null:
			continue
		check_placement(ui._overlay, site)
		var profile: Dictionary = game.config.profiles[site.data.model_id]
		for resource: String in before_build:
			var remaining := game.treasury if resource == "gold" else stock.count(resource)
			check(before_build[resource] - remaining == profile.cost.get(resource, 0), "Cost " + kind + " " + resource)
		var seen := {}
		var checked_contact := false
		for i in 600:
			if site.is_complete():
				break
			var stage := site.construction_stage()
			if not seen.has(stage):
				seen[stage] = true
				check(not site._model.visible and site._foundation.visible, "Hide finished model during construction " + kind)
				check_stage(site, stage)
				# Present each stage and let the previous stage leave the render queue.
				await process_frame
			game.advance(0.2)
			if not checked_contact and site.health > 10.0:
				checked_contact = true
				var nearby := false
				for worker in workers:
					var cell := game.maps[0].world_to_cell(worker.position)
					if site.covers(Rect2i(cell, Vector2i.ONE).grow(1)) and game.maps[0].is_open(cell):
						nearby = true
				check(nearby, "Work begins next to a marked cell " + kind)
		check(seen.size() == 3 and site._frame == null, "Three stages then cleanup " + kind)
		check(site.is_complete() and site._model.visible and not site._foundation.visible, "Complete " + kind)
		check(site._model.scene_file_path.ends_with("/%s.glb" % site.data.asset), "Finished GLB " + kind)
		check(is_equal_approx(site._model.rotation_degrees.y, float(site.data.yaw_degrees)), "Calibrated yaw " + kind)
		var mesh := site._vertex_bounds(site._model, site.transform)
		var ground := Rect2(mesh.position.x, mesh.position.z, mesh.size.x, mesh.size.z)
		var cells := {}
		for area in site.areas:
			for x in range(area.position.x, area.end.x):
				var cell := Vector2i(x, area.position.y)
				cells[cell] = true
				check(ground.has_point(Vector2(cell) + Vector2.ONE * 0.5) and not game.maps[0].is_open(cell),
						"Reserved cell inside fitted mesh %s %s" % [kind, cell])
		check(cells.has(site.occupied.get_center()) and RtsStructure.footprint_count(site.areas) == cells.size()
				and site.areas == game.build_areas(kind, 0, site.position), "Unique ground cells match preview " + kind)
		check(panel.buttons[kind].tooltip_text.contains("占地 %d 格" % cells.size()), "Build menu footprint " + kind)
		step(2)
		print(kind, " ", site.occupied, " ", site.progress)
		if kind in ["house", "house_alt"]:
			limit += 8
			check(game.population_limit() == limit, "Housing " + kind)
		if kind == "warehouse":
			workers[0].material_kind = "wood"
			workers[0].cargo_material = 3
			var wood := stock.count("wood")
			game.command(workers[0], RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, 0, site.position, site))
			step(70)
			check(stock.count("wood") == wood + 3, "Warehouse delivery")
		if kind in ["farm", "workshop"]:
			var job := RtsOrder.Kind.FARM if kind == "farm" else RtsOrder.Kind.WORKSHOP
			var key := "grain" if kind == "farm" else "food"
			var before := stock.count(key)
			game.command(workers[0], RtsOrder.new(job, 0, site.position, site))
			if kind == "workshop":
				# Wait for arrival, then check that the workshop stays idle.
				for tick in 600:
					if workers[0].entered_facility:
						break
					game.advance(0.2)
				step(18)
				check(workers[0].entered_facility and workers[0].indoors and workers[0].resting
						and site.reserved_jobs[workers[0]] == "" and stock.count(key) == before, "Workshop awaits job selection")
				game.economy.assign_job(site, workers[0], "food")
			if kind == "farm":
				var water := site.farm_water
				check(water != null and water.speed == 0 and not water.spray.visible, "Empty farm has still wheel")
				ui._choose(empty, false)
				ui.selected_building = site
				for i in 600:
					game.advance(0.2)
					if workers[0].indoors:
						break
				ui._refresh_text()
				check(ui._farm_panel.visible and ui._farm_panel.selected == workers[0], "Worker assigned to farm panel")
				var stored := stock.count("wood")
				step(35)
				check(workers[0].indoors and not workers[0].visible and workers[0].farm_status() == "待命" and site.plots.is_empty() and stored == stock.count("wood"), "Garrison waits inside without production")
				check(water.speed == 1.0 and water.spray.visible, "Garrison starts the water wheel independently of planting")
				ui._rest_farm(site, false)
				check(workers[0].resting and site.reserved_jobs[workers[0]] == "", "Resume only affects assigned jobs")
				await process_frame
				check(ui._command_row.get_child_count() == 0, "No duplicate shortcuts beside worker cards")
				var bar: Control = ui.worker_hud.opening
				for down in [true, false]:
					var event := InputEventMouseButton.new()
					event.button_index = MOUSE_BUTTON_LEFT
					event.position = bar.get_global_transform() * Vector2(280, 47)
					event.global_position = event.position
					event.pressed = down
					root.push_input(event, true)
				await process_frame
				check(bar.pending_jobs.get(workers[0]) == "grain" and ui._command_row.get_child_count() == 2,
						"Click a farm worker to preview planting")
				if ui._command_row.get_child_count() == 2:
					click(ui._command_row.get_child(0))
				for i in 400:
					game.advance(0.2)
					if workers[0].farm_working: break
				check(workers[0].farm_working and workers[0].visible and not workers[0].indoors, "Assigned farmer exits the building and reaches the field")
				var axis := water.wheel.position
				var rotation := water.wheel.basis
				step(2)
				check(water.spray.visible and water.wheel.position == axis and water.wheel.basis != rotation, "Rotor turns on a fixed axle")
				ui._rest_farm(site, true)
				var saved := workers[0].work_time
				var original_plot := workers[0].plot_index
				step(5)
				check(workers[0].resting and workers[0].work_time == saved and water.speed == 0.0 and not water.spray.visible, "Rest keeps progress and stops the wheel")
				ui._rest_farm(site, false)
				for tick in 400:
					game.advance(0.2)
					if workers[0].farm_working and workers[0].work_time > saved:
						break
				check(workers[0].plot_index == original_plot and workers[0].farm_working and workers[0].work_time > saved, "Resume the same plot")
			step(140)
			check(stock.count(key) > before, "Production " + kind)
			workers[0].clear_orders()
		if kind == "market":
			var gold := game.treasury
			game.exchange.dispatch(game, game.Market.WEEK)
			stock.amounts.iron = maxi(stock.count("iron"), 100)
			game.exchange.submit(game, site, false, [0, 0, 0, 100, 0, 0])
			for i in 400:
				if game.treasury > gold:
					break
				game._advance_step(game.STEP_SECONDS)
			check(game.treasury == gold + 90, "Market sale")
		if kind == "barracks":
			var recruit := game.units[2]
			game.command(recruit, RtsOrder.new(RtsOrder.Kind.TRAIN, 0, site.position, site, "swordsman"))
			step(100)
			check(recruit.kind == "swordsman" and not recruit.in_training, "Training")
	for material: String in ["wood", "iron"]:
		var worker := workers[1]
		var tree := game.economy._nearest_source(worker, material)
		var before := stock.count(material)
		ui._choose([worker] as Array[RtsUnit], false)
		var changing := worker.cargo_material > 0 and worker.material_kind != material
		game.command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, 0, tree.position, tree, material))
		if changing:
			check(worker.cargo_material == 0 and worker.delivery_target == null, "Drop prior material immediately when changing jobs")
		ui._refresh_text()
		check(hud._icons[0].texture == hud._textures["logger" if material == "wood" else "miner"], "Working portrait " + material)
		ui.hand.target = tree
		ui.hand.update_hand(Vector2.ZERO, 0.3)
		check(ui.hand.phase > ui.hand.CYCLE / 2, "Grip phase " + material)
		ui.hand.target = null
		ui.hand.update_hand(Vector2.ZERO, 0.0)
		check(ui.hand.phase == 0.0, "Pointing phase")
		step(120)
		# A full load must already be en route. Allow for a return across
		# town when the warehouse and the selected mine are on opposite sides.
		for second in 60:
			if stock.count(material) > before or worker.delivery_target == null:
				break
			step(1)
		check(stock.count(material) > before, "Automatic delivery " + material)
		worker.clear_orders()
	print("Worker construction: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
