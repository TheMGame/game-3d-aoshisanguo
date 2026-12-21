extends RefCounted
## Skirmish city walls run west to east, with the exterior on the +Z side.
## The gate post owns the middle nine columns of the crossing.

const GATE_HALF_SPAN := 4
const MARCH_DISTANCE := 10

var _region: RtsRegion
var _wall_z := PackedInt32Array()
var _inward := Vector2i.ZERO
var _exit := Rect2i()


func _init(region: RtsRegion, gate: Node3D) -> void:
	_region = region
	var layout: Variant = region.get("layout")
	if not layout is Dictionary or not layout.has("source_objects"):
		return
	var anchors: Array[Vector2] = []
	for row: Dictionary in layout.source_objects.objects:
		if int(row.class_index) in [37, 38]:
			anchors.append(Vector2(row.at[0], row.at[1]))
	if anchors.size() < 2:
		return
	anchors.sort_custom(func(a: Vector2, b: Vector2): return a.x < b.x)
	var bounds := region.playable_cells
	var center := region.world_to_cell(gate.global_position)
	var next := 1
	# The source lines change by at most one row per column. AStar forbids
	# crossing diagonally between solids. Extend both ends to the map edges.
	for x in range(bounds.position.x, bounds.end.x):
		while next < anchors.size() - 1 and anchors[next].x < x + 0.5:
			next += 1
		var a := anchors[next - 1]
		var b := anchors[next]
		var t := clampf(inverse_lerp(a.x, b.x, x + 0.5), 0.0, 1.0)
		var z := floori(lerpf(a.y, b.y, t))
		_wall_z.append(z)
		if absi(x - center.x) > GATE_HALF_SPAN:
			region.occupy(Rect2i(x, z, 1, 1), 1)


func is_exterior(point: Vector3) -> bool:
	return point.is_finite() and _outside(_region.world_to_cell(point))


func _outside(cell: Vector2i) -> bool:
	var bounds := _region.playable_cells
	return not _wall_z.is_empty() and bounds.has_point(cell) and cell.y > _wall_z[cell.x - bounds.position.x]


func land_entry(approach: Vector3) -> Vector3:
	_inward = Vector2i.ZERO
	_exit = Rect2i()
	if not is_exterior(approach):
		return approach
	# The source scans one tile in from the border. North lies inside the wall.
	var bounds := _region.playable_cells.grow(-1)
	var runs: Array[Dictionary] = []
	# A contiguous border run is connected, so one route query can test it.
	_runs(runs, Vector2i(bounds.position.x, bounds.end.y - 1), Vector2i.RIGHT, bounds.size.x, Vector2i.UP)
	_runs(runs, bounds.position, Vector2i.DOWN, bounds.size.y, Vector2i.RIGHT)
	_runs(runs, Vector2i(bounds.end.x - 1, bounds.position.y), Vector2i.DOWN, bounds.size.y, Vector2i.LEFT)
	runs.sort_custom(func(a: Dictionary, b: Dictionary): return a.length > b.length)
	for run in runs:
		var middle: Vector2i = run.start + run.step * (int(run.length) >> 1)
		if _region.route(approach, middle).is_empty():
			continue
		_inward = run.inward
		_exit = Rect2i(run.start, Vector2i.ONE + run.step * (run.length - 1))
		return _region.cell_center(middle)
	return approach


func _runs(result: Array[Dictionary], first: Vector2i, step: Vector2i, length: int, inward: Vector2i) -> void:
	var count := 0
	for i in length + 1:
		var cell := first + step * i
		if i < length and _outside(cell) and _region.is_open(cell):
			count += 1
		elif count > 0:
			result.append({"start": cell - step * count, "length": count, "step": step, "inward": inward})
			count = 0


func land_goal(entry: Vector3) -> Vector3:
	if _inward == Vector2i.ZERO:
		return entry
	var start := _region.world_to_cell(entry)
	var side := Vector2i(-_inward.y, _inward.x)
	for distance in range(MARCH_DISTANCE, 0, -1):
		for offset: int in [0, 1, -1]:
			var goal := start + _inward * distance + side * offset
			if _outside(goal) and _region.is_open(goal) and not _region.route(entry, goal).is_empty():
				return _region.cell_center(goal)
	return entry


func is_exit(point: Vector3) -> bool:
	if not is_exterior(point):
		return false
	var cell := _region.world_to_cell(point)
	return _exit.has_point(cell) or _exit.has_point(cell + _inward)


func nearest_exit(point: Vector3) -> Vector3:
	if not _exit.has_area() or not point.is_finite():
		return Vector3.INF
	var cell := _region.world_to_cell(point).clamp(_exit.position, _exit.end - Vector2i.ONE)
	if _region.is_open(cell):
		return _region.cell_center(cell - _inward if _region.is_open(cell - _inward) else cell)
	# A later construction may have covered the closest tile.
	var step := Vector2i(-_inward.y, _inward.x)
	for distance in range(1, _exit.get_area()):
		for side: int in [1, -1]:
			var candidate := cell + step * distance * side
			if _exit.has_point(candidate) and _region.is_open(candidate):
				return _region.cell_center(candidate)
	return Vector3.INF
