extends Node3D
class_name RtsRegion
## Ground geometry and passability stay local to a map, including when its viewport is hidden.

const BuildingPreviewGrid := preload("res://scripts/rts/map/building_preview_grid.gd")

@export var playable_cells := Rect2i(76, 76, 108, 108)
@export_range(0.01, 2.0) var max_step_height := 0.42

@onready var terrain: Terrain3D = get_node_or_null("Terrain")
@onready var wood_sources: Node3D = $WoodSources
@onready var placements: Node3D = $Placements

var path_grid := AStarGrid2D.new()
var crowd := preload("res://scripts/rts/units/ground_crowd.gd").new()
var _blocked: Dictionary[Vector2i, int] = {}
var _preview_walls: Dictionary[Vector2i, int] = {}
var _preview_profiles: Dictionary[RtsBuildingAccess, Rect2i] = {}
var _building_reservations: Dictionary[Vector2i, int] = {}
var _mine_contacts: Dictionary[Rect2i, Array] = {}
var _resource_cells: Dictionary[Vector2i, String] = {}
var building_entrances: Array[RtsBuildingAccess] = []


func _ready() -> void:
	if terrain != null and (not is_instance_valid(terrain.data) or not terrain.data.has_region(Vector2i.ZERO)):
		push_error("Missing Terrain3D region.")
		return
	path_grid.region = playable_cells
	path_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	path_grid.update()
	for z in range(playable_cells.position.y, playable_cells.end.y):
		for x in range(playable_cells.position.x, playable_cells.end.x):
			var cell := Vector2i(x, z)
			path_grid.set_point_solid(cell, not _ground_is_walkable(cell))
	for child in placements.get_children():
		var prop := child as Node3D
		if terrain != null:
			prop.position = surface_position(prop.position)
		if prop.has_meta("footprint"):
			occupy(footprint(prop.position, prop.get_meta("footprint")), 1)
	for child in wood_sources.get_children():
		var source := child as WoodSource
		source.position = surface_position(source.position)
		var cells := source.work_area(self)
		occupy(cells, 1)
		_resource_cells[cells.position] = source.resource_kind
		if source.mine != null:
			# The gallery stays in the mountain after the seam is exhausted.
			for offset in source.mine.rock_cells:
				occupy(Rect2i(cells.position + offset, Vector2i.ONE), 1)
				_resource_cells[cells.position + offset] = source.resource_kind
			var contacts: Array[Vector2i] = []
			for offset in source.mine.platform_cells:
				var cell := cells.position + offset
				contacts.append(cell)
				_resource_cells[cell] = source.resource_kind
				_building_reservations[cell] = _building_reservations.get(cell, 0) + 1
			_mine_contacts[cells] = contacts
		else:
			source.depleted.connect(_on_wood_depleted.bind(cells))
	for child in $Markers.get_children():
		var marker := child as Marker3D
		marker.position = surface_position(marker.position)


func world_to_cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x), floori(point.z))


static func flat_center(cell: Vector2i) -> Vector3:
	return Vector3(cell.x + 0.5, 0, cell.y + 0.5)


func cell_center(cell: Vector2i) -> Vector3:
	return surface_position(flat_center(cell))


func footprint(point: Vector3, size: Vector2i) -> Rect2i:
	return Rect2i(world_to_cell(point) - size / 2, size)


func ground_position(point: Vector3) -> Vector3:
	var height := terrain.data.get_height(point)
	point.y = height if is_finite(height) else 0.0
	return point


func surface_position(point: Vector3) -> Vector3:
	var ground := ground_position(point)
	for entrance in building_entrances:
		ground.y = maxf(ground.y, entrance.walking_height(point))
	return ground


func building_floor_hit(origin: Vector3, direction: Vector3, ground: Vector3) -> Vector3:
	var closest := ground
	var depth := origin.distance_squared_to(ground)
	for entrance in building_entrances:
		var hit := entrance.ray_hit(origin, direction)
		var distance := origin.distance_squared_to(hit)
		if distance < depth and hit.y >= ground_position(hit).y:
			closest = hit
			depth = distance
	return closest


func is_open(cell: Vector2i) -> bool:
	return path_grid.region.has_point(cell) and not path_grid.is_point_solid(cell)


func is_open_without_preview_walls(cell: Vector2i) -> bool:
	return playable_cells.has_point(cell) and not _blocked.has(cell) and _ground_is_walkable(cell)


func change_preview_access(entrance: RtsBuildingAccess, bounds: Rect2i, change: int) -> void:
	if change > 0:
		building_entrances.append(entrance)
		_preview_profiles[entrance] = bounds
	else:
		building_entrances.erase(entrance)
		_preview_profiles.erase(entrance)
	(path_grid as BuildingPreviewGrid).update_entrances(_preview_profiles)
	var cells := bounds.intersection(playable_cells)
	for z in range(cells.position.y, cells.end.y):
		for x in range(cells.position.x, cells.end.x):
			var cell := Vector2i(x, z)
			if not entrance.blocks_ground(Vector3(x + 0.5, 0, z + 0.5)):
				continue
			var count: int = _preview_walls.get(cell, 0) + change
			if count > 0:
				_preview_walls[cell] = count
			else:
				_preview_walls.erase(cell)
			path_grid.set_point_solid(cell, count > 0 or not is_open_without_preview_walls(cell))


func is_free(cells: Rect2i) -> bool:
	if not playable_cells.encloses(cells):
		return false
	for z in range(cells.position.y, cells.end.y):
		for x in range(cells.position.x, cells.end.x):
			if not is_free_cell(Vector2i(x, z)):
				return false
	return true


func is_free_cell(cell: Vector2i) -> bool:
	return is_open(cell) and not _building_reservations.has(cell)


func site_obstacle(blocked: Dictionary) -> String:
	# Prefer a named obstruction, even if an earlier cell hits the hillside behind it.
	var reason := "此处地形无法建造"
	for cell: Vector2i in blocked:
		if not playable_cells.has_point(cell):
			return "超出地图边界"
		match _resource_cells.get(cell, ""):
			"wood": return "地基上有树木"
			"iron": return "与铁矿重叠"
		if _building_reservations.has(cell):
			return "与农田或猪圈重叠"
		if _blocked.has(cell):
			reason = "地基上有障碍物"
	return reason


const FIELD_SIZE := Vector2i(6, 3)


func plot_areas(cells: Rect2i) -> Array[Rect2i]:
	# MODEL-036 reserves .JJJJ. / JJJJJJ / .JJJJ. and leaves its corners free.
	if cells.size == FIELD_SIZE:
		var p := cells.position
		return [Rect2i(p + Vector2i.RIGHT, Vector2i(4, 1)), Rect2i(p + Vector2i.DOWN, Vector2i(6, 1)),
				Rect2i(p + Vector2i(1, 2), Vector2i(4, 1))]
	return [cells]


func reserve_plot(cells: Rect2i, change: int) -> void:
	# Tilled ground permits walking but prevents a second job or building on top.
	for area in plot_areas(cells):
		for z in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				_reserve_cell(Vector2i(x, z), change)


func _reserve_cell(cell: Vector2i, change: int) -> void:
	var reserved: int = _building_reservations.get(cell, 0) + change
	if reserved > 0:
		_building_reservations[cell] = reserved
	else:
		_building_reservations.erase(cell)


func occupy(cells: Rect2i, change: int, entrance: RtsBuildingAccess = null) -> void:
	if entrance != null:
		if change > 0:
			building_entrances.append(entrance)
		else:
			building_entrances.erase(entrance)
	cells = cells.intersection(path_grid.region)
	for z in range(cells.position.y, cells.end.y):
		for x in range(cells.position.x, cells.end.x):
			var cell := Vector2i(x, z)
			if entrance != null and not entrance.blocks_ground(ground_position(Vector3(x + 0.5, 0, z + 0.5))):
				_reserve_cell(cell, change)
				continue
			var count: int = _blocked.get(cell, 0) + change
			if count > 0:
				_blocked[cell] = count
				path_grid.set_point_solid(cell)
			else:
				_blocked.erase(cell)
				path_grid.set_point_solid(cell, _preview_walls.has(cell) or not _ground_is_walkable(cell))


func nearest_open(point: Vector3, origin: Vector3) -> Vector2i:
	var cell := world_to_cell(point)
	if is_open(cell):
		return cell
	var start := world_to_cell(origin)
	for radius in range(1, 12):
		var best := start
		var best_distance := INF
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius:
					continue
				var candidate := cell + Vector2i(x, y)
				if is_open(candidate) and candidate.distance_squared_to(start) < best_distance:
					best_distance = candidate.distance_squared_to(start)
					best = candidate
		if best_distance < INF:
			return best
	return start


# Search before the building closes the grid. Occupied cells may be crossed
# on the way out, but every unit needs its own open stopping point.
func clearance_path(start: Vector2i, taken: Dictionary[Vector2i, bool]) -> Array[Vector2i]:
	const STEPS := [Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]
	var frontier: Array[Vector2i] = [start]
	var parent: Dictionary[Vector2i, Vector2i] = {start: start}
	var preview := path_grid as BuildingPreviewGrid
	var i := 0
	while i < frontier.size():
		var cell := frontier[i]
		i += 1
		for step: Vector2i in STEPS:
			var next := cell + step
			if parent.has(next) or not is_open(next):
				continue
			if preview != null and preview.closed_edges.has(Vector4i(cell.x, cell.y, next.x, next.y)):
				continue
			parent[next] = cell
			if not taken.has(next):
				var path: Array[Vector2i] = [next]
				while next != start:
					next = parent[next]
					path.append(next)
				path.reverse()
				return path
			frontier.append(next)
	return []


func interaction_cell(cells: Rect2i, origin: Vector3, reserved: Array[Vector2i] = []) -> Vector2i:
	var start := world_to_cell(origin)
	var nearest := start
	var best_distance := INF
	var border := cells.grow(1)
	for z in range(border.position.y, border.end.y):
		for x in range(border.position.x, border.end.x):
			var cell := Vector2i(x, z)
			if cells.has_point(cell) or not is_open(cell) or reserved.has(cell):
				continue
			var distance := cell.distance_squared_to(start)
			if distance < best_distance:
				best_distance = distance
				nearest = cell
	return nearest


# Sites reserve their marked runs before this search. Empty corners remain usable
# if they touch the site, even when they lie inside the overall bounding box.
func reachable_contact(cells: Rect2i, origin: Vector3, reserved: Array[Vector2i] = [], areas: Array[Rect2i] = []) -> Vector2i:
	var start := world_to_cell(origin)
	var runs := areas
	var unique: Dictionary[Vector2i, bool] = {}
	# Only use the opening's J cells. Some mine anchors are two blocked
	# tiles inside a cliff and have no walkable immediate neighbors.
	if runs.is_empty():
		if _mine_contacts.has(cells):
			# Fill the inner work positions first, leaving the outer planks
			# available for additional miners and return traffic.
			start = cells.position
			for cell: Vector2i in _mine_contacts[cells]:
				if is_open(cell) and not reserved.has(cell):
					unique[cell] = true
		else:
			runs = [cells]
	for run in runs:
		var border := run.grow(1)
		for z in range(border.position.y, border.end.y):
			for x in range(border.position.x, border.end.x):
				var cell := Vector2i(x, z)
				if not run.has_point(cell) and is_open(cell) and not reserved.has(cell):
					unique[cell] = true
	# A neighboring building can leave a disconnected pocket at the closest corner.
	var candidates := unique.keys()
	candidates.sort_custom(func(a: Vector2i, b: Vector2i):
		return a.distance_squared_to(start) < b.distance_squared_to(start))
	for cell in candidates:
		if not route(origin, cell).is_empty():
			return cell
	return Vector2i(-1, -1)


func route(origin: Vector3, destination: Vector2i) -> Array[Vector2i]:
	var start := nearest_open(origin, origin)
	if not is_open(start) or not is_open(destination):
		return []
	if path_grid is BuildingPreviewGrid:
		return path_grid.traversable_path(start, destination)
	return path_grid.get_id_path(start, destination)


func first_waypoint(origin: Vector3, path: Array[Vector2i]) -> int:
	# A* includes the current cell. Replanning mid-stride should not pull the unit
	# back to its center, unless that center is the destination or a necessary turn.
	if path.size() < 2 or path[0] != world_to_cell(origin):
		return 0
	if building_entrances.is_empty() or (origin.x == path[0].x + 0.5 and origin.z == path[0].y + 0.5):
		return 1
	var next := cell_center(path[1])
	for entrance in building_entrances:
		if entrance.blocks_segment(origin, next):
			return 0
	return 1


func is_water(_cell: Vector2i) -> bool:
	return false


func clear_shot(origin: Vector3, destination: Vector3, target: Rect2i, areas: Array[Rect2i] = [], across_water := false) -> bool:
	var steps := ceili(origin.distance_to(destination) * 2.0)
	for i in range(1, steps):
		var cell := world_to_cell(origin.lerp(destination, float(i) / steps))
		if target.has_point(cell):
			if areas.is_empty():
				return true
			for area in areas:
				if area.has_point(cell):
					return true
		if cell != world_to_cell(origin) and not is_open(cell):
			if across_water and is_water(cell):
				continue
			return false
	return true


func _ground_is_walkable(cell: Vector2i) -> bool:
	var sample := Vector3(cell.x + 0.5, 0, cell.y + 0.5)
	var height := terrain.data.get_height(sample)
	if not is_finite(height):
		return false
	for offset in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var adjacent := terrain.data.get_height(sample + offset)
		if not is_finite(adjacent) or absf(height - adjacent) > max_step_height:
			return false
	return true


func _on_wood_depleted(_source: WoodSource, cells: Rect2i) -> void:
	_resource_cells.erase(cells.position)
	occupy(cells, -1)
