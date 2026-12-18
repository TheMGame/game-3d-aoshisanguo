class_name RtsEconomy
extends RefCounted

const SUPPLY_SIZE := 20
const Harvest := preload("res://scripts/rts/map/harvest_step.gd")
const Production := preload("res://scripts/rts/economy/production_step.gd")
const FelledTree := preload("res://scripts/rts/map/felled_tree.gd")
const MISSING := Vector2i(-1, -1)
const SANDBOX_ROUTE := [Vector2i(1, -1), Vector2i.ZERO, Vector2i(-1, 1), Vector2i.ZERO]
# 43a480 scans ten positions inside MODEL-036, starting two cells to
# the right and one down from the top left corner of its 6 x 3 mask.
const FIELD_STANDS := [Vector2i(2, 0), Vector2i(3, 0),
		Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1), Vector2i(5, 1),
		Vector2i(2, 2), Vector2i(3, 2)]
const FIELD_ACTIONS := ["hoe_till", "sow", "sow", "harvest"]

var game: RtsMatch
var builders: Dictionary = {}
var work_hp: Dictionary[RtsStructure, int] = {}
var _build_phase := 0
var _supply_clock := 0.0
var _plot_offsets: Array[Vector2i] = []
var _field_rng := RandomNumberGenerator.new()


func _init(match_game: RtsMatch) -> void:
	game = match_game
	_field_rng.seed = game.opening_seed


func gather(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var tree := order.target as WoodSource
	var exhausted := not is_instance_valid(tree) or tree.remaining <= 0
	if unit.cargo_material > 0 and (exhausted or unit.cargo_material >= unit.carry_capacity()
			or unit.material_kind != tree.resource_kind):
		_deliver(unit, delta)
		return
	if exhausted:
		if order.option == "iron" and not unit.leave_mine(delta):
			return
		# A depleted shaft ends the order. A forest can be worked tree by tree.
		if unit.orders.size() > 1 or order.option == "iron":
			unit.finish_order()
			return
		tree = _nearest_source(unit, order.option, order.point)
		if tree == null:
			unit.finish_order()
			return
		_retarget(unit, order, tree)
	var region := game.maps[unit.map_index]
	order.option = tree.resource_kind
	var wood := tree.resource_kind == "wood"
	unit.intent = "伐木" if wood else "采铁"
	var goal := game.work_position(unit, tree.work_area(region))
	if goal == MISSING:
		# A click can land on a tree surrounded by other trunks. Work inward
		# from the closest reachable edge of that forest.
		var nearby := _nearest_source(unit, order.option, tree.position)
		if nearby == null:
			game.blocked(unit)
		else:
			_retarget(unit, order, nearby)
		return
	var result := unit.walk(region, goal, delta)
	if result == RtsUnit.Walk.BLOCKED:
		unit.reset_path()
	if result != RtsUnit.Walk.ARRIVED:
		return
	if wood:
		unit.face(tree.work_point())
		# A diagonal navigation contact can leave the blade half a tile
		# short. Close the last gap within the reserved cell.
		var foot := tree.position.direction_to(unit.position)
		foot.y = 0.0
		var reach := maxf(0.76, 1.24 * unit.display_scale)
		var stance := region.surface_position(tree.position + foot.normalized() * reach)
		if unit.position.distance_to(stance) > 0.005:
			unit.position = unit.position.move_toward(stance, unit.travel_speed() * delta)
			unit.play("walk")
			return
		if unit.cutting_tree != tree:
			unit.cutting_tree = tree
			tree.show_cutter(unit, true)
		unit.play("chop_tree_2")
	elif unit.enter_mine(tree, delta):
		unit.face(tree.work_point())
		unit.play("shovel_swing")
	if not wood and tree.mine != null:
		tree.mine.advance_gallery(game.elapsed)
	# Preserve the original sandbox mission's configured time per full load.
	# Multi03 uses the same estimated dispatch interval as its recruitment clock.
	var interval := float(game.config.get("harvest_step_seconds", 0.0))
	if interval <= 0:
		interval = float(game.config.wood_job_seconds) / (24 * (26 if wood else 101))
	unit.harvest_clock += delta
	while unit.harvest_clock + 0.0000001 >= interval:
		unit.harvest_clock -= interval
		var status := extract_one_step(unit, tree)
		if status not in ["working", "harvested"] or tree.remaining == 0 or unit.cargo_material >= unit.carry_capacity():
			if wood and unit.cargo_material >= unit.carry_capacity():
				# Wood checks full capacity at the start of the *next* dispatch.
				unit.return_delay = maxf(0.0, interval - unit.harvest_clock)
			unit.harvest_clock = 0.0
			unit.reset_path()
			break


func _retarget(unit: RtsUnit, order: RtsOrder, tree: WoodSource) -> void:
	order.target = tree
	order.point = tree.position
	unit.reset_path()
	unit.work_time = 0.0
	unit.harvest_clock = 0.0
	unit.swing_steps = 0
	unit.felling = false


# Manual debugger and live game both use the recovered progress/XP boundaries.
func extract_one_step(unit: RtsUnit, tree: WoodSource) -> String:
	# 425280, 43fce0, 425370. Five cuts are shared by the loggers at this
	# tree. Only the time since the last cut belongs to the individual.
	if tree.resource_kind == "wood" and tree.remaining > 0 and tree.felling_hits > 0:
		unit.felling = true
		if unit.swing_steps < Harvest.CUT_STEPS - 1:
			unit.swing_steps += 1
		else:
			unit.swing_steps = 0
			tree.felling_hits -= 1
			if tree.felling_hits == 0:
				FelledTree.new().fell(game, tree, unit.position)
		return "working"
	unit.swing_steps = 0
	if unit.felling:
		# The first state-2 dispatch after the fall switches to state 8.
		unit.felling = false
		return "working"
	var result := Harvest.step(tree.resource_kind, unit.labor_level, unit.labor_xp,
			unit.cargo_material, unit.carry_capacity(), tree.remaining, int(unit.work_time))
	unit.work_time = result.progress
	unit.labor_level = result.level
	unit.labor_xp = result.xp
	if result.taken:
		tree.harvest(result.taken)
		unit.material_kind = tree.resource_kind
		unit.cargo_material = result.cargo
	return result.status


func return_order(unit: RtsUnit) -> RtsOrder:
	# Outside the city the point is only used to choose a gate. Select the
	# nearest reachable receiver after the worker enters the home map.
	var depot := game.first_building("arch", unit.home_city, unit.side)
	if depot == null:
		depot = game.first_building("warehouse", unit.home_city, unit.side)
	if depot == null:
		return null
	return RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, unit.home_city, depot.position, depot, "nearest")


func _end_after_load(unit: RtsUnit, order: RtsOrder) -> bool:
	if order.kind != RtsOrder.Kind.GATHER:
		return order.kind == RtsOrder.Kind.RETURN_MATERIAL
	var source := order.target as WoodSource
	return unit.orders.size() > 1 or (order.option == "iron" and (not is_instance_valid(source) or source.remaining <= 0))


func _deliver(unit: RtsUnit, delta: float) -> void:
	if unit.return_delay > 0.0:
		var wait := minf(unit.return_delay, delta)
		unit.return_delay -= wait
		delta -= wait
		if delta <= 0.0:
			return
	if unit.indoors and not unit.exit_facility(delta):
		return
	var order := unit.orders[0]
	if unit.home_city != unit.map_index:
		if not unit.leave_mine(delta):
			return
		var trip := return_order(unit)
		if trip == null:
			unit.finish_order()
			game.notice.emit("本城没有可交货的牌楼或仓库。")
			return
		if _end_after_load(unit, order):
			unit.orders.pop_front()
		unit.orders.push_front(trip)
		unit.reset_path()
		return
	var manual := order.kind == RtsOrder.Kind.RETURN_MATERIAL and order.option != "nearest"
	var requested := order.target as RtsStructure if manual else null
	if unit.cargo_material <= 0 or (manual and not _valid_store(unit, requested)):
		unit.finish_order()
		return
	var region := game.maps[unit.map_index]
	unit.indoors = false
	unit.clear_interior_visual()
	unit.visible = unit.side == 0 or region.can_see(unit.position)
	unit.intent = "运送物资"
	var store := unit.delivery_target
	if not _valid_store(unit, store) or not region.is_open(unit.approach_goal):
		unit.reset_path()
		for candidate in ([requested] if requested != null else _stores(unit)):
			if not _valid_store(unit, candidate):
				continue
			var contact := _delivery_cell(region, unit.position, candidate)
			if contact != MISSING:
				unit.delivery_target = candidate
				unit.approach_goal = contact
				unit.play("carry_walk")
				if candidate.kind == "arch" and candidate.entrance != null:
					unit.delivery_gate = _front_gate(region, unit.position, candidate.entrance, contact)
				break
	if unit.delivery_target == null:
		unit.finish_order()
		game.notice.emit("没有可到达的牌楼或仓库，物资仍在民夫身上。")
		return
	if unit.delivery_gate != MISSING:
		var approach := unit.walk(region, unit.delivery_gate, delta)
		unit.leave_mine(delta)
		if approach != RtsUnit.Walk.MOVING:
			unit.delivery_gate = MISSING
		return
	var result := unit.walk(region, unit.approach_goal, delta)
	unit.leave_mine(delta)
	if result == RtsUnit.Walk.BLOCKED:
		unit.reset_path()
		return
	if result != RtsUnit.Walk.ARRIVED:
		return
	if not unit.unload(delta):
		return
	var stock := game.stocks[unit.home_city]
	var key := unit.material_kind
	stock.amounts[key] = mini(65535, stock.count(key) + unit.cargo_material)
	if key not in ["wood", "iron"] and not game.config.has("harvest_step_seconds"):
		unit.gain_labor(unit.cargo_material)
	unit.cargo_material = 0
	unit.reset_path()
	unit.play("idle")
	if _end_after_load(unit, order):
		unit.finish_order()


func _valid_store(unit: RtsUnit, item: RtsStructure) -> bool:
	return is_instance_valid(item) and not item.destroyed and item.map_index == unit.map_index \
			and item.map_index == unit.home_city and item.side == unit.side and item.kind in ["arch", "warehouse"] and item.is_complete()


func _stores(unit: RtsUnit) -> Array[RtsStructure]:
	var stores: Array[RtsStructure] = []
	for item in game.structures:
		if _valid_store(unit, item):
			stores.append(item)
	var region := game.maps[unit.map_index]
	var start := region.world_to_cell(unit.position)
	stores.sort_custom(func(a: RtsStructure, b: RtsStructure):
		var da := (region.world_to_cell(a.position) - start).abs()
		var db := (region.world_to_cell(b.position) - start).abs()
		if da.x + da.y == db.x + db.y:
			return a.kind == "warehouse" and b.kind == "arch"
		return da.x + da.y < db.x + db.y)
	return stores


func _front_gate(region: RtsRegion, origin: Vector3, access: RtsBuildingAccess, hall: Vector2i) -> Vector2i:
	var start := access.world_to_model * origin
	if start.x > -0.52 and absf(start.z) < 0.12 and start.x < 0.247:
		return MISSING
	# Approach from outside the pillars, even when a shorter path exists
	# into the paved courtyard from the side.
	var gate := region.world_to_cell(access.model_to_world * Vector3(-0.62, 0, 0))
	if region.is_open(gate) and not region.route(origin, gate).is_empty() and not region.route(region.cell_center(gate), hall).is_empty():
		return gate
	return MISSING


func _delivery_cell(region: RtsRegion, origin: Vector3, store: RtsStructure) -> Vector2i:
	if store.kind == "arch" and store.entrance != null:
		# Walk up the steps onto the hall floor. A perimeter contact can be on
		# the wrong side of the wall, even when close to the building anchor.
		var access := store.entrance
		var center := region.world_to_cell(access.model_to_world * Vector3(0.09, 0.022, 0))
		var hall: Array[Vector2i] = []
		var busy: Array[Vector2i] = []
		for other in game.units:
			if other.delivery_target == store:
				busy.append(other.approach_goal)
		for y in range(-3, 4):
			for x in range(-3, 4):
				var goal := center + Vector2i(x, y)
				if not region.is_open(goal):
					continue
				var local := access.world_to_model * region.cell_center(goal)
				if local.x >= 0.0 and local.x <= 0.18 and absf(local.z) < 0.12:
					hall.append(goal)
		hall.sort_custom(func(a: Vector2i, b: Vector2i):
			if busy.has(a) != busy.has(b):
				return not busy.has(a)
			return a.distance_squared_to(center) < b.distance_squared_to(center))
		for goal in hall:
			if not region.route(origin, goal).is_empty():
				return goal
		return MISSING
	if not store.data.has("rows"):
		return region.reachable_contact(store.occupied, origin)
	# City handoff accepts cells within four steps of the anchor contact, or
	# touching a J cell of the receiving mask. This includes the arch passage.
	var anchor := region.world_to_cell(store.position)
	var contact := anchor + (Vector2i(-1, -1) if store.kind == "arch" else Vector2i(-2, 0))
	var options: Dictionary[Vector2i, bool] = {}
	for y in range(-4, 5):
		for x in range(-4, 5):
			if absi(x) + absi(y) < 5:
				options[contact + Vector2i(x, y)] = true
	for y in store.data.rows.size():
		var row: String = store.data.rows[y]
		for x in row.length():
			if row[x] == "J":
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						options[store.occupied.position + Vector2i(x + dx, y + dy)] = true
	var start := region.world_to_cell(origin)
	var cells := options.keys().filter(func(cell): return region.is_open(cell))
	cells.sort_custom(func(a: Vector2i, b: Vector2i): return a.distance_squared_to(start) < b.distance_squared_to(start))
	for cell: Vector2i in cells:
		if not region.route(origin, cell).is_empty():
			return cell
	return MISSING


func _nearest_source(unit: RtsUnit, resource: String, search_from := Vector3.INF) -> WoodSource:
	var region := game.maps[unit.map_index]
	if not search_from.is_finite():
		search_from = unit.position
	var candidates: Array[WoodSource] = []
	for child in region.wood_sources.get_children():
		var tree := child as WoodSource
		if tree.resource_kind == resource and tree.remaining > 0:
			candidates.append(tree)
	candidates.sort_custom(func(a: WoodSource, b: WoodSource):
		return a.position.distance_squared_to(search_from) < b.position.distance_squared_to(search_from))
	for tree in candidates:
		if region.reachable_contact(tree.work_area(region), unit.position) != MISSING:
			return tree
	return null


func reserve_job(item: RtsStructure, unit: RtsUnit) -> void:
	# Only the older single-player scenario starts its workshop hands on food.
	var idle := item.kind == "farm" or game.config.has("skirmish")
	item.reserved_jobs[unit] = "" if idle else "food"
	unit.resting = idle
	unit.assigned = item
	unit.intent = "前往" + str(item.data.label)


func facility(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var item := _valid_structure(order, unit)
	var farm := order.kind == RtsOrder.Kind.FARM
	unit.farm_working = false
	if item == null or not item.is_complete() or item.kind != ("farm" if farm else "workshop"):
		unit.finish_order()
		return
	if unit.cargo_material > 0 and (not unit.collecting_plot or unit.resting):
		unit.collecting_plot = false
		_deliver(unit, delta)
		return
	if unit.assigned != item:
		if item.reserved_jobs.size() >= int(game.config.facility_capacity):
			unit.finish_order()
			game.notice.emit("%s的工位已满。" % item.data.label)
			return
		reserve_job(item, unit)
	var job: String = item.reserved_jobs[unit]
	var stock := game.stocks[item.map_index]
	if not unit.entered_facility or unit.resting or not farm:
		if not unit.indoors:
			unit.intent = "前往" + str(item.data.label)
			if not _approach_facility(unit, item, delta):
				return
			unit.indoors = true
			item.facility_started = true
		if not unit.enter_facility(item, item.reserved_jobs.keys().find(unit), delta, unit.side == 0 or game.maps[item.map_index].can_see(item.position)):
			return
		unit.entered_facility = true
		if unit.resting:
			unit.intent = "待命" if job.is_empty() else "休工"
			return
	var interval := float(game.config.get("harvest_step_seconds", 0.0))
	var seconds := 1.0
	if interval <= 0.0:
		seconds = float(game.config.farm_seconds if farm else game.config.workshop_seconds)
	if farm:
		if not _work_plot(item, unit, job, delta, unit.work_time / seconds, interval > 0.0):
			return
	else:
		# 44d540 settles at the end of a batch. Only 44df00 polls for
		# supplies between failed batches. An interrupted batch loses its work.
		var need_grain := stock.count("grain") < (3 if job == "food" else 1)
		if (interval <= 0 or unit.waiting_material) and (need_grain or (job == "food" and stock.count("meat") == 0)):
			unit.processing_goods = false
			unit.intent = "缺谷物" if need_grain else "缺生肉"
			unit.play("idle")
			return
		unit.waiting_material = false
		unit.process_goods(job)
	unit.intent = {"grain": "种植", "meat": "养猪", "food": "制粮", "wine": "酿酒"}[job]
	if interval > 0.0:
		_produce(item, unit, job, delta, interval)
		return
	# The separate sandbox mission defines seconds per completed load.
	unit.work_time = minf(seconds, unit.work_time + delta)
	if job == "grain":
		item.crop_progress(unit.plot_index, unit.work_time / seconds)
	if unit.work_time < seconds:
		return
	var amount := unit.carry_capacity()
	match job:
		"meat":
			stock.add("grain", -1)
		"food", "wine":
			amount = Production.process_batch(unit, job, stock)
	unit.farm_working = false
	unit.processing_goods = false
	if job == "grain":
		item.crop_progress(unit.plot_index, 0.0)
	unit.material_kind = job
	unit.cargo_material = amount
	unit.reset_path()
	unit.work_time = 0.0


func _produce(item: RtsStructure, unit: RtsUnit, job: String, delta: float, interval: float) -> void:
	unit.harvest_clock += delta
	while unit.harvest_clock + 0.0000001 >= interval:
		unit.harvest_clock -= interval
		unit.work_time += interval
		if item.kind == "workshop":
			if not Production.workshop(unit):
				continue
			unit.material_kind = job
			unit.cargo_material = Production.process_batch(unit, job, game.stocks[item.map_index])
			if unit.cargo_material == 0:
				unit.processing_goods = false
				unit.reset_production()
				unit.waiting_material = true
				unit.intent = "缺谷物" if game.stocks[item.map_index].count("grain") < (3 if job == "food" else 1) else "缺生肉"
				unit.play("idle")
				return
			unit.gain_labor(unit.cargo_material)
			unit.processing_goods = false
		else:
			var plot := item.plots[unit.plot_index]
			if job == "grain":
				if unit.field_steps >= Production.FIELD_WORK_STEPS:
					unit.field_steps = 0
					unit.field_stand = MISSING
					unit.field_action = ""
					unit.harvest_clock = 0.0
					return
				unit.field_steps += 1
			if not Production.farm(unit, plot):
				continue
			_show_plot(item, unit.plot_index)
			if unit.cargo_material == 0 or unit.collecting_plot:
				continue
			if plot.remaining == 0:
				# 428970/428a60 count down the stubble. Empty pens advance
				# groups 2, 3 and 4 on the last tick of each frame (427610).
				plot.retire_at = game.elapsed + (4000 if job == "grain" else 199 + 299 + 499) * interval
				unit.plot_index = -1
				unit.entered_facility = false
			unit.farm_working = false
		var check_full := job == "meat" and unit.plot_index >= 0 and unit.cargo_material >= unit.carry_capacity()
		var delay := maxf(0.0, interval - unit.harvest_clock) if check_full else 0.0
		unit.reset_path()
		unit.reset_production()
		unit.return_delay = delay
		return


func _show_plot(item: RtsStructure, index: int) -> void:
	var plot := item.plots[index]
	var growth := Production.maturity(plot)
	if plot.job == "grain":
		item.crop_progress(index, growth, 4000 if plot.ready and plot.remaining == 0 else -1)
	else:
		plot.yard.set_stock(growth, plot.ready, float(plot.remaining) / float(plot.capacity))


func retire_plots(item: RtsStructure) -> void:
	for i in range(item.plots.size() - 1, -1, -1):
		var plot := item.plots[i]
		if plot.retire_at < 0.0:
			if plot.job == "meat":
				plot.yard.feed(game.elapsed - plot.get("created_at", 0.0))
			continue
		if plot.retire_at > game.elapsed:
			var steps_left := roundi((plot.retire_at - game.elapsed) / float(game.config.harvest_step_seconds))
			if plot.job == "meat":
				plot.yard.retire(steps_left)
			else:
				item.crop_progress(i, 1.0, steps_left)
			continue
		var map := game.maps[item.map_index]
		map.reserve_plot(plot.cells, -1)
		if plot.job == "meat":
			map.occupy(plot.cells.grow(-1), -1)
		else:
			plot.grown.queue_free()
		plot.base.queue_free()
		item.plots.remove_at(i)
		for worker: RtsUnit in item.reserved_jobs:
			if worker.plot_index > i:
				worker.plot_index -= 1


func _choose_stand(region: RtsRegion, cells: Rect2i) -> Vector2i:
	var open: Array[Vector2i] = []
	for offset: Vector2i in FIELD_STANDS:
		if region.is_open(cells.position + offset):
			open.append(cells.position + offset)
	return MISSING if open.is_empty() else open[_field_rng.randi() % open.size()]


func _work_plot(item: RtsStructure, unit: RtsUnit, job: String, delta: float, progress: float, stepped: bool) -> bool:
	if unit.plot_index < 0:
		unit.plot_retry -= delta
		if unit.plot_retry > 0.0:
			return false
		unit.plot_index = _reserve_plot(item, unit, job)
		if unit.plot_index < 0:
			var short := game.stocks[item.map_index].count("wood") < 40
			var reason := "缺木材" if short else "缺空地"
			if unit.intent != reason:
				game.notice.emit("开辟田地或猪圈需要 40 木材。" if short else "农场周围没有合适的空地。")
			unit.intent = reason
			unit.plot_retry = 1.0
			unit.play("idle")
			return false
	if unit.indoors:
		if not unit.exit_facility(delta):
			return false
		unit.indoors = false
		unit.clear_interior_visual()
		unit.show()
	var cells: Rect2i = item.plots[unit.plot_index].cells
	var region := game.maps[item.map_index]
	if job == "grain":
		unit.intent = "前往田地"
		var row := mini(3, int(progress * 4.0))
		var goal: Vector2i = cells.get_center() + SANDBOX_ROUTE[row]
		if stepped:
			if unit.field_stand == MISSING or not region.is_open(unit.field_stand):
				unit.field_stand = _choose_stand(region, cells)
				if unit.field_stand == MISSING:
					unit.play("idle")
					return false
			goal = unit.field_stand
		var result := unit.walk(region, goal, delta)
		if result == RtsUnit.Walk.BLOCKED:
			game.blocked(unit)
		if result != RtsUnit.Walk.ARRIVED:
			return false
		if stepped:
			# 439c50 selects sprite 17 or 18 on reaching each stand, including
			# mature rows. The latter still uses the long hoe at 05:09.
			if unit.field_action.is_empty():
				unit.field_action = "hoe_till" if _field_rng.randi() % 2 == 0 else "harvest"
			var heading := Vector3(-1, 0, 1) if unit.field_action == "hoe_till" else Vector3(1, 0, -1)
			unit.face(unit.position + heading)
			unit.work_field(unit.field_action)
		else:
			unit.face(unit.position + (Vector3(1, 0, -1) if row >= 2 else Vector3(-1, 0, 1)))
			unit.play(FIELD_ACTIONS[row])
	else:
		unit.intent = "前往猪圈"
		var shed := cells.grow(-1)
		if unit.approach_area != shed:
			var cell := cells.end - Vector2i(2, 1)
			if region.is_open(cell) and not region.route(unit.position, cell).is_empty():
				unit.approach_area = shed
				unit.approach_goal = cell
		if not game.approach(unit, shed, delta):
			return false
		var pen := item.plots[unit.plot_index]
		unit.face(pen.base.to_global(Vector3(-1.78, 0, -0.46)))
		if not stepped and game.stocks[item.map_index].count("grain") == 0:
			unit.intent = "缺谷物"
			unit.play("idle")
			return false
		unit.feed_hogs(cells.size.x)
	unit.farm_working = true
	return true


func _reserve_plot(item: RtsStructure, worker: RtsUnit, job: String) -> int:
	for i in item.plots.size():
		if item.plots[i].job != job or item.plots[i].retire_at >= 0.0:
			continue
		var taken := false
		for other: RtsUnit in item.reserved_jobs:
			if other != worker and other.plot_index == i:
				taken = true
				break
		if not taken:
			return i
	var stock := game.stocks[item.map_index]
	if stock.count("wood") < 40:
		return -1
	var map := game.maps[item.map_index]
	var home := item.occupied.get_center()
	if _plot_offsets.is_empty():
		for z in range(-13, 14):
			for x in range(-14, 15):
				_plot_offsets.append(Vector2i(x, z))
		var preferred := Vector2i(4, -2)
		_plot_offsets.sort_custom(func(a: Vector2i, b: Vector2i): return a.distance_squared_to(preferred) < b.distance_squared_to(preferred))
	var sizes := [Vector2i(7, 7), Vector2i(5, 5)]
	if job == "grain":
		sizes = [RtsRegion.FIELD_SIZE] if game.config.has("harvest_step_seconds") else [Vector2i(5, 5), Vector2i(4, 4)]
	for size: Vector2i in sizes:
		for offset in _plot_offsets:
			var center := home + offset
			var cells := Rect2i(center - size / 2, size)
			if not _plot_fits(item, map, cells):
				continue
			if job == "grain":
				if map.route(worker.position, center).is_empty():
					continue
			else:
				# Keep an open lane for the stockman along the feed trough.
				var shed := cells.grow(-1)
				map.occupy(shed, 1)
				if map.reachable_contact(shed, worker.position) == Vector2i(-1, -1):
					map.occupy(shed, -1)
					continue
			map.reserve_plot(cells, 1)
			stock.add("wood", -40)
			var midpoint := Vector2(cells.position) + Vector2(cells.size) * 0.5
			item.add_plot(job, cells, map.surface_position(Vector3(midpoint.x, 0, midpoint.y)))
			item.plots.back().created_at = game.elapsed
			if game.config.has("harvest_step_seconds"):
				_show_plot(item, item.plots.size() - 1)
			return item.plots.size() - 1
	return -1


func _plot_fits(item: RtsStructure, map: RtsRegion, cells: Rect2i) -> bool:
	for area in map.plot_areas(cells):
		if area.intersects(item.occupied) or not map.is_free(area) or _overlaps_site(item.map_index, area):
			return false
	return true


func _overlaps_site(index: int, cells: Rect2i) -> bool:
	if game.obstructs_passage(index, cells):
		return true
	for building in game.structures:
		if building.map_index == index and not building.destroyed and building.occupied.intersects(cells):
			return true
	for other in game.units:
		if other.map_index == index and other.alive and cells.has_point(game.maps[index].world_to_cell(other.position)):
			return true
	return false


func _approach_facility(unit: RtsUnit, item: RtsStructure, delta: float) -> bool:
	if unit.approach_area != item.occupied and item.data.asset in ["farm", "workshop_yard"]:
		var region := game.maps[item.map_index]
		var gate := Vector3(-4.7, 0, 2.5) if item.kind == "farm" else Vector3(-0.18, 0, -0.51)
		var door := item._model.to_global(gate)
		var cell := region.nearest_open(door, door)
		if item.occupied.grow(1).has_point(cell) and region.is_open(cell) and not region.route(unit.position, cell).is_empty():
			unit.approach_area = item.occupied
			unit.approach_goal = cell
	return game.approach(unit, item.occupied, delta, item.areas)


func assign_farm_job(item: RtsStructure, unit: RtsUnit, job: String) -> void:
	if item.kind == "farm" and job in ["grain", "meat"]:
		assign_job(item, unit, job)


func assign_job(item: RtsStructure, unit: RtsUnit, job: String) -> void:
	if game.paused or game.finished or not item.reserved_jobs.has(unit):
		return
	var valid := ["", "grain", "meat"] if item.kind == "farm" else ["", "food", "wine"]
	if job not in valid:
		return
	if item.reserved_jobs[unit] != job:
		if not game.config.has("harvest_step_seconds"):
			item.crop_progress(unit.plot_index, 0.0)
		if item.kind == "farm" and not unit.indoors:
			unit.entered_facility = false
		unit.plot_index = -1
		unit.plot_retry = 0.0
		unit.reset_production()
	item.reserved_jobs[unit] = job
	unit.resting = job.is_empty()
	unit.farm_working = false
	unit.processing_goods = false
	unit.reset_path()


func toggle_rest(item: RtsStructure, unit: RtsUnit) -> void:
	if game.paused or game.finished or not item.reserved_jobs.has(unit):
		return
	if item.reserved_jobs[unit] == "":
		return
	unit.farm_working = false
	unit.processing_goods = false
	unit.resting = not unit.resting
	unit.reset_path()
	unit.play("idle")


func switch_job(item: RtsStructure, unit: RtsUnit) -> void:
	if item.kind == "workshop" and item.reserved_jobs.has(unit):
		assign_job(item, unit, "wine" if item.reserved_jobs[unit] == "food" else "food")


func advance_work_clock() -> void:
	builders.clear()
	work_hp.clear()
	_build_phase = (_build_phase + 1) % 26


func build_work(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var item := _valid_structure(order, unit)
	var repairing := order.kind == RtsOrder.Kind.REPAIR
	if item == null or item.is_complete() != repairing or (repairing and item.health >= item.data.hp):
		unit.finish_order()
		return
	unit.intent = "修理" if repairing else "施工作业"
	if game.approach(unit, item.occupied, delta, item.areas):
		unit.face(item.position)
		unit.play("kneel_hammer")
		if not game.config.has("harvest_step_seconds"):
			builders[item] = int(builders.get(item, 0)) + 1
		elif repairing:
			# Repairs use a private counter (447a50).
			unit.labor_progress += 1
			if unit.labor_progress >= 31:
				unit.labor_progress = 0
				var hp := 20 if item.data.get("class_index", 0) in [0x26, 0x34] else 50
				work_hp[item] = work_hp.get(item, 0) + hp
		elif _build_phase == 0:
			# 434750 samples the shared 471520 counter. Each worker in
			# position contributes once, independently of the hammer clip.
			work_hp[item] = work_hp.get(item, 0) + (unit.labor_level + 1) * 25


func train(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var item := _valid_structure(order, unit)
	if item == null or not item.is_complete() or not item.data.has("trains") or item.data.trains != order.option:
		unit.finish_order()
		return
	unit.intent = "前往兵营"
	if not game.approach(unit, item.occupied, delta):
		return
	var definition: Dictionary = game.config.units[order.option]
	var cost: Dictionary = definition.cost
	if item.queue.size() >= 8:
		unit.intent = "等待兵营空位"
		unit.play("idle")
		return
	if not game.pay(item.map_index, cost):
		unit.intent = "等待训练资源"
		unit.play("idle")
		return
	item.queue.append({"unit": unit, "kind": order.option, "remaining": float(definition.seconds), "cost": cost})
	unit.finish_order()
	unit.in_training = true
	unit.show_interior_visual(item, item.queue.size() - 1, unit.side == 0 or game.maps[item.map_index].can_see(item.position))


func transport(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var item := _valid_structure(order, unit)
	if item == null or not item.is_complete():
		unit.finish_order()
		return
	unit.intent = "装粮" if order.kind == RtsOrder.Kind.LOAD_FOOD else "向行营卸粮"
	if not game.approach(unit, item.occupied, delta):
		return
	if order.kind == RtsOrder.Kind.LOAD_FOOD and item.kind == "warehouse":
		var loaded := mini(SUPPLY_SIZE - unit.cargo_food, game.stocks[item.map_index].count("food"))
		game.stocks[item.map_index].add("food", -loaded)
		unit.cargo_food += loaded
		game.notice.emit("民夫装载 %d 食物。" % loaded)
	elif item.kind == "camp":
		item.food_stock += unit.cargo_food
		unit.cargo_food = 0
		game.notice.emit("行营现有 %d 食物。" % item.food_stock)
	unit.finish_order()


func _valid_structure(order: RtsOrder, unit: RtsUnit) -> RtsStructure:
	var item := order.target as RtsStructure
	return item if is_instance_valid(item) and not item.destroyed and item.side == unit.side else null


func tick_supply(delta: float) -> void:
	_supply_clock += delta
	if _supply_clock < 30.0:
		return
	_supply_clock -= 30.0
	for unit in game.units:
		if not unit.alive or unit.in_training or unit.side != 0 or unit.kind == "worker":
			continue
		if unit.health >= float(unit.data.hp):
			unit.hungry = false
			continue
		var fed := false
		if unit.map_index == 0:
			fed = game.stocks[0].pay({"food": 1})
		else:
			var camp := game.first_building("camp", unit.map_index, 0)
			if camp != null and camp.position.distance_to(unit.position) <= 26.0 and camp.food_stock > 0:
				camp.food_stock -= 1
				fed = true
		unit.hungry = not fed
		if fed:
			unit.health = minf(float(unit.data.hp), unit.health + 12.0)
