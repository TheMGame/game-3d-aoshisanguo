extends RefCounted
## Original 0x479FA0 and 0x47A050. Keys are map and source-record indices,
## independent of scene node order, mesh LOD, and save-game object IDs.
const Art := preload("res://scripts/rts/map/source_map_art.gd")
const LIMITS := [30, 40, 50, 58, 63, 68, 73, 78, 83, 88, 93, 98, 99, 100]
const ENGINES := ["ballista", "catapult", "ladder", "kite_cart", "supply_cart"]
var bodies := {}
var heads := {}
var completed := {}
var carrying := {}
var game: RtsMatch


func setup(owner: RtsMatch) -> void:
	game = owner
	for index in game.maps.size():
		var region := game.maps[index]
		var explicit := 0
		var local: Array[Node3D] = []
		for node: Node3D in region.placements.get_children():
			var model: String = node.get_meta("model_id", "")
			if model not in ["MODEL-141", "MODEL-142", "MODEL-143", "MODEL-144"]:
				continue
			var key := "%d/%d" % [index, node.get_meta("source_index")]
			if model == "MODEL-144":
				_register(heads, key, node, index)
				explicit += 1
			else:
				_register(bodies, key, node, index)
				local.append(node)
		# Preserve authored heads and supply only the deficit for this map.
		for node in local:
			if not node.has_node("DetachedHead"):
				if explicit > 0:
					explicit -= 1
					continue
				Art.add_detached_head(node)
			_register(heads, node.get_meta("statue_key"), node.get_node("DetachedHead"), index)


func _register(table: Dictionary, key: String, node: Node3D, index: int) -> void:
	table[key] = node
	node.set_meta("statue_key", key)
	node.set_meta("statue_map", index)
	node.set_meta("is_head", is_same(table, heads))


func pick(screen: Vector2) -> Node3D:
	# The model inspection scene has no skirmish statues or selection targets.
	if game == null:
		return null
	var region := game.maps[game.active_map]
	var camera := game.camera()
	var origin := camera.project_ray_origin(screen)
	var ray := camera.project_ray_normal(screen)
	var nearest := INF
	var found: Node3D
	for table in [heads, bodies]:
		for node: Node3D in table.values():
			if node.get_meta("statue_map") != game.active_map or not node.visible or not region.is_explored(node.global_position):
				continue
			var root := node if node.get_meta("is_head") else node.get_child(0)
			var meshes := root.find_children("*", "MeshInstance3D", true, false)
			if root is MeshInstance3D:
				meshes.append(root)
			for mesh: MeshInstance3D in meshes:
				var inverse := mesh.global_transform.affine_inverse()
				var hit: Variant = mesh.get_aabb().intersects_ray(inverse * origin, inverse.basis * ray)
				if hit is Vector3:
					var distance := origin.distance_to(mesh.to_global(hit))
					if distance < nearest:
						found = node
						nearest = distance
	return found


func _nearest(table: Dictionary, point: Vector3, index: int) -> String:
	var best := INF
	var choice := ""
	for key: String in table:
		var node: Node3D = table[key]
		if node.get_meta("statue_map") != index or not node.visible or not game.maps[index].is_explored(node.global_position):
			continue
		if is_same(table, bodies) and completed.has(key):
			continue
		var distance := point.distance_squared_to(node.global_position)
		if distance < best:
			best = distance
			choice = key
	return choice


func assign(worker: RtsUnit, node: Node3D) -> bool:
	if worker.kind != "worker" or worker.cargo_material > 0 or worker.cargo_food > 0 or worker.map_index != game.active_map:
		game.notice.emit("请派本图空手的民夫修复佛像。")
		return false
	var key: String = node.get_meta("statue_key")
	var body := key
	var head := key
	if node.get_meta("is_head"):
		body = _nearest(bodies, node.global_position, worker.map_index)
	else:
		head = _nearest(heads, node.global_position, worker.map_index)
	if body.is_empty() or completed.has(body) or head.is_empty():
		game.notice.emit("佛像已经修复。" if completed.has(body) else "请先在本图找到佛头和残缺的佛像。")
		return false
	var item: Node3D = heads[head]
	return game.command(worker, RtsOrder.new(RtsOrder.Kind.STATUE, worker.map_index, item.global_position, null, head + "|" + body))


func valid(worker: RtsUnit, order: RtsOrder) -> bool:
	var keys := order.option.split("|")
	return worker.kind == "worker" and worker.map_index == order.map_index and worker.cargo_material == 0 and worker.cargo_food == 0 \
			and keys.size() == 2 and heads.has(keys[0]) and bodies.has(keys[1]) and not completed.has(keys[1]) \
			and heads[keys[0]].get_meta("statue_map") == worker.map_index and bodies[keys[1]].get_meta("statue_map") == worker.map_index


func _carry(worker: RtsUnit, key: String) -> void:
	heads[key].hide()
	var parcel := Art.BUDDHA_HEAD.instantiate() as Node3D
	parcel.name = "StoneHead"
	parcel.scale = Vector3.ONE * 0.52
	parcel.position = Vector3(0, 0.95, 0.35)
	worker.add_child(parcel)
	carrying[worker] = key


func _release(worker: RtsUnit, consumed: bool) -> void:
	if not consumed:
		heads[carrying[worker]].show()
	carrying.erase(worker)
	var parcel := worker.get_node("StoneHead")
	worker.remove_child(parcel)
	parcel.queue_free()


func reconcile() -> void:
	for worker: RtsUnit in carrying.keys():
		if not worker.alive or worker.orders.is_empty() or worker.orders[0].kind != RtsOrder.Kind.STATUE \
				or not worker.orders[0].option.begins_with(carrying[worker] + "|"):
			_release(worker, false)


func advance(worker: RtsUnit, order: RtsOrder, delta: float) -> void:
	if not valid(worker, order):
		worker.finish_order()
		return
	var keys := order.option.split("|")
	var loaded := carrying.has(worker)
	var node: Node3D = bodies[keys[1]] if loaded else heads[keys[0]]
	if not node.visible:
		worker.finish_order()
		return
	worker.intent = "修复佛像" if loaded else "拾取佛头"
	var region := game.maps[worker.map_index]
	var target := region.world_to_cell(node.global_position)
	var cells := Rect2i(target - Vector2i(1, 3), Vector2i(4, 5)) if loaded else Rect2i(target, Vector2i.ONE)
	if not game.approach(worker, cells, delta):
		return
	if not loaded:
		_carry(worker, keys[0])
		order.point = bodies[keys[1]].global_position
		worker.reset_path()
		return
	worker.play("kneel_hammer")
	worker.unload_time += delta
	if worker.unload_time < 2.0:
		return
	_release(worker, true)
	_finish(keys[1], keys[0])
	worker.finish_order()
	_reward(worker, tier(game._draw_sample() % 100))


func _finish(body: String, head: String) -> void:
	completed[body] = head
	heads[head].hide()
	var crown := Art.BUDDHA_HEAD.instantiate() as Node3D
	crown.name = "RestoredHead"
	crown.position = Vector3(0, 3.1, 0)
	crown.rotation = bodies[body].get_child(0).rotation
	bodies[body].add_child(crown)


static func tier(roll: int) -> int:
	for i in LIMITS.size():
		if roll < LIMITS[i]:
			return i + 1
	return 1


func _reward(worker: RtsUnit, result: int) -> void:
	var text := ""
	match result:
		1, 2, 13:
			var gold: int = 888 if result == 13 else result * 100 + game._draw_sample() % 50
			game.treasury += gold
			text = "%d 金钱" % gold
		3, 4, 5:
			var count: int = 5 if result == 5 else (2 if result == 4 else 2 + game._draw_sample() % 2)
			_spawn(worker, "worker", count)
			text = "%d 个民夫" % count
			if result == 4:
				_spawn(worker, "horse", 1)
				text += "和 1 匹马"
		6:
			_spawn(worker, ["swordsman", "spearman", "archer"][game._draw_sample() % 3], 1)
			text = "1 名军士"
		7:
			_spawn(worker, "horse", 1)
			text = "1 匹马"
		14:
			for id: int in game.inns.pool:
				if game.inns.pool[id] != 0 or game.temples.fallen.has(id):
					continue
				_spawn(worker, "general", 1, id)
				game.inns.pool.erase(id)
				for site in game.structures:
					if site.kind == "inn" and id in site.inn_guests:
						site.inn_guests.erase(id)
						site.set_inn_lit(not site.inn_guests.is_empty() and not site.inn_hired)
				text = game.config.generals[id].label
				break
			if text.is_empty():
				_reward(worker, 13)
				return
		_:
			var kind: String = ENGINES[result - 8]
			_spawn(worker, kind, 1)
			text = game.config.units[kind].label
	game.notice.emit("修复佛像，得到%s。" % text)


func _spawn(worker: RtsUnit, kind: String, count: int, person := -1) -> void:
	for i in count:
		var unit := game.spawn_unit(kind, 0, worker.map_index, worker.position, person)
		unit.home_city = worker.home_city
		game.unit_ready.emit(unit)


func save(ref_id: Callable) -> Dictionary:
	reconcile()
	var loads := {}
	for worker in carrying:
		loads[ref_id.call(worker)] = carrying[worker]
	return {"completed": completed.duplicate(), "loads": loads}


func restore(data: Dictionary, resolve: Callable) -> bool:
	if not data.get("completed", {}) is Dictionary or not data.get("loads", {}) is Dictionary:
		return false
	for body in data.get("completed", {}):
		var key: Variant = data.completed[body]
		if not bodies.has(body) or not heads.has(key) or not heads[key].visible or bodies[body].get_meta("statue_map") != heads[key].get_meta("statue_map"):
			return false
		_finish(body, key)
	for id in data.get("loads", {}):
		var key: Variant = data.loads[id]
		if not id is int or not heads.has(key) or not heads[key].visible:
			return false
		var worker := resolve.call(id) as RtsUnit
		if worker == null or not worker.alive or worker.orders.is_empty():
			return false
		var order := worker.orders[0]
		if order.kind != RtsOrder.Kind.STATUE or not valid(worker, order) or order.option.get_slice("|", 0) != key:
			return false
		_carry(worker, key)
	return true
