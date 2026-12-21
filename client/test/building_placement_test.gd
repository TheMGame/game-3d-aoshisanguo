extends SceneTree
## Tongguan, immediately west of the recruitment arch.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
var failures := 0
var checks := 0
var message := ""


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	root.size = Vector2i(1440, 810)
	for relief in [false, true]:
		var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
		var game := ui.get_node("Match") as Opening
		game.opening_seed = 54321
		game.skirmish = Lobby.DEFAULTS.duplicate()
		game.skirmish.terrain_3d = relief
		root.add_child(ui)
		game.set_physics_process(false)
		await process_frame
		_check_farm(game, ui)
		ui.queue_free()
		await process_frame
	print("Tongguan farm placement: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _check_farm(game: Opening, ui: Control) -> void:
	var region := game.maps[0]
	var arch := game.first_building("arch", 0, 0)
	var positions := [Vector2i(30, 40), Vector2i(31, 39), Vector2i(31, 40), Vector2i(34, 49), Vector2i(36, 49)]
	for i in positions.size():
		game.units[i].position = region.cell_center(positions[i])
	var workers := game.units.slice(3, 5)
	var at := region.cell_center(Vector2i(34, 44))
	var next := region.cell_center(Vector2i(35, 44))
	game.center_camera(at)
	game._update_exploration()
	game.notice.connect(func(text: String): message = text)
	ui._choose(workers, false)
	ui._set_mode("farm")
	var overlay: RtsMapView = ui._overlay
	overlay.cursor = game.camera().unproject_position(next)
	overlay._sync_ghost()
	var conflict := overlay._placement.duplicate()
	check(conflict.blocked.size() == 1 and conflict.blocked.has(Vector2i(38, 43))
			and conflict.reason.contains("牌楼"), "One step east overlaps exactly one pillar cell")
	var stock := game.stocks[0]
	var wood := stock.count("wood")
	var gold := game.treasury
	ui._use_mode(overlay.cursor, false)
	check(message == conflict.reason + "。" and ui.order_mode == "farm" and stock.count("wood") == wood
			and gold == game.treasury, "Click explains the same obstruction and keeps resources and preview")
	overlay.cursor = game.camera().unproject_position(at)
	overlay._sync_ghost()
	var free := overlay._placement.duplicate()
	check(free.blocked.is_empty() and free.reason.is_empty() and game.can_build("farm", 0, at)
			and game.build_bounds("farm", 0, at).intersects(arch.occupied), "Free despite intersecting fit boxes")

	# A loaded bystander, both builders, the general and all three soldier types.
	var crowd: Array[RtsUnit] = game.units.slice(2, 9)
	var starts := [Vector2i(34, 43), Vector2i(36, 43), Vector2i(35, 44), Vector2i(35, 43),
			Vector2i(34, 44), Vector2i(36, 44), Vector2i(37, 44)]
	for i in crowd.size():
		crowd[i].position = region.cell_center(starts[i])
	var carrier := crowd[0]
	carrier.cargo_material = 7
	var general := game.units[5]
	var waypoint := RtsOrder.new(RtsOrder.Kind.MOVE, 0, region.cell_center(Vector2i(32, 51)))
	var destination := RtsOrder.new(RtsOrder.Kind.MOVE, 0, region.cell_center(Vector2i(37, 53)))
	game.command(general, waypoint)
	game.command(general, destination, true)
	overlay._sync_ghost()
	check(overlay._placement.blocked.is_empty() and overlay._placement.reason.is_empty()
			and game.can_build("farm", 0, at), "Friendly units do not obstruct a stationary preview")

	var soldier := game.units[6]
	soldier.side = 1
	overlay._sync_ghost()
	check(overlay._placement.blocked.size() == 1 and overlay._placement.blocked.has(region.world_to_cell(soldier.position))
			and game.build("farm", 0, at, workers) == null, "Enemy soldier alone blocks placement")
	soldier.side = 0

	# Block every exit, leaving the entire proposed foundation clear.
	var enclosure := game.build_bounds("farm", 0, at).grow(2)
	region.occupy(enclosure, 1)
	game.change_site(0, free.areas, -1)
	overlay._sync_ghost()
	check(not overlay._placement.site_available and not overlay._placement.reason.is_empty(),
			"Preview warns when nobody can leave the site")
	check(game.build("farm", 0, at, workers) == null and stock.count("wood") == wood
			and game.treasury == gold, "No escape route rejects construction without payment")
	game.change_site(0, free.areas, 1)
	region.occupy(enclosure, -1)

	stock.amounts.wood = 40
	overlay._sync_ghost()
	check(overlay._placement.site_available and overlay._placement.blocked.is_empty()
			and overlay._placement.reason.contains("30") and overlay._placement.reason.contains("木材")
			and not game.can_build("farm", 0, at), "Shortfall does not turn free land into blocked cells")
	ui._use_mode(overlay.cursor, false)
	check(stock.count("wood") == 40 and game.treasury == gold and general.orders == [waypoint, destination]
			and workers[0].orders.is_empty(), "Failed attempts leave resources and previous orders intact")
	for i in crowd.size():
		check(crowd[i].position.is_equal_approx(region.cell_center(starts[i])), "No displacement on failed placement")
	stock.amounts.wood = wood
	overlay._sync_ghost()
	var preview_transform := overlay._ghost_node._model.global_transform
	ui._use_mode(overlay.cursor, false)
	var farm: RtsStructure = game.structures.back()
	check(farm.kind == "farm" and farm.areas == free.areas and RtsStructure.footprint_count(farm.areas) == 74
			and farm._model.global_transform.is_equal_approx(preview_transform), "Build at the previewed farm cells")
	if farm.kind != "farm":
		return
	check(stock.count("wood") == wood - 70 and game.treasury == gold - 25, "Pay once")
	check(game.placement_info("farm", 0, at).blocked.size() == 74, "Reserved cells reject overlap")
	game.advance(0.096)
	for i in crowd.size():
		var unit := crowd[i]
		var moved := unit.position.distance_to(region.cell_center(starts[i]))
		check(moved > 0 and moved < 1 and unit._model.current_action in ["walk", "carry_walk"],
				"%s walks out instead of teleporting" % unit.kind)
	check(general.orders.has(waypoint) and general.orders.has(destination), "Preserve both movement orders")
	game.advance(8.0)
	var exits := {}
	for unit in crowd:
		var cell := region.world_to_cell(unit.position)
		check(region.is_open(cell) and not farm.covers(Rect2i(cell, Vector2i.ONE)), "%s cleared the site" % unit.kind)
		if unit not in workers and unit != general:
			exits[cell] = true
	check(exits.size() == 4, "Idle soldiers and carrier use distinct destinations")
	check(carrier.cargo_material == 7 and carrier.orders.is_empty(), "Bystander keeps its load")
	check(general.orders.is_empty() and general.position.is_equal_approx(destination.point), "General resumes march")
	check(game.units[0].position.is_equal_approx(region.cell_center(positions[0])), "Unmarked corner stays untouched")
	var gate := region.world_to_cell(arch.entrance.model_to_world * Vector3(-0.62, 0, 0))
	check(arch.covers(Rect2i(gate, Vector2i.ONE)) and not region.route(workers[0].position, gate).is_empty(),
			"Keep the arch path walkable and reserved for the entrance")
	check(farm.health > 10, "Builders reach the new perimeter")
	game.cancel_structure(farm)
	check(game.site_available("farm", 0, at) and not game.site_available("farm", 0, next),
			"Cancellation releases the farm but retains the neighboring arch")

	# Cancelling while someone is still walking out removes the need to move.
	stock.amounts.wood = wood
	carrier.position = at
	var second := game.build("farm", 0, at, workers)
	check(second != null, "Rebuild after cancellation")
	if second != null:
		game.advance(0.096)
		var stopped := carrier.position
		game.cancel_structure(second)
		game.advance(0.5)
		check(not stopped.is_equal_approx(at) and carrier.position.is_equal_approx(stopped)
				and game.is_idle(carrier), "Cancelling stops unnecessary clearance")

	# A queued second farm covers the first farm's southern exit. Stopping
	# the general's march must still let him clear both foundations.
	stock.amounts.wood = 200
	for i in crowd.size():
		crowd[i].position = region.cell_center(Vector2i(32 + i, 56))
	general.position = region.cell_center(Vector2i(33, 49))
	var north := game.build("farm", 0, at, workers)
	var south := game.build("farm", 0, region.cell_center(Vector2i(34, 54)), workers, true)
	check(north != null and south != null, "Adjacent orders can reuse a pending exit")
	if north != null and south != null:
		check(south.covers(Rect2i(33, 50, 1, 1)), "Second foundation overlaps the first exit")
		game.command(general, destination)
		general.clear_orders()
		game.advance(3.0)
		var landing := region.world_to_cell(general.position)
		check(region.is_open(landing) and general.clearing_site == null and general.orders.is_empty()
				and workers[0].orders.size() == 2, "Stop preserves clearance and queued construction")
