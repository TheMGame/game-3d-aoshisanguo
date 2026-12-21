extends SceneTree
## Compare the two live versions of each skirmish with identical initial draws.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Region := preload("res://scripts/rts/map/skirmish_region.gd")
const Relief := preload("res://scripts/rts/map/relief_landscape.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _start(index: int, relief: bool) -> Opening:
	var game := Opening.new()
	game.mission_file = "res://data/mvp/multi03_buildings.json"
	game.opening_seed = 54321
	game.fixture_rng_state = 267 if index == 2 else 1
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": index, "cities": 4, "terrain_3d": relief}, true)
	root.add_child(game)
	game.set_physics_process(false)
	return game


func _run() -> void:
	for index in [0, 2]:
		var classic := _start(index, false)
		var modern := _start(index, true)
		check(classic.maps.size() == 5 and modern.maps.size() == 5, "Four interiors and one field")
		for i in classic.maps.size():
			_compare_region(classic.maps[i], modern.maps[i])
		_compare_opening(classic, modern)
		check(_commands(classic) == _commands(modern), "Same orders, sites and travel time")
		classic.queue_free()
		modern.queue_free()
		await process_frame
	print("Relief maps: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _compare_region(a: Region, b: Region) -> void:
	var label: String = a.layout.source_objects.map_id
	check(b.layout.source_objects.map_id == label and b.layout.ground == a.layout.ground, label + " source flags")
	check(not a.landscape is Relief and b.landscape is Relief, label + " renderer")
	check(not a.has_node("ReliefProps") and b.has_node("ReliefProps") and b.get_node("ReliefProps").get_child_count() > 0, label + " vegetation")
	var wet := false
	var bed := Vector3.ZERO
	var ridge := Vector3.ZERO
	var interior := a.playable_cells.grow(-2)
	var mismatches := 0
	for z in a.playable_cells.size.y:
		var row: String = a.layout.ground[z]
		for x in a.playable_cells.size.x:
			var cell := Vector2i(x, z)
			var point := b.ground_position(Vector3(x + 0.5, 0, z + 0.5))
			if a.is_open(cell) != b.is_open(cell) or a._ground_is_walkable(cell) != b._ground_is_walkable(cell) \
					or a.is_free(Rect2i(cell, Vector2i.ONE)) != b.is_free(Rect2i(cell, Vector2i.ONE)):
				mismatches += 1
			if row[x] == "~":
				wet = true
			if point.y < Relief.WATER_LEVEL and (row[x] == "." or b.is_open(cell)):
				mismatches += 1
			if point.y < bed.y:
				bed = point
			if point.y > ridge.y and interior.has_point(cell):
				ridge = point
	check(mismatches == 0 and a.path_grid.closed_edges == b.path_grid.closed_edges, "%s passability mismatches %d" % [label, mismatches])
	check(ridge.y > 2.0 and is_equal_approx(ridge.y, b.terrain.data.get_surface_height(ridge)), "%s ridge %.2f" % [label, ridge.y])
	check((bed.y < Relief.WATER_LEVEL) == wet and b.has_node("ReliefWater") == wet and not a.has_node("ReliefWater"), label + " river")
	if wet:
		var water := b.ground_hit(bed + Vector3.UP * 40, Vector3.DOWN)
		check(is_equal_approx(water.y, Relief.WATER_LEVEL) and _xz(water) == _xz(bed), label + " pick surface above riverbed")
	var one := a.get_node("CameraRig") as RtsCameraRig
	var two := b.get_node("CameraRig") as RtsCameraRig
	check(one.camera.transform == two.camera.transform and one.camera.size == two.camera.size and one.position == two.position, label + " camera")
	var direction := -two.camera.global_basis.z
	# The ray aimed slightly below a crest must hit its near face first.
	var origin := ridge + Vector3.DOWN * 0.5 - direction * 40
	var hit := b.ground_hit(origin, direction)
	var drift := (hit - origin).cross(direction).length()
	check(hit.distance_to(origin) < 40 and hit.is_equal_approx(b.ground_position(hit)) and drift < 0.005,
			"%s pick near slope %s, hit %s, ground %s, drift %.5f" % [label, ridge, hit, b.ground_position(hit), drift])
	two.focus(ridge)
	two.pan_screen(Vector2.LEFT, 0.05)
	check(is_zero_approx(two.position.y), label + " level pan")
	two.focus(one.position)
	check(a.wood_sources.get_child_count() == b.wood_sources.get_child_count(), label + " resource count")
	for i in a.wood_sources.get_child_count():
		var old := a.wood_sources.get_child(i) as WoodSource
		var source := b.wood_sources.get_child(i) as WoodSource
		check(old.resource_kind == source.resource_kind and old.capacity == source.capacity and old.remaining == source.remaining \
				and _xz(old.position) == _xz(source.position) and source.position.is_equal_approx(b.surface_position(source.position)), "%s resource %d" % [label, i])


func _compare_opening(a: Opening, b: Opening) -> void:
	check(a.structures.size() == b.structures.size() and a.units.size() == b.units.size(), "Opening counts")
	for i in a.structures.size():
		var old := a.structures[i]
		var item := b.structures[i]
		check(old.kind == item.kind and old.map_index == item.map_index and old.occupied == item.occupied \
				and old._model.scale == item._model.scale and _xz(old.position) == _xz(item.position) \
				and item.position.is_equal_approx(b.maps[item.map_index].ground_position(item.position)), "Grounded " + item.kind)
	for i in a.units.size():
		var unit := b.units[i]
		check(a.units[i].kind == unit.kind and a.units[i].map_index == unit.map_index and _xz(a.units[i].position) == _xz(unit.position) \
				and unit.position.is_equal_approx(b.maps[unit.map_index].surface_position(unit.position)), "Grounded " + unit.kind)
	check(a.passages.links.size() == 8 and b.passages.links.size() == 8, "Four two-way gates")
	for i in a.passages.links.size():
		var old: Dictionary = a.passages.links[i]
		var link: Dictionary = b.passages.links[i]
		var region := b.maps[link.from]
		var goal := region.world_to_cell(link.entry)
		check(old.key == link.key and old.from == link.from and old.to == link.to and _xz(old.entry) == _xz(link.entry) \
				and link.entry.is_equal_approx(region.cell_center(goal)), "Gate " + link.key)
		var start: Vector3 = region.get_node("CameraRig").position
		var route := region.route(start, goal)
		check(route == a.maps[old.from].route(start, goal), "Gate route " + link.key)
		var near := region.nearest_open(link.entry + Vector3.BACK * 5, link.entry)
		var approach := region.cell_center(near)
		var local := region.route(approach, goal)
		check(local.size() >= 2 and local == a.maps[old.from].route(approach, goal), "Reach gate %s on %s from %s" % [link.key, region.layout.source_objects.map_id, near])


func _commands(game: Opening) -> Array:
	var unit := game.units[5]
	var home := unit.position
	var field := game.maps[1]
	var gate := game._choose_gate(unit, 1, Vector3.ZERO)
	var target := field.cell_center(field.nearest_open(gate.exit + Vector3.BACK * 5, gate.exit))
	var result := []
	for index in [1, 0]:
		var goal := target if index == 1 else home
		check(game.command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, index, goal)), "Issue gate order")
		for i in 300:
			game.advance(0.2)
			if unit.orders.is_empty():
				break
		check(unit.map_index == index and unit.position.is_equal_approx(goal), "Walk to map %d" % index)
		result.append(game.elapsed)
	var town := game.maps[0]
	var worker := game.units[0]
	var cover := town._details._covered.duplicate() if town._details != null else {}
	check(not game.site_available("house", 0, game.home.position), "Reserve the court")
	for radius in range(4, 18):
		for step in [Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD]:
			var point := town.ground_position(worker.position + step * radius)
			if not game.can_build("house", 0, point):
				continue
			var site := game.build("house", 0, point, [worker])
			if site == null:
				continue
			check(site.position.is_equal_approx(town.ground_position(point)) and worker.orders[0].target == site, "House placed")
			check(not game.site_available("house", 0, point) and (town._details == null or town._details._covered != cover), "Reserve site and clear vegetation")
			result.append(site.occupied)
			game.cancel_structure(site)
			check(game.site_available("house", 0, point) and (town._details == null or town._details._covered == cover), "Free site and restore vegetation")
			return result
	check(false, "No accessible house site")
	return result
