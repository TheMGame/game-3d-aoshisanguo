extends "res://scripts/rts/economy/statue_field.gd"

const Porter := preload("res://scripts/rts/units/stone_porter.gd")
const Rewards := preload("res://scripts/rts/economy/statue_rewards.gd")
const LIMITS := [30, 40, 50, 58, 63, 68, 73, 78, 83, 88, 93, 98, 99, 100]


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
	var small_head: Node3D
	var best_pixels := 7.0
	for table in [heads, bodies]:
		for node: Node3D in table.values():
			if node.get_meta("statue_map") != game.active_map or not node.visible or not region.is_explored(node.global_position):
				continue
			if node.get_meta("is_head"):
				# Leave a small selection target even at strategic zoom.
				var center := node.global_position + Vector3.UP * 0.2
				var pixels := camera.unproject_position(center).distance_to(screen)
				if pixels < best_pixels and not camera.is_position_behind(center):
					small_head = node
					best_pixels = pixels
			var root := node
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
	return found if found != null else small_head


func count(worker: RtsUnit) -> int:
	return carrying.get(worker, []).size()


func _notice(worker: RtsUnit, message: String) -> void:
	if worker.side == 0:
		game.notice.emit(message)


# 442090/442100: clicking a head picks it up. Clicking a statue uses
# one item already in the worker's possession. Map changes do not unload.
func assign(worker: RtsUnit, node: Node3D, queued := false) -> bool:
	if worker.side != 0 or not is_instance_valid(node) or not node.has_meta("statue_map") or node.get_meta("statue_map") != game.active_map \
			or not node.visible or not game.maps[game.active_map].is_explored(node.global_position):
		return false
	return _issue(worker, node, queued)


func _issue(worker: RtsUnit, node: Node3D, queued: bool) -> bool:
	if worker.kind != "worker" or worker.cargo_material > 0 or worker.cargo_food > 0:
		_notice(worker, "请先让民夫交回物资。")
		return false
	var key: String = node.get_meta("statue_key")
	var pickup: bool = node.get_meta("is_head")
	var option := key + "|" if pickup else "|" + key
	var held := count(worker)
	if queued:
		for pending in worker.orders:
			if pending.kind == RtsOrder.Kind.STATUE:
				if pending.option == option:
					return true
				held += -1 if pending.option.begins_with("|") else 1
	elif not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.STATUE and worker.orders[0].option == option:
		return true
	if pickup and held >= MAX_LOAD:
		_notice(worker, "已携带三个佛头，请先修复佛像。")
		return false
	if not pickup and (completed.has(key) or held <= 0):
		_notice(worker, "佛像已经修复。" if completed.has(key) else "请先派民夫拾取佛头。")
		return false
	var order := RtsOrder.new(RtsOrder.Kind.STATUE, node.get_meta("statue_map"), node.global_position, null, option)
	return game.command(worker, order, queued, worker.side)


func valid(worker: RtsUnit, order: RtsOrder) -> bool:
	if worker.kind != "worker" or worker.cargo_material > 0 or worker.cargo_food > 0 or order.option.count("|") != 1:
		return false
	var keys := order.option.split("|")
	var pickup := keys[1].is_empty()
	var target: Node3D = heads.get(keys[0]) if pickup else bodies.get(keys[1])
	return is_instance_valid(target) and target.visible and target.get_meta("statue_map") == order.map_index \
			and (pickup or (keys[0].is_empty() and not completed.has(keys[1])))


func _load(worker: RtsUnit, key: String) -> void:
	heads[key].hide()
	if not carrying.has(worker):
		carrying[worker] = []
	carrying[worker].append(key)
	worker.stone_pose = Porter.new() if worker.stone_pose == null else worker.stone_pose
	worker.stone_pose.attach(worker, count(worker))


func _clear_pose(worker: RtsUnit) -> void:
	if worker.stone_pose != null:
		worker.stone_pose.release(worker)
		worker.stone_pose = null


func drop(worker: RtsUnit) -> void:
	if not carrying.has(worker):
		return
	for key: String in carrying[worker]:
		var point := _empty_land(worker.map_index, worker.position, 10, false)
		_ground(key, worker.map_index, point if point.is_finite() else worker.position)
	carrying.erase(worker)
	_clear_pose(worker)


func reconcile() -> void:
	for worker: RtsUnit in carrying.keys():
		if not worker.alive or worker.kind != "worker" or worker.in_training or worker.garrison_gate != null:
			drop(worker)
		elif not worker.orders.is_empty() and worker.orders[0].kind not in [RtsOrder.Kind.STATUE, RtsOrder.Kind.MOVE, RtsOrder.Kind.BOARD]:
			drop(worker)


func advance(worker: RtsUnit, order: RtsOrder, delta: float) -> void:
	var pickup := order.option.ends_with("|")
	if not valid(worker, order) or (count(worker) >= MAX_LOAD if pickup else count(worker) == 0):
		worker.finish_order()
		return
	var key := order.option.trim_suffix("|") if pickup else order.option.trim_prefix("|")
	var node: Node3D = heads[key] if pickup else bodies[key]
	var region := game.maps[worker.map_index]
	var target := region.world_to_cell(node.global_position)
	worker.intent = "拾取佛头" if pickup else "修复佛像"
	var cells := Rect2i(target, Vector2i.ONE) if pickup else Rect2i(target - Vector2i(1, 3), Vector2i(4, 5))
	if not game.approach(worker, cells, delta):
		if count(worker) > 0 and worker.approach_area == cells:
			var stop := region.cell_center(worker.approach_goal)
			var distance := Vector2(worker.position.x - stop.x, worker.position.z - stop.z).length()
			if pickup:
				worker.stone_pose.stow(distance)
			else:
				worker.stone_pose.offer(distance)
		return
	worker.face(node.global_position)
	if pickup:
		# 4423EF assigns ownership at contact, before showing the pickup.
		_load(worker, key)
		worker.stone_pose.lift(worker, node)
		worker.finish_order()
		return
	# 442290 consumes one head and calls 479CE0 on the same contact tick.
	var used: String = carrying[worker].pop_back()
	_remove(used)
	if count(worker) == 0:
		carrying.erase(worker)
	worker.stone_pose.handover(worker, count(worker))
	worker.finish_order()
	var reward := tier(game._draw_sample() % 100)
	_reward(worker, reward, node.position)
	_finish(key, used, 30 + game._draw_sample() % 10)


func advance_lift(worker: RtsUnit, delta: float) -> void:
	var pose := worker.stone_pose
	if pose.rising > Porter.RISE:
		# Close the final fraction of the adjacent tile while crouching.
		# The rig's pickup prop stays planted at the original contact point.
		var node: Node3D = heads[carrying[worker].back()]
		var gap := node.global_position - worker.global_position
		gap.y = 0
		var remaining := gap.length() - Porter.REACH * worker._model.scale.x
		if remaining > 0:
			var fraction := minf(1.0, delta / (pose.rising - Porter.RISE))
			worker.position = game.maps[worker.map_index].surface_position(worker.position + gap.normalized() * remaining * fraction)
		pose.contact(worker, node)
	worker.advance_worker_motion(delta)


static func tier(roll: int) -> int:
	for i in LIMITS.size():
		if roll < LIMITS[i]:
			return i + 1
	return 1


func _reward(worker: RtsUnit, result: int, point := Vector3.INF) -> void:
	var text := Rewards.new().grant(game, worker, result, point, bodies)
	_notice(worker, "修复佛像，得到%s。" % text if not text.is_empty() else "佛像已修复，附近没有可用空地。")


# The default CityAI_CitizenBaseData quota for task 19 is zero (46A50E).
# Explicit orders and saved porters still settle for their own faction.
func save(ref_id: Callable) -> Dictionary:
	reconcile()
	var loads := {}
	var ground := {}
	var rising := {}
	for key: String in heads:
		var node: Node3D = heads[key]
		ground[key] = [node.get_meta("statue_map"), node.position]
	for worker: RtsUnit in carrying:
		var id: int = ref_id.call(worker)
		loads[id] = carrying[worker].duplicate()
		rising[id] = worker.stone_pose.rising
	return {"version": 2, "completed": completed.duplicate(), "days": days_left.duplicate(), "loads": loads,
			"ground": ground, "serial": _serial, "seed": _seed, "rising": rising}


func restore(data: Dictionary, resolve: Callable) -> bool:
	for field in ["completed", "days", "loads", "ground", "rising"]:
		if not data.get(field, {}) is Dictionary:
			return false
		if (game == null or not game.config.skirmish.statues) and not data.get(field, {}).is_empty():
			return false
	if game == null or not game.config.skirmish.statues:
		return true
	var legacy: bool = not data.has("version")
	if not legacy and (data.version != 2 or not data.get("serial") is int or data.serial < 0 or not data.get("seed") is int \
			or not data.has_all(["days", "ground", "completed", "loads"]) or data.days.size() != data.completed.size()):
		return false
	if not legacy:
		for id in data.get("rising", {}):
			if not data.loads.has(id):
				return false
		# Validate ownership before rebuilding nodes. A carried item is also
		# represented by a hidden world node, but can have just one owner.
		var claimed := {}
		for keys in data.loads.values():
			if not keys is Array or keys.size() not in [1, 2, 3]:
				return false
			for key in keys:
				if not key is String or not data.ground.has(key) or claimed.has(key):
					return false
				claimed[key] = true
		_clear_world()
		_seed = data.seed
		_serial = data.serial
		for key in data.ground:
			var row: Variant = data.ground[key]
			if not key is String or key.is_empty() or "|" in key or not row is Array or row.size() != 2 or not row[0] is int \
					or row[0] < 0 or row[0] >= game.maps.size() or not row[1] is Vector3 or not row[1].is_finite() \
					or not game.maps[row[0]].playable_cells.has_point(game.maps[row[0]].world_to_cell(row[1])):
				return false
			if key.begins_with("field/") and (not key.trim_prefix("field/").is_valid_int() or int(key.trim_prefix("field/")) > _serial):
				return false
			_ground(key, row[0], row[1])
	else:
		# Old slots had one "head|body" order and at most one object per worker.
		for worker in game.units:
			for order: RtsOrder in worker.orders.duplicate():
				if order.kind != RtsOrder.Kind.STATUE:
					continue
				var keys: PackedStringArray = order.option.split("|")
				if keys.size() != 2 or not bodies.has(keys[1]) or order.map_index != bodies[keys[1]].get_meta("statue_map"):
					return false
				order.option = "|" + keys[1]
				order.point = bodies[keys[1]].position
				if keys[0] not in data.get("loads", {}).values():
					if not heads.has(keys[0]) and bodies.has(keys[0]):
						_ground(keys[0], order.map_index, bodies[keys[0]].position + Vector3(1.55, 0, 0.52))
					if not heads.has(keys[0]):
						return false
					var pick_order := RtsOrder.new(RtsOrder.Kind.STATUE, order.map_index, heads[keys[0]].position, null, keys[0] + "|")
					worker.orders.insert(worker.orders.find(order), pick_order)
	for body in data.get("completed", {}):
		var head: Variant = data.completed[body]
		var days: Variant = data.get("days", {}).get(body, 30 if legacy else 0)
		if not bodies.has(body) or not head is String or head.is_empty() or "|" in head or not days is int or days < 1 or days > 39 or head in completed.values():
			return false
		if legacy and not heads.has(head) and not bodies.has(head):
			return false
		if heads.has(head):
			if not legacy:
				return false
			_remove(head)
		_finish(body, head, days)
	for id in data.get("loads", {}):
		if not id is int:
			return false
		var worker := resolve.call(id) as RtsUnit
		var keys: Variant = [data.loads[id]] if legacy else data.loads[id]
		var rise: Variant = data.get("rising", {}).get(id, 0.0)
		if worker == null or not worker.alive or worker.kind != "worker" or not keys is Array or keys.size() not in [1, 2, 3] \
				or not rise is float or not is_finite(rise) or rise < 0 or rise > Porter.BEND + Porter.RISE:
			return false
		for key in keys:
			if legacy and not heads.has(key) and bodies.has(key):
				_ground(key, worker.map_index, worker.position)
			if not heads.has(key) or not heads[key].visible:
				return false
			_load(worker, key)
		if rise > 0:
			var source: Node3D = heads[keys.back()]
			if source.get_meta("statue_map") != worker.map_index or game._flat_distance(source.position, worker.position) > 2.0:
				return false
			worker.stone_pose.lift(worker, source)
			worker.stone_pose.rising = rise
		worker.stone_pose.animate(worker._model, 0.0)
	return true
