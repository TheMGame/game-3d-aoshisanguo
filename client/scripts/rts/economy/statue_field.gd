extends RefCounted
## Loose relics are world objects, not part of the broken statue's mesh.
const Art := preload("res://scripts/rts/map/source_map_art.gd")
const Sim := preload("res://scripts/sim/sim_math.gd")
const Regions := preload("res://scripts/rts/map/relic_regions.gd")
const FIELD := 1
const DAY := 26 * 12
const MAX_LOAD := 3
var game: RtsMatch
var bodies := {}
var heads := {}
var carrying := {}
var completed := {}
var days_left := {}
var _serial := 0
var _seed := 0


func setup(owner: RtsMatch) -> void:
	game = owner
	if not owner.config.skirmish.statues:
		return
	_seed = int(game._opening_random.seed) & Sim.U32_MASK
	for index in game.maps.size():
		for node: Node3D in game.maps[index].placements.get_children():
			var model: String = node.get_meta("model_id", "")
			if model not in ["MODEL-141", "MODEL-142", "MODEL-143", "MODEL-144"]:
				continue
			var key := "%d/%d" % [index, node.get_meta("source_index")]
			if model == "MODEL-144":
				_register(heads, key, node, index)
				_ground(key, index, node.position)
			else:
				_register(bodies, key, node, index)
				# The inspection scene has one separate demonstration prop.
				if node.has_node("DetachedHead"):
					node.get_node("DetachedHead").free()
	_scatter()


func _register(table: Dictionary, key: String, node: Node3D, index: int) -> void:
	table[key] = node
	node.set_meta("statue_key", key)
	node.set_meta("statue_map", index)
	node.set_meta("is_head", is_same(table, heads))


func _ground(key: String, index: int, point: Vector3) -> void:
	var root := game.maps[index].placements
	if not heads.has(key):
		var object := Node3D.new()
		object.name = "Stone_" + key.replace("/", "_")
		object.add_child(Art.BUDDHA_HEAD.instantiate())
		root.add_child(object)
		_register(heads, key, object, index)
	var node: Node3D = heads[key]
	if node.get_parent() != root:
		node.reparent(root, false)
	node.set_meta("statue_map", index)
	node.position = game.maps[index].surface_position(point)
	node.scale = Vector3.ONE * 0.30
	node.rotation.y = 0.45
	node.show()


func _remove(key: String) -> void:
	var node: Node3D = heads[key]
	heads.erase(key)
	node.free()


func _next(limit: int) -> int:
	var sample := Sim.rng_step(_seed)
	_seed = sample.seed_state
	return sample.value % limit


# 46E370 draws one navigation region per side and searches within 32 cells.
func _scatter() -> void:
	var region := game.maps[FIELD]
	var centers := Regions.centers(region)
	if centers.is_empty():
		return
	for n in range(game.config.skirmish.ai + 1):
		var origin := region.cell_center(centers[_next(centers.size())])
		var point := _empty_land(FIELD, origin, 32, true)
		if point.is_finite():
			_serial += 1
			_ground("field/%d" % _serial, FIELD, point)


func _empty_land(index: int, origin: Vector3, radius: int, scatter: bool) -> Vector3:
	var region := game.maps[index]
	var center := region.world_to_cell(origin)
	var occupied := {}
	for head: Node3D in heads.values():
		if head.visible and head.get_meta("statue_map") == index:
			occupied[region.world_to_cell(head.position)] = true
	for unit in game.units:
		if unit.alive and unit.map_index == index:
			occupied[region.world_to_cell(unit.position)] = true
	for link: Dictionary in game.passages.links:
		if link.from == index:
			occupied[region.world_to_cell(link.entry)] = true
	# 4B0DA0 scans top, bottom, left, right. An occupied cell must
	# not cost a random draw or alter later region choices.
	for extent in range(0 if scatter else 1, radius + 1):
		var lo := (center - Vector2i.ONE * extent).max(region.playable_cells.position)
		var hi := (center + Vector2i.ONE * extent).min(region.playable_cells.end - Vector2i.ONE)
		var ring: Array[Vector2i] = []
		for y in [lo.y, hi.y]:
			for x in range(lo.x, hi.x + 1):
				ring.append(Vector2i(x, y))
		for x in [lo.x, hi.x]:
			for y in range(lo.y + 1, hi.y):
				ring.append(Vector2i(x, y))
		for cell in ring:
			if occupied.has(cell) or not region.is_open(cell):
				continue
			if cell != center and region.route(origin, cell).is_empty():
				continue
			return region.cell_center(cell)
	return Vector3.INF


func tick(step: int) -> void:
	if game == null or not game.config.skirmish.statues or step <= 0 or step % DAY != 0:
		return
	# 47B740, 479DD9. Completion lasts 30..39 daily boundaries.
	for key: String in days_left.keys():
		days_left[key] -= 1
		if days_left[key] == 0:
			bodies[key].get_node("RestoredHead").free()
			days_left.erase(key)
			completed.erase(key)
	# 4718CF, 46E320. In a skirmish replenish at week two, retire one
	# loose exterior head. Carried heads are no longer ground objects.
	if step % (DAY * 28) == DAY * 7:
		var free := 0
		var oldest := ""
		var claimed := {}
		for unit in game.units:
			for order in unit.orders:
				if order.kind == RtsOrder.Kind.STATUE:
					claimed[order.option] = true
		for key: String in heads:
			if heads[key].visible:
				free += 1
				if oldest.is_empty() and heads[key].get_meta("statue_map") == FIELD and not claimed.has(key + "|"):
					oldest = key
		if free < 6:
			_scatter()
		if not oldest.is_empty():
			_remove(oldest)


func _finish(body: String, head: String, days: int) -> void:
	completed[body] = head
	days_left[body] = days
	var crown := Art.BUDDHA_HEAD.instantiate() as Node3D
	crown.name = "RestoredHead"
	# The break runs diagonally from 2.9 to 3.2 and is behind the pivot.
	# Seat the neck inside the broken end, in the rotated body's coordinates.
	crown.transform = bodies[body].get_child(0).transform.translated_local(Vector3(-0.09, 2.865, -0.115))
	bodies[body].add_child(crown)


func _clear_world() -> void:
	for worker: RtsUnit in carrying:
		if is_instance_valid(worker) and worker.stone_pose != null:
			worker.stone_pose.release(worker)
			worker.stone_pose = null
	for body: Node3D in bodies.values():
		if body.has_node("RestoredHead"):
			body.get_node("RestoredHead").free()
	for key: String in heads.keys():
		_remove(key)
	carrying.clear()
	days_left.clear()
	completed.clear()
