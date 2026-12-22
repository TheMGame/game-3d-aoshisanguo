extends SceneTree

const Scene := preload("res://scenes/mvp/multi03_opening.tscn")
const SourceMatch := preload("res://scripts/rts/map/multi03_opening.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var controller := Scene.instantiate()
	root.add_child(controller)
	var game: SourceMatch = controller.get_node("Match")
	game.set_physics_process(false)
	var region := game.maps[0]
	var worker := game.units[0]
	var arch := game.first_building("arch", 0, 0)
	var office := game.home
	_check(region.building_entrances.size() == 2, "Registered exactly two real buildings")
	var expected := [Vector2i(90,35),Vector2i(90,36),Vector2i(90,37),Vector2i(88,35),Vector2i(89,35)]
	for i in expected.size():
		_check(game.units[i].get_meta("spawn_search_cell") == expected[i], "Opening search result %s" % i)
	var outside := worker.position
	for item: RtsStructure in [office, arch]:
		var profile := item.entrance
		_check(profile.model_to_world.is_equal_approx(item.transform * item._model.transform), "Current model transform")
		var pillar := Vector3(-0.55, 0, 0.16) if item == arch else Vector3(-0.30, 0, 0.27)
		var pillar_cell := region.world_to_cell(profile.model_to_world * pillar)
		_check(not region.is_open(pillar_cell) and region.is_open_without_preview_walls(pillar_cell),
				"Preview wall leaves original search input independent: " + item.kind)
		var local := Vector3(0.02, 0, 0) if item == arch else Vector3(-0.015, 0, 0)
		var cell := region.world_to_cell(profile.model_to_world * local)
		var target := region.cell_center(cell)
		_check(target.y > region.ground_position(target).y + 0.05, "Platform above terrain: " + item.kind)
		var hit := region.building_floor_hit(target + Vector3.UP * 10, Vector3.DOWN, region.ground_position(target))
		_check(hit.is_equal_approx(target), "Clicked surface is the walked surface: " + item.kind)
		game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 0, target))
		var crossed_wall := false
		for tick in 2200:
			if worker.orders.is_empty():
				break
			var old := worker.position
			game.advance(game.STEP_SECONDS)
			if profile.blocks_ground(worker.position) or worker.position.y + 0.001 < profile.walking_height(worker.position):
				crossed_wall = true
			# A diagonal update spends one stride plus carried subpixels (up to 255/256 px).
			var stride_pixels := (3.0 * 90.0 + 255.0) / 256.0
			if Vector2(old.x, old.z).distance_to(Vector2(worker.position.x, worker.position.z)) > stride_pixels * sqrt(2.0) / 32.0 + 0.0001:
				crossed_wall = true
		_check(not crossed_wall and worker.position.distance_to(target) < 0.01,
				"Continuous outdoor-to-platform route clears walls, pillars and stairs: " + item.kind)
		game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 0, outside))
		game.advance(0.125)
		game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 0, target))
		for tick in 200:
			game.advance(0.03125)
		_check(worker.position.distance_to(target) < 0.01, "Replaced move reaches platform again")
	# An open cell inside a sealed ring is nearby but unreachable.
	var isolated := Vector2i(80, 43)
	for y in range(-1, 2):
		for x in range(-1, 2):
			if x != 0 or y != 0:
				region.occupy(Rect2i(isolated + Vector2i(x, y), Vector2i.ONE), 1)
	_check(region.is_open(isolated) and region.route(worker.position, isolated).is_empty(), "Sealed cell remains inaccessible")
	_check(game._reachable_work_cell(region, worker.position, isolated, true) == Vector2i(-1, -1),
			"Gathering cannot start remotely when every contact is closed")
	var reachable := game._reachable_work_cell(region, worker.position, isolated, false)
	_check(reachable != isolated and reachable != Vector2i(-1, -1) and not region.route(worker.position, reachable).is_empty(),
			"Material return uses a reachable contact in range")
	for y in range(-1, 2):
		for x in range(-1, 2):
			if x != 0 or y != 0:
				region.occupy(Rect2i(isolated + Vector2i(x, y), Vector2i.ONE), -1)
	worker.material_kind = "wood"
	worker.cargo_material = 1
	game.command(worker, RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, 0, arch.position, arch))
	game.recruit(arch)
	var stock_before := game.stocks[0].count("wood")
	game.destroy_structure(arch)
	game.advance(0.125)
	_check(worker.orders.is_empty() and worker.cargo_material == 1 and game.stocks[0].count("wood") == stock_before,
			"Removing depot cancels delivery before crediting city")
	_check(worker.position.is_equal_approx(region.ground_position(worker.position)), "Removed platform releases standing worker")
	_check(region.building_entrances == [office.entrance], "Removing arch preserves office access")
	game.destroy_structure(office)
	_check(region.building_entrances.is_empty(), "All entrance registrations released")
	for z in range(region.playable_cells.size.y):
		for x in range(region.playable_cells.size.x):
			var cell := Vector2i(x,z)
			if region.is_open(cell) != region.is_open_without_preview_walls(cell):
				_check(false, "Stale wall after removal at %s" % cell)
				break
	print("Multi03 entrances, routes, order replacement and removal: %d failures" % failures)
	controller.free()
	quit(1 if failures else 0)
