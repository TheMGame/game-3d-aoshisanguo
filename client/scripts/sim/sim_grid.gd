extends RefCounted
## Pure-logic map grid, perimeter ring search (WORLD-R001), startup placement (SCENARIO-R001),
## skirmish opening parameters (SCENARIO-R302), and cursor fog/priority stage (VISION-R001).

var map_id: String = ""
var width: int = 128
var height: int = 128
var base_walkable: PackedByteArray = PackedByteArray()
var occupancy: Dictionary = {} # Vector2i -> int (entity_id)
var _astar: AStarGrid2D


func configure_empty(id: String, w: int, h: int, default_walkable: bool = true) -> void:
	map_id = id
	width = w
	height = h
	base_walkable.resize(w * h)
	base_walkable.fill(1 if default_walkable else 0)
	occupancy.clear()
	_rebuild_astar()


func load_from_scene(scene: Dictionary) -> void:
	map_id = str(scene.get("id", ""))
	width = int(scene.get("width", 128))
	height = int(scene.get("height", 128))
	var raw: PackedByteArray = scene.get("cells_raw", PackedByteArray())
	if raw.is_empty() and scene.has("cells_b64"):
		raw = Marshalls.base64_to_raw(str(scene.get("cells_b64", "")))
	base_walkable.resize(width * height)
	for i in width * height:
		var off := i * 8
		if off + 6 <= raw.size():
			var flags := raw.decode_u16(off + 4)
			var ok := ((flags & 0x8000) == 0) and ((flags & 0x000F) != 0)
			base_walkable[i] = 1 if ok else 0
		else:
			base_walkable[i] = 0
	occupancy.clear()
	_rebuild_astar()


func _rebuild_astar() -> void:
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(0, 0, width, height)
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	for y in height:
		for x in width:
			if base_walkable[y * width + x] == 0:
				_astar.set_point_solid(Vector2i(x, y), true)


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func is_walkable(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return false
	if base_walkable[cell.y * width + cell.x] == 0:
		return false
	return not occupancy.has(cell)


func set_occupied(cell: Vector2i, entity_id: int) -> void:
	if not in_bounds(cell):
		return
	occupancy[cell] = entity_id
	if _astar != null:
		_astar.set_point_solid(cell, true)


func clear_occupied(cell: Vector2i) -> void:
	if not in_bounds(cell):
		return
	occupancy.erase(cell)
	if _astar != null:
		_astar.set_point_solid(cell, base_walkable[cell.y * width + cell.x] == 0)


func find_path(from_cell: Vector2i, to_cell: Vector2i) -> PackedVector2Array:
	if _astar == null or not in_bounds(from_cell) or not in_bounds(to_cell):
		return PackedVector2Array()
	return _astar.get_point_path(from_cell, to_cell, true)


static func find_perimeter_cell(w: int, h: int, center: Array, eligible: Array,
		radius_first: int, radius_last: int) -> Variant:
	# WORLD-R001: Perimeter ring search in right, top, left, bottom order with boundary guards.
	var cx := int(center[0])
	var cy := int(center[1])
	var good: Dictionary = {}
	for p in eligible:
		good[Vector2i(int(p[0]), int(p[1]))] = true
	for radius in range(radius_first, radius_last + 1):
		var l := maxi(0, cx - radius)
		var r := mini(w - 1, cx + radius)
		var t := maxi(0, cy - radius)
		var b := mini(h - 1, cy + radius)
		if r < w - 1:
			for y in range(t, b + 1):
				if good.has(Vector2i(r, y)):
					return [r, y]
		if t > 0:
			for x in range(l, r + 1):
				if good.has(Vector2i(x, t)):
					return [x, t]
		if l > 0:
			for y in range(t, b + 1):
				if good.has(Vector2i(l, y)):
					return [l, y]
		if b < h - 1:
			for x in range(l, r + 1):
				if good.has(Vector2i(x, b)):
					return [x, b]
	return null


static func startup_worker_search(active: bool, arch_position: Variant, office_position: Variant,
		placement_succeeds: Array) -> Dictionary:
	# SCENARIO-R001: Opening worker spawn center resolution and 5-attempt placement loop.
	if not active:
		return {"search_centers": [], "worker_create_calls": 0}
	var center: Array
	if arch_position != null:
		center = [int(arch_position[0]) - 8, int(arch_position[1]) + 4]
	elif office_position != null:
		center = [int(office_position[0]) - 9, int(office_position[1]) + 6]
	else:
		center = [1, 1]
	var centers: Array = []
	for _i in 5:
		centers.append(center.duplicate())
	var created := 0
	for ok in placement_succeeds:
		if bool(ok):
			created += 1
	return {"search_centers": centers, "worker_create_calls": created}


static func skirmish_opening_params(city_level: int, resource_level: int, population_roll: int) -> Dictionary:
	# SCENARIO-R302: Ordinary skirmish starting gold, stock, residents, morale and tax.
	var bases := [5, 8, 10]
	var golds := [150, 300, 600]
	var stocks := [100, 200, 300]
	var base: int = bases[city_level]
	return {
		"gold": golds[resource_level],
		"store_each": stocks[resource_level],
		"residents": 1000 * (base + (population_roll % base)),
		"morale": 85,
		"tax": 10,
	}


static func cursor_pick_stage(point: Array, side: int, candidates: Array,
		size: Array, fog: bool, covered: Array) -> Dictionary:
	# VISION-R001: Priority target (category 210, Manhattan <= 40) then fog gate.
	var px := int(point[0])
	var py := int(point[1])
	var best := 40
	var selected: Variant = null
	for cand: Array in candidates:
		var handle: Variant = cand[0]
		var c_side := int(cand[1])
		var category := int(cand[2])
		var ox := int(cand[3])
		var oy := int(cand[4])
		if c_side != side or category != 210:
			continue
		var dist := absi(ox - px) + absi(oy - py)
		if dist <= best:
			selected = handle
			best = dist
	if selected != null:
		return {"stage": "priority_target", "handle": selected}
	@warning_ignore("integer_division")
	var col := floori(float(px) / 32.0)
	@warning_ignore("integer_division")
	var row := floori(float(py) / 32.0)
	var within := col >= 0 and col < int(size[0]) and row >= 0 and row < int(size[1])
	var is_covered := false
	if within and fog:
		for c: Array in covered:
			if int(c[0]) == col and int(c[1]) == row:
				is_covered = true
				break
	return {
		"stage": "blocked_by_fog" if is_covered else "continue_search",
		"handle": null,
	}
