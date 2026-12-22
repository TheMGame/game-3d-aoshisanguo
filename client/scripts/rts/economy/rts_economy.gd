class_name RtsEconomy
extends RefCounted

const AiRules := preload("res://scripts/sim/skirmish_ai_rules.gd")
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
var _contact_time := -1.0
var _contacts: Array[Dictionary] = []


func _init(match_game: RtsMatch) -> void:
	game = match_game
	_field_rng.seed = game.opening_seed
	# Sort the farm's search order before workers can request their first plots.
	for z in range(-13, 14):
		for x in range(-14, 15):
			_plot_offsets.append(Vector2i(x, z))
	var preferred := Vector2i(4, -2)
	_plot_offsets.sort_custom(func(a: Vector2i, b: Vector2i): return a.distance_squared_to(preferred) < b.distance_squared_to(preferred))


# 0x429E60. A neutral village already has a changing population. Keep it
# through a transfer and start using the tax rate on the next update.
func advance_village_population(item: RtsStructure) -> void:
	var roll := _field_rng.randi()
	var change: int
	if item.side < 0:
		var step := floori(item.villagers / 500.0)
		change = step if roll % 10 < 7 else -step
	else:
		var fluctuation: int = [0, 3, -3][roll % 3]
		var losses := floori(item.villagers * item.village_hits / 1000.0)
		change = 2 * (50 - item.tax_rate - fluctuation) - losses
	item.villagers = clampi(item.villagers + change, 500, 40000)
	item.village_hits = 0


# One index per simulation step, shared by work sites, resource nodes and depots.
# Rebuild from actual orders so cancellation, death and old saves with duplicate
# goals need no separate reservation lifecycle. The first claimant keeps its spot.
func contacts(index: int) -> Dictionary[Vector2i, RtsUnit]:
	if _contact_time != game.elapsed:
		_contact_time = game.elapsed
		while _contacts.size() < game.maps.size():
			var cells: Dictionary[Vector2i, RtsUnit] = {}
			_contacts.append(cells)
		for slots in _contacts:
			slots.clear()
		for other in game.units:
			if not other.alive or other.in_training or other.indoors or other.garrison_gate != null:
				continue
			var goal := MISSING
			if other.clearing_site != null:
				goal = other.clearance_cell(game.maps[other.map_index])
			elif other.delivery_target != null or other.approach_area.has_area():
				goal = other.approach_goal
			elif other.field_stand != MISSING:
				goal = other.field_stand
			elif other.work_retry_at > 0.0:
				goal = other._goal
			if goal != MISSING:
				_contacts[other.map_index].get_or_add(goal, other)
	return _contacts[index]


# Stand back from a busy contact, preferably one step to the side of the
# approach. A waiting route is never a work or delivery reservation.
func standby(unit: RtsUnit, contact: Vector2i, taken: Dictionary[Vector2i, RtsUnit]) -> Vector2i:
	var region := game.maps[unit.map_index]
	var previous := unit._goal if unit.work_retry_at > 0.0 else MISSING
	var reuse: bool = region.is_open(previous) and taken.get(previous) == unit
	if not reuse:
		unit.reset_path()
	unit.work_retry_at = game.elapsed + 0.24 + float(unit.get_index() % 7) * Harvest.STEP_SECONDS
	if reuse:
		return previous
	var path := region.route(unit.position, contact)
	# Only inspect the final approach, even on long routes across the city.
	for i in range(path.size() - 3, maxi(-1, path.size() - 15), -1):
		var here := path[i]
		var forward := path[i + 1] - here
		var right := Vector2i(-forward.y, forward.x)
		for cell: Vector2i in [here + right, here - right, here + right * 2, here - right * 2]:
			# Keep the through lane and the edge of the building free.
			if taken.has(cell) or path.has(cell) or cell.distance_squared_to(contact) < 4:
				continue
			if not region.is_free(Rect2i(cell - Vector2i.ONE, Vector2i(3, 3))) or region.route(unit.position, cell).is_empty():
				continue
			taken[cell] = unit
			return cell
	return MISSING


func wait_turn(unit: RtsUnit, goal: Vector2i, delta: float) -> void:
	unit.intent = "等候空位"
	if goal == MISSING or unit.walk(game.maps[unit.map_index], goal, delta) != RtsUnit.Walk.MOVING:
		unit.play("idle")


func gather(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var tree := order.target as WoodSource
	var exhausted := not is_instance_valid(tree) or tree.remaining <= 0
	if not exhausted and unit.cargo_material > 0 and unit.material_kind != tree.resource_kind and game.config.has("harvest_step_seconds"):
		unit.discard_load()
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
	if unit.work_retry_at > 0.0:
		wait_turn(unit, goal, delta)
		return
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
		if unit.position.distance_to(stance) > 0.005 and region.crowd.is_free(unit, stance):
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


func _leave_facility(unit: RtsUnit, delta: float) -> bool:
	if not unit.exit_facility(delta):
		return false
	var crowd := game.maps[unit.map_index].crowd
	# Indoor paths share a doorway. Let the previous worker clear it before
	# joining the ground simulation. A guard camped outside must not trap the
	# entire crew, so after a short wait let the normal overlap solver take over.
	var through_door := not unit._station_lane.is_empty()
	if through_door and not crowd.is_free(unit, unit.position):
		if unit.work_retry_at == 0.0:
			unit.work_retry_at = game.elapsed + 0.6
		if game.elapsed < unit.work_retry_at:
			unit.play("idle")
			return false
	unit.work_retry_at = 0.0
	unit.indoors = false
	unit.clear_interior_visual()
	if through_door:
		unit.crowd_last = Vector2.INF
		crowd.add(unit)
	return true


func _deliver(unit: RtsUnit, delta: float) -> void:
	if unit.return_delay > 0.0:
		var wait := minf(unit.return_delay, delta)
		unit.return_delay -= wait
		delta -= wait
		if delta <= 0.0:
			return
	if unit.indoors and not _leave_facility(unit, delta):
		return
	var order := unit.orders[0]
	if unit.home_city != unit.map_index:
		if not unit.leave_mine(delta):
			return
		var trip := return_order(unit)
		if trip == null:
			unit.finish_order()
			if unit.side == 0:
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
	unit.visible = unit.side == 0 or region.can_see(unit.position)
	unit.intent = "运送物资"
	if unit.work_retry_at > game.elapsed:
		wait_turn(unit, unit._goal, delta)
		unit.leave_mine(delta)
		return
	var store := unit.delivery_target
	var taken := contacts(unit.map_index)
	if not _valid_store(unit, store) or not region.is_open(unit.approach_goal) or taken.get(unit.approach_goal) != unit:
		if unit.work_retry_at == 0.0:
			unit.reset_path()
		var busy := MISSING
		var used: Array[Vector2i] = taken.keys()
		for candidate in ([requested] if requested != null else _stores(unit)):
			if not _valid_store(unit, candidate):
				continue
			var contact := _delivery_cell(region, unit.position, candidate, used, unit)
			if contact != MISSING:
				unit.work_retry_at = 0.0
				unit.delivery_target = candidate
				unit.approach_goal = contact
				taken[contact] = unit
				unit.play("carry_walk")
				break
			if busy == MISSING and not used.is_empty():
				busy = _delivery_cell(region, unit.position, candidate, [])
		if unit.delivery_target == null and busy != MISSING:
			wait_turn(unit, standby(unit, busy, taken), delta)
			unit.leave_mine(delta)
			return
	if unit.delivery_target == null:
		unit.finish_order()
		if unit.side == 0:
			game.notice.emit("没有可到达的牌楼或仓库，物资仍在民夫身上。")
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
	var amount := unit.cargo_material
	if unit.side > 0 and game.config.has("skirmish"):
		amount = AiRules.delivery(amount, key, game.config.skirmish.difficulty)
	stock.amounts[key] = mini(65535, stock.count(key) + amount)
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


func _delivery_cell(region: RtsRegion, origin: Vector3, store: RtsStructure, reserved: Array[Vector2i] = [],
		carrier: RtsUnit = null) -> Vector2i:
	if store.kind == "arch" and store.entrance != null:
		# The grid already blocks walls and pillars. Route straight to a free
		# place on the hall floor, entering the courtyard from the nearest side.
		var access := store.entrance
		var threshold := region.world_to_cell(access.model_to_world * Vector3(0, 0.022, 0))
		var hall: Array[Vector2i] = []
		for y in range(-3, 4):
			for x in range(-3, 4):
				var goal := threshold + Vector2i(x, y)
				if not region.is_open(goal) or reserved.has(goal):
					continue
				var local := access.world_to_model * region.cell_center(goal)
				if local.x >= 0.0 and local.x <= 0.18 and absf(local.z) < 0.12:
					hall.append(goal)
		hall.sort_custom(func(a: Vector2i, b: Vector2i):
			return a.distance_squared_to(threshold) < b.distance_squared_to(threshold))
		var occupied := MISSING
		for goal in hall:
			if region.route(origin, goal).is_empty():
				continue
			if carrier == null or region.crowd.is_free(carrier, region.cell_center(goal)):
				return goal
			if occupied == MISSING:
				occupied = goal
		return occupied
	return region.reachable_contact(store.occupied, origin, reserved, store.areas)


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


func tend_yard(unit: RtsUnit, site: RtsStructure, delta: float) -> void:
	if not is_instance_valid(site) or not site.is_complete() or site.side != unit.side or unit.kind != "worker":
		unit.finish_order()
		return
	if unit.assigned != site:
		if site.reserved_jobs.size() >= 5:
			unit.finish_order()
			return
		reserve_job(site, unit)
	if unit.indoors:
		return
	if game.approach(unit, site.occupied, delta, site.areas):
		unit.reset_path()
		unit.indoors = true
		unit.visible = false
		unit.resting = false
		unit.intent = "造船" if site.kind == "shipyard" else ("造械" if site.kind == "arsenal" else "养马")
		site.facility_started = true


func facility(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var item := _valid_structure(order, unit)
	var farm := order.kind == RtsOrder.Kind.FARM
	unit.farm_working = false
	if item == null or not item.is_complete() or item.kind != ("farm" if farm else "workshop"):
		unit.finish_order()
		return
	if unit.assigned != item:
		if item.reserved_jobs.size() >= int(game.config.facility_capacity):
			unit.finish_order()
			game.notice.emit("%s的工位已满。" % item.data.label)
			return
		# A queued job can become active with cargo after a move.
		if unit.cargo_material > 0 and game.config.has("harvest_step_seconds"):
			unit.discard_load()
		reserve_job(item, unit)
	if unit.cargo_material > 0 and (not unit.collecting_plot or unit.resting):
		unit.collecting_plot = false
		_deliver(unit, delta)
		return
	var job: String = item.reserved_jobs[unit]
	var stock := game.stocks[item.map_index]
	if not unit.entered_facility or unit.resting or not farm:
		if not unit.indoors:
			unit.intent = "前往" + str(item.data.label)
			if not _approach_facility(unit, item, delta):
				return
			unit.reset_path()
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
			if not Production.workshop(unit, game.temples.multiplier(item.map_index, 7)):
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
			if not Production.farm(unit, plot, game.temples.multiplier(item.map_index, 8),
					game.temples.disasters.get(item.map_index, {})):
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
			if unit.side == 0 and unit.intent != reason:
				game.notice.emit("开辟田地或猪圈需要 40 木材。" if short else "农场周围没有合适的空地。")
			unit.intent = reason
			unit.plot_retry = 1.0
			unit.play("idle")
			return false
	if unit.indoors:
		if not _leave_facility(unit, delta):
			return false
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
		if not game.approach(unit, shed, delta, [], cells.end - Vector2i(2, 1)):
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
	var sizes := [Vector2i(7, 7), Vector2i(5, 5)]
	if job == "grain":
		sizes = [RtsRegion.FIELD_SIZE] if game.config.has("harvest_step_seconds") else [Vector2i(5, 5), Vector2i(4, 4)]
	for size: Vector2i in sizes:
		for offset in _plot_offsets:
			var center := home + offset
			# All field and pen shapes occupy their center, even the clipped 6x3 field.
			if not map.is_free_cell(center):
				continue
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
	var areas := map.plot_areas(cells)
	for area in areas:
		if not map.is_free(area):
			return false
	for area in areas:
		if _overlaps_site(item.map_index, area):
			return false
	return true


func _overlaps_site(index: int, cells: Rect2i) -> bool:
	if game.obstructs_passage(index, cells):
		return true
	for building in game.structures:
		if building.map_index == index and not building.destroyed and building.covers(cells):
			return true
	for other in game.units:
		if other.map_index == index and other.alive and cells.has_point(game.maps[index].world_to_cell(other.position)):
			return true
	return false


func _approach_facility(unit: RtsUnit, item: RtsStructure, delta: float) -> bool:
	var preferred := MISSING
	if unit.approach_area != item.occupied and unit.work_retry_at <= game.elapsed and item.data.asset in ["farm", "workshop_yard"]:
		var region := game.maps[item.map_index]
		var gate := Vector3(-4.7, 0, 2.5) if item.kind == "farm" else Vector3(-0.18, 0, -0.51)
		var door := item._model.to_global(gate)
		var cell := region.nearest_open(door, door)
		if item.occupied.grow(1).has_point(cell):
			preferred = cell
	return game.approach(unit, item.occupied, delta, item.areas, preferred)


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
		else:
			unit.discard_load()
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
	if unit.cargo_material > 0 and game.config.has("harvest_step_seconds"):
		unit.discard_load()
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
	if not game.barracks.accepts(unit, order):
		unit.finish_order()
		return
	var item := order.target as RtsStructure
	if unit.cargo_material > 0:
		if not game.config.has("harvest_step_seconds"):
			_deliver(unit, delta)
			return
		if game.barracks.count(item, false) >= game.barracks.CAPACITY:
			unit.finish_order()
			return
		unit.discard_load()
	unit.intent = "前往兵营"
	if game.approach(unit, item.occupied, delta, item.areas):
		game.barracks.enter(item, unit)


func transport(unit: RtsUnit, order: RtsOrder, delta: float) -> void:
	var item := _valid_structure(order, unit)
	if item == null or not item.is_complete():
		unit.finish_order()
		return
	unit.intent = "装粮" if order.kind == RtsOrder.Kind.LOAD_FOOD else "向行营卸粮"
	if not game.approach(unit, item.occupied, delta, item.areas):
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
		if game.owns_city(unit.map_index):
			fed = game.stocks[unit.map_index].pay({"food": 1})
		else:
			var camp := game.first_building("camp", unit.map_index, 0)
			if camp != null and camp.position.distance_to(unit.position) <= 26.0 and camp.food_stock > 0:
				camp.food_stock -= 1
				fed = true
		unit.hungry = not fed
		if fed:
			unit.health = minf(float(unit.data.hp), unit.health + 12.0)
