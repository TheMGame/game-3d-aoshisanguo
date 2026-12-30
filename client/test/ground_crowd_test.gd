extends SceneTree
## Headless movement and optional --bench without models, terrain or combat AI.
const DT := 0.024
const NONE := Vector2i(-1, -1)
class Map extends RtsRegion:
	var route_calls := 0

	func ground_position(point: Vector3) -> Vector3:
		return point

	func route(origin: Vector3, destination: Vector2i) -> Array[Vector2i]:
		route_calls += 1
		return super.route(origin, destination)

class Walker extends RtsUnit:
	func play(_action: String, _period := 0.0, _offset := 0.0) -> void:
		pass

var region := Map.new()
var people: Array[RtsUnit] = []
var failed := 0
var checks := 0


func _initialize() -> void:
	region.playable_cells = Rect2i(0, 0, 128, 128)
	region.path_grid.region = region.playable_cells
	region.path_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	region.path_grid.update()
	if "--bench" in OS.get_cmdline_user_args():
		for n in [100, 300, 500, 1000]:
			_bench(n, 2.0)
			_bench(n, 1.65)
	else:
		_cases()
	_clear()
	region.free()
	print("Ground crowd: %d/%d checks passed" % [checks - failed, checks])
	quit(int(failed > 0))


func _unit(x: int, y: int, kind := "swordsman", side := 0) -> RtsUnit:
	var u := Walker.new()
	u.kind = kind
	u.side = side
	u.data = {"speed": 3.0 if kind == "worker" else 4.6, "worker_hud": kind == "worker"}
	u.position = region.cell_center(Vector2i(x, y))
	people.append(u)
	return u


func _move(u: RtsUnit, x: int, y: int) -> void:
	u.orders.append(RtsOrder.new(RtsOrder.Kind.MOVE, 0, region.cell_center(Vector2i(x, y))))


func _clear() -> void:
	for u in people:
		u.free()
	people.clear()
	region.path_grid.fill_solid_region(region.playable_cells, false)


func _index() -> void:
	region.crowd.begin_step(region.playable_cells)
	for u in people:
		if u.on_ground():
			region.crowd.add(u)
	region.crowd.settle(region)


func _sim(frames: int, label: String) -> void:
	var minimum := INF
	for i in frames:
		_index()
		for u in people:
			if u.orders.is_empty():
				continue
			var wanted := region.world_to_cell(u.orders.front().point)
			var goal := region.crowd.destination(u, region, wanted)
			if u.walk(region, goal, DT) == RtsUnit.Walk.ARRIVED:
				u.orders.clear()
				u.reset_path()
		for a in people.size():
			var x := people[a]
			for b in a:
				var y := people[b]
				minimum = minf(minimum, x.position.distance_to(y.position) - x.crowd_radius - y.crowd_radius)
		if people.all(func(u): return u.orders.is_empty()):
			break
	check(minimum >= -0.0001, label + " minimum gap %f" % minimum)
	for u in people:
		if not u.orders.is_empty():
			print("FAIL ", label," ",u.position, " via ",u._route[u._index] if u._index < u._route.size() else NONE," goal ",u._goal, " stuck ",u.crowd_stuck)
	check(people.all(func(u): return u.orders.is_empty()), label + " reaches all slots")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failed += 1


func _rally_slots() -> void:
	var flag := Vector2i(20, 20)
	_unit(20, 20)
	var first := _unit(20, 30)
	var second := _unit(20, 32)
	_index()
	region.route_calls = 0
	# The closest free cell is near the end of the scan.
	var slot := region.crowd.destination(first, region, flag)
	check(slot == Vector2i(20, 21) and region.route_calls == 1, "One path query for the nearest rally slot")
	check(region.crowd.destination(first, region, flag) == slot and region.route_calls == 1, "Reuse a reserved slot")
	check(region.crowd.destination(second, region, flag) == Vector2i(19, 21), "Skip reserved slot and break ties by x")
	_clear()
	_unit(20, 20)
	var walker := _unit(30, 30)
	# Leave the nearest cell open but seal all four approaches.
	for direction: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		region.path_grid.set_point_solid(Vector2i(21, 21) + direction)
	_index()
	region.route_calls = 0
	slot = region.crowd.destination(walker, region, flag)
	check(slot == Vector2i(21, 19) and region.route_calls == 2, "Skip a sealed slot and break ties by y")
	_clear()


func _cases() -> void:
	_rally_slots()
	var one := _unit(10, 10, "worker")
	var two := _unit(10, 10, "worker")
	for i in 15:
		_index()
	check(one.position.distance_to(two.position) >= 0.5999, "Legacy stack separates gradually")
	_clear()
	_move(_unit(8, 10), 21, 10)
	_move(_unit(21, 10), 8, 10)
	_sim(300, "head-on")
	_clear()
	_move(_unit(8, 10, "ballista"), 21, 10)
	_move(_unit(21, 10, "ballista"), 8, 10)
	_sim(400, "two large carts")
	_clear()
	var walker := _unit(9, 10)
	var idle := _unit(10, 10, "worker")
	idle.position.x -= 0.2
	var initial := idle.position
	_index()
	region.crowd.make_room(walker, region, idle.position)
	check(idle.position.distance_to(initial) > 0.0 and idle.position.distance_to(initial) <= 0.061, "An idle ally yields in small steps")
	_clear()
	_move(_unit(8, 10), 21, 10)
	_move(_unit(14, 4), 14, 16)
	_sim(300, "crossing")
	_clear()
	_move(_unit(9, 10, "worker"), 22, 10)
	_move(_unit(6, 10), 26, 10)
	_sim(450, "overtake")
	_clear()
	_move(_unit(7, 10), 23, 10)
	var enemy := _unit(15, 10, "worker", 1)
	var old := enemy.position
	_sim(300, "enemy")
	check(enemy.position == old, "Cannot displace an enemy")
	_clear()
	for i in 20:
		_move(_unit(8 + i % 4, 9 + i / 4), 24, 12)
	_sim(550, "rally")
	_clear()
	for i in 5:
		_move(_unit(8 + i, 10), 26 - i, 10)
	region.path_grid.fill_solid_region(Rect2i(13, 9, 8, 1), true)
	region.path_grid.fill_solid_region(Rect2i(13, 11, 8, 1), true)
	_sim(400, "single lane")


func _bench(count: int, spacing: float) -> void:
	_clear()
	for i in count:
		var unit := _unit(0, 0)
		unit.position = Vector3(5.5 + (i % 32) * spacing, 0.0, 5.5 + (i / 32) * spacing)
	var times := PackedFloat64Array()
	for tick in 110:
		var start := Time.get_ticks_usec()
		_index()
		for u in people:
			var p := Vector2(u.position.x, u.position.z)
			var step := region.crowd.motion(u, region, p, Vector2(0.10, 0))
			u.position += Vector3(step.x, 0, step.y)
		if tick >= 10:
			times.append((Time.get_ticks_usec() - start) * 0.001)
	times.sort()
	print("BENCH ", count, " spacing ", spacing, " movement + indexing (ms) p50=", times[50], " p95=", times[95])
