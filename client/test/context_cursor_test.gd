extends SceneTree
## Godot --headless --path client --script res://test/context_cursor_test.gd
## Drive the cursor and the order handler at the same projected world point.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const FIELD := RtsMatch.CityConnections.FIELD
var ui: Control
var hand: Control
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


func _run() -> void:
	root.size = Vector2i(1600, 900)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	if "--langzhong" in OS.get_cmdline_user_args():
		game.skirmish.map = 2
	game.skirmish.fog = false
	game.skirmish.terrain_3d = "--terrain-3d" in OS.get_cmdline_user_args()
	game.auto_economy = false
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	ui.set_process(false)
	hand = ui.hand
	hand.set_process(false)
	await process_frame
	_construction()
	_workshop()
	_arch_overlap()
	if game.skirmish.map == 0:
		_gate_overlap()
	ui._switch(FIELD)
	await process_frame
	_field()
	ui._switch(2)
	await process_frame
	_siege()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Context cursor: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _select(units: Array[RtsUnit]) -> void:
	ui._choose(units, false)
	ui._refresh_text()


func _screen(item: Node3D, height := 1.0) -> Vector2:
	game.center_camera(item.global_position)
	return game.camera().unproject_position(item.global_position + Vector3.UP * height)


func _right_click(screen: Vector2) -> void:
	ui._context(screen, game.ground_point(screen), game.active_map, false)


func _ordered(unit: RtsUnit, kind: RtsOrder.Kind, target: Node3D) -> bool:
	return not unit.orders.is_empty() and unit.orders[0].kind == kind and unit.orders[0].target == target


func _grasp(screen: Vector2, unit: RtsUnit, kind: RtsOrder.Kind, target: Node3D, label: String) -> void:
	unit.clear_orders()
	hand.scan(screen, 0.1)
	var first: Texture2D = hand.icon()
	hand.scan(screen, hand.CYCLE * 0.5)
	check(hand.target == target and first in [hand.REACH, hand.GRIP] and hand.icon() in [hand.REACH, hand.GRIP]
			and hand.icon() != first, label + " alternates the two gathering hand frames")
	_right_click(screen)
	check(_ordered(unit, kind, target), label + " sends the order to the hovered object")
	check(hand.icon() == hand.GRIP, label + " confirms with a closed hand")
	hand.scan(screen, hand.CYCLE)


func _attack(screen: Vector2, unit: RtsUnit, target: Node3D, label: String, kind := RtsOrder.Kind.ATTACK) -> void:
	unit.clear_orders()
	hand.scan(screen, 0.1)
	check(hand.target == target and hand.icon() == hand.SWORD, label + " offers a sword")
	_right_click(screen)
	check(_ordered(unit, kind, target), label + " receives the attack")
	check(hand.icon() == hand.SWORD, label + " keeps the sword after the click")


func _site(kind: String, offset: Vector2i, complete := true) -> RtsStructure:
	var region := game.maps[0]
	var center := region.world_to_cell(game.home.position) + offset
	for radius in 32:
		for z in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if maxi(absi(x), absi(z)) != radius:
					continue
				var point := region.cell_center(center + Vector2i(x, z))
				var area := game.build_bounds(kind, 0, point).grow(2)
				if not region.playable_cells.encloses(area) or game.structures.any(
						func(b): return b.map_index == 0 and b.occupied.intersects(area)):
					continue
				if game.site_available(kind, 0, point):
					return game.spawn_structure(kind, 0, 0, point, complete)
	return null


func _cell_screen(cell: Vector2i) -> Vector2:
	return game.camera().unproject_position(game.maps[0].cell_center(cell))


func _work_area(site: RtsStructure, worker: RtsUnit, kind: RtsOrder.Kind) -> Vector2:
	var area := site.occupied
	var center := area.get_center()
	game.center_camera(game.maps[0].cell_center(center))
	var camera := game.camera()
	var missed: Array[Vector2i] = []
	var samples: Array[Vector2i] = []
	var gap := Vector2i(-1, -1)
	_select([worker])
	# Sweep every ground cell, including holes in the irregular movement mask.
	# Then issue orders at the corners, edge midpoints, center and an interior
	# gap where neither the visible mesh nor the foundation is under the ray.
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var cell := Vector2i(x, z)
			var screen := _cell_screen(cell)
			hand.scan(screen, 0.1)
			if hand.target != site or hand.icon() not in [hand.GRIP, hand.REACH]:
				missed.append(cell - area.position)
			if x in [area.position.x, center.x, area.end.x - 1] and z in [area.position.y, center.y, area.end.y - 1]:
				samples.append(cell)
			if area.grow(-1).has_point(cell) and not site.covers(Rect2i(cell, Vector2i.ONE)) \
					and cell.distance_squared_to(center) < gap.distance_squared_to(center) \
					and is_inf(site.ray_hit_distance(camera.project_ray_origin(screen), camera.project_ray_normal(screen))):
				gap = cell
	check(missed.is_empty(), "%s missed work cells %s" % [site.kind, missed])
	if check(area.has_point(gap), site.kind + " has a gap clear of both geometry and movement mask"):
		samples.append(gap)
	for cell in samples:
		var screen := _cell_screen(cell)
		_select([worker])
		_grasp(screen, worker, kind, site, "%s cell %s" % [site.kind, cell - area.position])
		worker.clear_orders()
	return _cell_screen(samples.back())


func _upper_area(site: RtsStructure, worker: RtsUnit, kind: RtsOrder.Kind) -> void:
	var model := site._model if site.is_complete() else site._frame
	var bounds := site._vertex_bounds(model, model.get_parent_node_3d().global_transform)
	var high := bounds.position + bounds.size * Vector3(0.65, 0.83, 0.12)
	var screen := game.camera().unproject_position(high)
	if site.kind == "workshop":
		# The taller yard's bounding box can reach a neighbouring house through
		# empty air. Test the visible kiln as well as the gap above the roof.
		var cam := game.camera()
		var ray := cam.project_ray_normal(screen)
		var eye := cam.project_ray_origin(screen)
		if is_inf(site.ray_hit_distance(eye, ray)):
			for neighbour in game.structures:
				if neighbour.map_index == site.map_index and is_finite(neighbour.ray_hit_distance(eye, ray)):
					check(ui._structure_at(screen, game.ground_point(screen), 0) == neighbour,
							"Visible neighbour wins through the workshop's empty upper corner")
					break
		screen = cam.unproject_position(model.to_global(site.chimney.OUTLET))
	var ground := game.maps[0].world_to_cell(game.ground_point(screen))
	check(not site.occupied.has_point(ground) and ui.play_rect().has_point(screen),
			site.kind + " upper sample projects past the ground footprint")
	_select([worker])
	_grasp(screen, worker, kind, site, site.kind + " upper structure")
	worker.clear_orders()


func _construction() -> void:
	var site := _site("house", Vector2i(-12, 13), false)
	if not check(site != null, "Locate a valid construction site"):
		return
	var worker := game.units[0]
	_work_area(site, worker, RtsOrder.Kind.BUILD)
	game.economy.work_hp[site] = site.data.hp * 0.7
	game._tick_structures(game.STEP_SECONDS, true)
	game.economy.work_hp.clear()
	_upper_area(site, worker, RtsOrder.Kind.BUILD)
	var screen := _screen(site, 0.4)
	_select([game.units[6]])
	hand.scan(screen, 0.1)
	check(hand.icon() == hand.POINT, "A soldier cannot join construction")
	_select([worker])
	_grasp(screen, worker, RtsOrder.Kind.BUILD, site, "Unfinished house")
	game.economy.work_hp[site] = site.data.hp
	game._tick_structures(game.STEP_SECONDS, true)
	game.economy.work_hp.clear()
	hand.scan(screen, 0.1)
	check(site.is_complete() and hand.icon() == hand.POINT, "Completion clears the hand under a stationary pointer")
	worker.clear_orders()


func _workshop() -> void:
	var farm := _site("farm", Vector2i(-30, 10))
	var mill := _site("workshop", Vector2i(-12, 28))
	if not check(farm != null and mill != null, "Locate an unlocked, isolated workshop"):
		return
	var capacity := int(game.config.facility_capacity)
	var staff: Array[RtsUnit] = game.units.slice(0, capacity)
	var worker := staff[0]
	_select(staff.slice(1))
	_right_click(_screen(mill))
	check(mill.reserved_jobs.size() == capacity - 1, "One workshop slot remains")
	var gap := _work_area(mill, worker, RtsOrder.Kind.WORKSHOP)
	_upper_area(mill, worker, RtsOrder.Kind.WORKSHOP)
	_select([worker])
	_grasp(gap, worker, RtsOrder.Kind.WORKSHOP, mill, "Final slot through a gap")
	check(mill.reserved_jobs.size() == capacity and worker.assigned == mill, "Workshop now full")

	var extra := game.spawn_unit("worker", 0, 0, worker.position)
	_select([extra])
	for screen in [_cell_screen(mill.occupied.position), _cell_screen(mill.occupied.get_center()), gap]:
		hand.scan(screen, 0.1)
		check(hand.icon() == hand.POINT, "Full workshop declines a new worker across its footprint")
	_right_click(gap)
	check(extra.assigned == null and extra.orders.is_empty() and hand.icon() == hand.POINT,
			"Full workshop rejects the click without a false grasp")
	worker.clear_orders()
	_grasp(gap, extra, RtsOrder.Kind.WORKSHOP, mill, "Released slot under a stationary pointer")
	check(extra.assigned == mill and mill.reserved_jobs.size() == capacity, "Replacement worker takes the free slot")
	extra.clear_orders()
	_select([extra])
	hand.scan(gap, 0.1)
	game.destroy_structure(mill)
	hand.scan(gap, 0.1)
	_right_click(gap)
	check(hand.icon() == hand.POINT and extra.assigned == null and _ordered(extra, RtsOrder.Kind.MOVE, null),
			"Ground exposed by demolition no longer redirects orders to the workshop")


func _arch_overlap() -> void:
	# The arch is in front of the workshop in Langzhong. Its roof's bounding
	# box reaches the kiln, although the actual roof ends below the chimney.
	var arch := game.first_building("arch", 0, 0)
	var region := game.maps[0]
	var cell := region.world_to_cell(arch.position) + Vector2i(2, -14)
	var mill := game.spawn_structure("workshop", 0, 0, region.cell_center(cell))
	var worker := game.units[0]
	var camera := game.camera()
	game.center_camera(arch.position + Vector3.FORWARD * 6.0)
	var chimney := mill._model.to_global(mill.chimney.OUTLET)
	for zoom in [24.0, 36.0]:
		camera.size = zoom
		for offset in [Vector3.ZERO, Vector3(0.8, -1.45, 0), Vector3(0.9, -1.3, 0)]:
			var screen := camera.unproject_position(chimney + offset)
			_select([])
			ui._click_select(screen, false, false)
			check(ui.selected_building == mill, "Select workshop beyond the arch eaves")
			_select([worker])
			_grasp(screen, worker, RtsOrder.Kind.WORKSHOP, mill, "Kiln behind arch")
			worker.clear_orders()
		var roof := camera.unproject_position(arch.position + Vector3.UP * 3.7)
		_select([worker])
		ui._click_select(roof, false, false)
		check(ui.selected_building == arch, "The visible roof still selects the arch")
	game.destroy_structure(mill)


func _gate_overlap() -> void:
	# At Tongguan the top corner of the gate's old pick box reaches these
	# cells across the street. The actual gatehouse does not cover them.
	var gate := game.city_gate(0)
	var point := game.maps[0].cell_center(Vector2i(69, 47))
	var mill := game.spawn_structure("workshop", 0, 0, point)
	var worker := game.units[0]
	game.center_camera(point)
	var camera := game.camera()
	for cell in [Vector2i(61, 52), Vector2i(62, 52)]:
		var screen := _cell_screen(cell)
		var start := gate.to_local(camera.project_ray_origin(screen))
		var ray := gate.global_basis.inverse() * camera.project_ray_normal(screen)
		check(gate.PICK_BOUNDS.intersects_ray(start, ray) != null and ui._gate_at(screen) == null,
				"The empty corner above the city gate does not intercept orders")
		_select([worker])
		_grasp(screen, worker, RtsOrder.Kind.WORKSHOP, mill, "Workshop beyond the city gate")
		worker.clear_orders()
	game.destroy_structure(mill)


func _field() -> void:
	var village := game.first_building("village", FIELD, -1)
	if not check(village != null, "Find a neutral village"):
		return
	var entry := game._spawn_point(village)
	var soldier := game.spawn_unit("spearman", 0, FIELD, entry)
	var worker := game.spawn_unit("worker", 0, FIELD, entry + Vector3.LEFT * 12)
	var screen := _screen(village)
	_select([worker])
	hand.scan(screen, 0.1)
	check(hand.icon() == hand.POINT, "Workers cannot occupy a village")
	_select([soldier])
	_grasp(screen, soldier, RtsOrder.Kind.CAPTURE, village, "Neutral village")
	for tick in 60:
		game.advance(0.1)
		if village.side == 0:
			break
	hand.scan(screen, 0.1)
	check(village.side == 0 and hand.icon() == hand.POINT, "Occupation removes the offer on a friendly village")
	game.set_village_owner(village, 1)
	_attack(screen, soldier, village, "Hostile village", RtsOrder.Kind.CAPTURE)
	game.combat._hit(village, village.data.hp)
	_grasp(screen, soldier, RtsOrder.Kind.CAPTURE, village, "Defeated village below one third HP")

	var enemy := game.spawn_unit("archer", 1, FIELD, entry + Vector3.RIGHT * 5)
	screen = _screen(enemy, enemy.display_scale)
	_select([worker])
	hand.scan(screen, 0.1)
	check(hand.icon() == hand.POINT, "Workers cannot initiate combat")
	_select([worker, soldier])
	_attack(screen, soldier, enemy, "Enemy unit under a mixed selection")
	check(not _ordered(worker, RtsOrder.Kind.ATTACK, enemy), "Only the soldier attacks")
	_select([soldier])
	screen = _screen(worker, worker.display_scale)
	check(ui._unit_at(screen, 0) == worker and ui._structure_at(screen, game.ground_point(screen), 1) == null,
			"Friendly unit is clear of the hostile village")
	hand.scan(screen, 0.1)
	_right_click(screen)
	check(hand.icon() == hand.POINT and not _ordered(soldier, RtsOrder.Kind.ATTACK, worker), "Friendly units are not targets")
	ui._set_mode("attack_move")
	hand.scan(screen, 0.1)
	check(hand.icon() == hand.SWORD, "Attack-move mode uses a sword in the field")
	ui._use_mode(screen, false)
	check(_ordered(soldier, RtsOrder.Kind.ATTACK_MOVE, null), "Attack-move targets a location")
	hand.scan(screen, 0.1)
	check(hand.icon() == hand.POINT, "Ending attack-move mode restores the pointer")


func _siege() -> void:
	var gate := game.city_gate(2)
	var soldier := game.spawn_unit("swordsman", 0, 2, game._gate_posts[2].approach)
	_select([soldier])
	var court := game.first_building("office", 2, 1)
	var screen := _screen(court)
	hand.scan(screen, 0.1)
	_right_click(screen)
	check(hand.icon() == hand.POINT and not _ordered(soldier, RtsOrder.Kind.ATTACK, court),
			"City interiors do not permit attacks on the court")
	screen = _screen(gate, 5.0)
	_attack(screen, soldier, gate, "Intact enemy gate")
	game.damage_gate(2, 20000)
	hand.scan(screen, 0.1)
	check(hand.icon() != hand.SWORD, "A breached gate no longer offers an attack")
	_right_click(screen)
	check(_ordered(soldier, RtsOrder.Kind.MOVE, null), "Right-clicking the breach orders entry")
