extends RefCounted
## Draws two separate, dry town sites and prepares their foundations in memory.

const MIN_CENTER_DISTANCE := 39.0
const MAX_CENTER_DISTANCE := 72.0
const SITE_STEP := 6
const BUILDING_EDGE := 6
const WATER_EDGE := 3
const MIN_GROUND_HEIGHT := -0.4
const MAX_FOUNDATION_RELIEF := 3.5


static func place(terrain: Terrain3D, entries: Array[Dictionary], definitions: Dictionary,
		playable: Rect2i, mines: Array, gates: Array[Vector3], random: RandomNumberGenerator) -> bool:
	var office: Dictionary
	var arch: Dictionary
	for entry in entries:
		if entry.kind == "office":
			office = entry
		elif entry.kind == "arch":
			arch = entry
	if office.is_empty() or arch.is_empty():
		return false
	var region := terrain.data.get_region(Vector2i.ZERO)
	var authored := region.get_map(Terrain3DRegion.TYPE_HEIGHT)
	var office_size := _size(definitions.office)
	var arch_size := _size(definitions.arch)
	var town_gates: Array[Vector2i] = []
	for gate in gates:
		town_gates.append(Vector2i(int(gate.x), int(gate.z)))
	var mines_2d: Array[Vector2i] = []
	for mine: Array in mines:
		mines_2d.append(Vector2i(int(mine[0]), int(mine[1])))
	var courts := _sites(authored, playable, office_size, mines_2d, town_gates)
	var arches := _sites(authored, playable, arch_size, mines_2d, town_gates)
	var selected_office := Vector2i.ZERO
	var selected_arch := Vector2i.ZERO
	var count := 0
	for court: Vector2i in courts:
		for candidate: Vector2i in arches:
			var distance := court.distance_squared_to(candidate)
			if distance < MIN_CENTER_DISTANCE * MIN_CENTER_DISTANCE or distance > MAX_CENTER_DISTANCE * MAX_CENTER_DISTANCE:
				continue
			count += 1
			if random.randi_range(1, count) == 1:
				selected_office = court
				selected_arch = candidate
	if count == 0:
		return false
	office.at = [selected_office.x, selected_office.y]
	arch.at = [selected_arch.x, selected_arch.y]

	var heights := authored.duplicate() as Image
	_level(heights, selected_office, office_size)
	_level(heights, selected_arch, arch_size)
	var runtime := region.duplicate() as Terrain3DRegion
	runtime.set_map(Terrain3DRegion.TYPE_HEIGHT, heights)
	terrain.data.add_region(runtime, false)
	terrain.data.update_maps(Terrain3DRegion.TYPE_HEIGHT, true, false)
	terrain.data.calc_height_range(true)
	return true


static func _size(definition: Dictionary) -> Vector2i:
	return Vector2i(int(definition.footprint[0]), int(definition.footprint[1]))


static func _sites(heights: Image, playable: Rect2i, size: Vector2i, mines: Array[Vector2i],
		gates: Array[Vector2i]) -> Array[Vector2i]:
	var sites: Array[Vector2i] = []
	var half := size / 2
	var safe_bounds := playable.grow(-2)
	# Keep town services and both spawn groups within the playable town.
	for z in range(20, playable.end.y - 19, SITE_STEP):
		for x in range(20, playable.end.x - 19, SITE_STEP):
			var center := Vector2i(x, z)
			var area := Rect2i(center - half, size)
			if not safe_bounds.encloses(area.grow(BUILDING_EDGE)):
				continue
			if mines.any(func(mine: Vector2i): return area.grow(4).has_point(mine)):
				continue
			if gates.any(func(gate: Vector2i): return area.grow(8).has_point(gate)):
				continue
			if _dry_and_gentle(heights, area.grow(WATER_EDGE)):
				sites.append(center)
	return sites


static func _dry_and_gentle(heights: Image, area: Rect2i) -> bool:
	var low := INF
	var high := -INF
	for z in range(area.position.y, area.end.y, 2):
		for x in range(area.position.x, area.end.x, 2):
			var height := heights.get_pixel(x, z).r
			if not is_finite(height) or height < MIN_GROUND_HEIGHT:
				return false
			low = minf(height, low)
			high = maxf(height, high)
	return high - low <= MAX_FOUNDATION_RELIEF


static func _level(heights: Image, center: Vector2i, size: Vector2i) -> void:
	var area := Rect2i(center - size / 2, size).grow(1)
	var rim := area.grow(BUILDING_EDGE - 1)
	var base := maxf(-0.12, heights.get_pixelv(center).r)
	for z in range(rim.position.y, rim.end.y):
		for x in range(rim.position.x, rim.end.x):
			var from_edge := Vector2(maxi(area.position.x - x, x - area.end.x),
				maxi(area.position.y - z, z - area.end.y)).max(Vector2.ZERO)
			var old := heights.get_pixel(x, z).r
			var height := lerpf(base, old, smoothstep(0.0, 5.0, from_edge.length()))
			heights.set_pixel(x, z, Color(height, 0, 0))
