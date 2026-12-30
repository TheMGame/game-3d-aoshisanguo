extends RefCounted
## Recreate fixed map features from their scenario. Only dynamic values go on disk.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Barracks := preload("res://scripts/rts/economy/barracks_training.gd")
const Arsenal := preload("res://scripts/rts/economy/arsenal_production.gd")
const Region := preload("res://scripts/rts/map/skirmish_region.gd")
const Post := preload("res://scripts/rts/map/city_gate_post.gd")
const GATE_FIELDS := ["side", "health", "rally", "locked", "broken", "is_open", "open_ticks", "_swing", "_lift", "_damage", "_fire_time"]
const BUILDING_FIELDS := ["health", "progress", "side", "food_stock", "capture", "villagers", "tax_rate", "rally", "default_rally",
		"repeat_recruit", "facility_started"]
const PLOT_FIELDS := ["job", "cells", "growth_points", "ready", "remaining", "capacity", "retire_at", "created_at"]


static func capture_region(region: Region, stock: RtsStock) -> Dictionary:
	var camera := region.get_node("CameraRig") as RtsCameraRig
	var resources := PackedInt32Array()
	var felled := {}
	for resource: WoodSource in region.wood_sources.get_children():
		var source_index := int(resource.get_meta("source_index", -1))
		resources.append(source_index)
		resources.append(resource.capacity)
		resources.append(resource.remaining)
		resources.append(resource.felling_hits)
		if resource.felling_hits == 0 and resource.resource_kind == "wood":
			var tree := resource.get_node_or_null("FelledTree") as RtsEconomy.FelledTree
			if tree != null:
				felled[source_index] = [tree.rotation.y, tree._start]
	var fog := PackedByteArray()
	if region.scouting:
		# Only exploration persists. Current vision is recalculated from the troops.
		var mask := region.fog_mask.duplicate() as Image
		mask.convert(Image.FORMAT_R8)
		fog = mask.get_data()
	return {"id": region.layout.source_objects.map_id, "stock": stock.amounts.duplicate(),
			"camera": camera.position, "zoom": camera.camera.size, "fog": fog, "resources": resources, "felled": felled}


static func restore_region(game: Opening, region: Region, stock: RtsStock, data: Dictionary) -> bool:
	if region.layout.source_objects.map_id != data.id or not data.get("felled", {}) is Dictionary:
		return false
	var resources: PackedInt32Array = data.resources
	var felled: Dictionary = data.get("felled", {})
	if region.wood_sources.get_child_count() * 4 != resources.size():
		return false
	var i := 0
	for resource: WoodSource in region.wood_sources.get_children():
		var source_index := int(resource.get_meta("source_index", -1))
		if source_index != resources[i] or resources[i + 2] < 0 or resources[i + 2] > resources[i + 1]:
			return false
		resource.capacity = resources[i + 1]
		resource.remaining = resource.capacity
		resource.felling_hits = resources[i + 3]
		if resource.resource_kind == "wood" and resource.felling_hits == 0:
			# Restore the original falling direction and time before harvest
			# emits depletion, so an exhausted tree leaves just its stump.
			var fall: Variant = felled.get(source_index, [0.0, -1.0])
			if not fall is Array or fall.size() != 2 or not fall[0] is float or not fall[1] is float \
					or not is_finite(fall[0]) or not is_finite(fall[1]):
				return false
			var tree := RtsEconomy.FelledTree.new()
			tree.fell(game, resource, resource.position - Vector3.BACK.rotated(Vector3.UP, fall[0]))
			tree._start = fall[1]
			tree._process(0.0)
		# Use the normal depletion signal to remove the obstacle and expose the stump.
		resource.harvest(resource.capacity - resources[i + 2])
		i += 4
	if region.scouting:
		var fog: PackedByteArray = data.fog
		var width := region.fog_mask.get_width()
		if fog.size() != width * region.fog_mask.get_height():
			return false
		region.reset_exploration()
		for p in fog.size():
			if fog[p] != 0:
				region._set_explored_cell(Vector2i(p % width, p / width), false)
	var camera := region.get_node("CameraRig") as RtsCameraRig
	camera.focus(data.camera)
	camera.camera.size = data.zoom
	stock.amounts = data.stock.duplicate()
	return true


static func capture_gate(post: Post, ref_id: Callable) -> Dictionary:
	var data := {"entry_ticks": post._entry_ticks, "garrison": post.gate.garrison.map(ref_id)}
	for key in GATE_FIELDS:
		data[key] = post.gate.get(key)
	return data


static func restore_gate(post: Post, data: Dictionary, resolve: Callable) -> bool:
	var gate := post.gate
	for key in GATE_FIELDS:
		gate.set(key, data[key])
	post._entry_ticks = data.entry_ticks
	for id in data.garrison:
		var defender := resolve.call(id) as RtsUnit
		if defender == null or defender.map_index != gate.map_index or defender in gate.garrison:
			return false
		gate.garrison.append(defender)
	gate.sync_garrison()
	gate.advance(0.0, true)
	post._set_walkable(gate.is_passable())
	return true


static func capture_building(item: RtsStructure, ref_id: Callable) -> Dictionary:
	var row := {"wine_stock": item.wine_stock, "kind": item.kind, "map_index": item.map_index, "position": item.position, "destroyed": item.destroyed,
			"target": ref_id.call(item.rally_target), "queue": [], "jobs": [], "plots": []}
	for key in BUILDING_FIELDS:
		row[key] = item.get(key)
	if item.destroyed:
		return row
	if item.kind == "office":
		row.local_order = item.local_order
		row.local_morale = item.local_morale
		row.merchant_block_until = item.merchant_block_until
	if item.kind == "village":
		row.village_hits = item.village_hits
	if item.kind == "inn":
		row.inn_guests = item.inn_guests.duplicate()
		row.inn_hired = item.inn_hired
	for request in item.queue:
		var job := request.duplicate(item.kind == "arsenal")
		if job.has("unit"):
			job.unit = ref_id.call(job.unit)
		row.queue.append(job)
	for worker: RtsUnit in item.reserved_jobs:
		row.jobs.append([ref_id.call(worker), item.reserved_jobs[worker]])
	for plot in item.plots:
		var state := {}
		for key in PLOT_FIELDS:
			if plot.has(key):
				state[key] = plot[key]
		row.plots.append(state)
	return row


static func spawn_building(game: Opening, index: int, row: Dictionary) -> RtsStructure:
	if not row.get("wine_stock", 0) is int or row.get("wine_stock", 0) < 0 or row.get("wine_stock", 0) > 65535:
		return null
	if not game.config.buildings.has(row.kind):
		return null
	var item: RtsStructure
	# The scene already owns its county offices, arches and villages.
	if index < game.config.setup.size():
		item = game.structures[index]
		if item.kind != row.kind or item.map_index != row.map_index or not item.position.is_equal_approx(row.position):
			return null
		if row.destroyed:
			game.destroy_structure(item)
	elif row.destroyed:
		# Preserve references from an order which has not yet noticed the loss.
		item = RtsStructure.new()
		item.kind = row.kind
		item.data = game.config.buildings[row.kind]
		item.position = row.position
		item.map_index = row.map_index
		item.destroyed = true
		item.hide()
		game.maps[item.map_index].add_child(item)
		game.structures.append(item)
	else:
		item = game.spawn_structure(row.kind, row.side, row.map_index, row.position, row.progress >= 1.0)
	if not item.destroyed:
		if item.kind in ["office", "arch"] and item.side != row.side:
			item.side = row.side
			if item.side >= 0:
				item.apply_faction(game.faction_color(item.side))
		if item.kind == "village":
			game.set_village_owner(item, row.side)
			item.village_hits = row.get("village_hits", 0)
		elif game.research != null and row.side == 0:
			game._refresh_building_stats(item)
	if item.kind == "office":
		item.local_order = row.get("local_order", game.public_order)
		item.local_morale = row.get("local_morale", game.morale)
		item.merchant_block_until = row.get("merchant_block_until", 0)
	item.wine_stock = row.get("wine_stock", 0)
	for key in BUILDING_FIELDS:
		if key == "capture" and item.kind == "village":
			continue # Legacy proximity timer.
		item.set(key, row[key])
	if not item.destroyed:
		item._update_visuals()
	return item


static func valid_barracks(row: Dictionary, occupants: Dictionary) -> bool:
	if not row.queue is Array or ((row.destroyed or row.progress < 1.0) and not row.queue.is_empty()):
		return false
	var counts := [0, 0]
	for job in row.queue:
		if not job is Dictionary or not job.get("unit") is int or job.unit < 0 or occupants.has(job.unit):
			return false
		if not job.get("recovery", false) is bool or not job.get("started", true) is bool:
			return false
		var resting: bool = job.get("recovery", false)
		if job.get("kind") not in RtsUnit.SOLDIERS:
			return false
		if row.kind == "elite_barracks":
			if resting or job.kind not in Barracks.UPGRADE_GOLD or not job.has_all(["duration", "started"]) \
					or job.duration != Barracks.UPGRADE_SECONDS or job.get("cost") != {"gold": Barracks.UPGRADE_GOLD[job.kind]} \
					or (counts[0] > 0 and job.started):
				return false
		elif not resting and job.kind != Opening.TRAINING[row.kind]:
			return false
		if not job.get("remaining") is float or not is_finite(job.remaining) or job.remaining < 0:
			return false
		if resting or job.has("duration"):
			if not job.get("duration") is float or not is_finite(job.duration) or job.duration < job.remaining:
				return false
		if not job.get("cost") is Dictionary:
			return false
		for key in job.cost:
			var amount: Variant = job.cost[key]
			if key not in ["gold", "wood", "iron"] or typeof(amount) not in [TYPE_INT, TYPE_FLOAT] \
					or not is_finite(amount) or amount < 0:
				return false
		occupants[job.unit] = true
		counts[int(resting)] += 1
		if counts[int(resting)] > Barracks.CAPACITY:
			return false
	return true


static func valid_arsenal(row: Dictionary, opponents := 0) -> bool:
	if not row.queue is Array or row.queue.size() > Arsenal.CAPACITY:
		return false
	if row.queue.is_empty():
		return true # Saves made before vehicle production had no orders.
	if row.destroyed or not row.side is int or row.side < 0 or row.side > opponents or row.progress != 1.0:
		return false
	for i in row.queue.size():
		var job: Variant = row.queue[i]
		if not job is Dictionary or not Arsenal.TYPES.has(job.get("kind")) or job.has("unit"):
			return false
		if not job.get("duration") is float or not is_finite(job.duration) or job.duration <= 0.0:
			return false
		if not job.get("remaining") is float or not is_finite(job.remaining) \
				or job.remaining < 0.0 or job.remaining > job.duration or (i > 0 and job.remaining != job.duration):
			return false
		# A finished head may be waiting at a blocked exit. No other order can have progressed.
		if not job.get("cost") is Dictionary or job.cost.is_empty():
			return false
		if not job.get("paid", true) is bool or (not job.get("paid", true) and job.remaining != job.duration):
			return false
		if i > 0 and job.get("paid", false):
			return false
		if not job.has("paid") and job.kind != Arsenal.UNIT:
			return false
		for amount in job.cost.values():
			if typeof(amount) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(amount) or amount < 0 or amount != floor(amount):
				return false
	return true


static func restore_building(game: Opening, item: RtsStructure, row: Dictionary, resolve: Callable) -> bool:
	if item.destroyed:
		return true
	if item.kind == "inn":
		if not row.has("inn_guests") and not item.rally.is_finite():
			game.inns.on_completed(item)
		item.inn_guests.assign(row.get("inn_guests", []))
		item.inn_hired = row.get("inn_hired", false)
		item.set_inn_lit(not item.inn_hired and not item.inn_guests.is_empty())
	item.rally_target = resolve.call(row.target)
	for request: Dictionary in row.queue:
		# The active job and legacy orders may be prepaid. Never trust a different refundable price from a save.
		if item.kind == "arsenal":
			var stats: Dictionary = game.config.units.get(request.kind, {})
			if stats.is_empty() or request.cost != stats.cost or request.duration != stats.seconds:
				return false
		var job := request.duplicate(item.kind == "arsenal")
		if job.has("unit"):
			job.unit = resolve.call(job.unit)
			if not job.unit is RtsUnit:
				return false
			if item.is_barracks():
				var unit: RtsUnit = job.unit
				var expected: String = job.kind if job.get("recovery", false) else "worker"
				if item.kind == "elite_barracks":
					expected = Barracks.PROMOTIONS.find_key(job.kind)
				if not unit.alive or not unit.in_training or unit.map_index != item.map_index \
						or unit.side != item.side or unit.kind != expected:
					return false
		item.queue.append(job)
	if item.is_barracks() and item.is_complete():
		if not item.default_rally.is_finite():
			game.barracks.on_completed(item)
		game.barracks.refresh_effects(item)
	for pair: Array in row.jobs:
		var worker := resolve.call(pair[0]) as RtsUnit
		if worker == null:
			return false
		item.reserved_jobs[worker] = pair[1]
	var region := game.maps[item.map_index]
	for record: Dictionary in row.plots:
		var cells: Rect2i = record.cells
		if not region.playable_cells.encloses(cells) or record.job not in ["meat", "grain"]:
			return false
		region.reserve_plot(cells, 1)
		if record.job == "meat":
			region.occupy(cells.grow(-1), 1)
		var center := Vector2(cells.position) + Vector2(cells.size) * 0.5
		item.add_plot(record.job, cells, region.surface_position(Vector3(center.x, 0, center.y)))
		var plot := item.plots.back() as Dictionary
		for key in PLOT_FIELDS:
			if record.has(key):
				plot[key] = record[key]
		game.economy._show_plot(item, item.plots.size() - 1)
	return true
