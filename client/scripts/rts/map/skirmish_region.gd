extends RtsRegion

const Connections := preload("res://scripts/rts/map/city_connections.gd")
const WORLD_CITY_PATH := "res://assets/buildings/world_city/world_city.glb"
const CITY_MODEL_SCALE := 23.45
const Occlusion := preload("res://scripts/rts/map/structure_occlusion.gd")

const FOREST_VARIANTS := [187, 188, 189, 190, 192, 207, 212, 223, 224, 225, 227, 228, 229, 230, 231, 234]
const Settlement := preload("res://scripts/rts/map/city_opening_placement.gd")
const Landscape := preload("res://scripts/rts/map/skirmish_landscape.gd")
const Langzhong := preload("res://scripts/rts/map/langzhong_landscape.gd")
const Relief := preload("res://scripts/rts/map/relief_landscape.gd")
const ReliefWater := preload("res://scripts/rts/map/relief_water.gd")
const ReliefProps := preload("res://scripts/rts/map/relief_props.gd")
const SourceMapArt := preload("res://scripts/rts/map/source_map_art.gd")
const SourcePlaceholder := preload("res://scripts/rts/map/source_placeholder.gd")
const COVER := preload("res://scenes/maps/exploration_cover.gdshader")
const WATER := preload("res://scenes/maps/lanxi_water.gdshader")
const GRASS_MODEL := preload("res://assets/environment/terrain/roadside_grass.glb")
const ROCK_MODEL := preload("res://assets/environment/terrain/river_rocks.glb")
const MineReserves := preload("res://scripts/rts/map/mine_reserves.gd")
static var grass_meshes: Array[Mesh]
static var rock_meshes: Array[Mesh]
var landscape: Landscape
var _details: ReliefProps
var gates: Array[Vector3] = []
var opening_sites: Array[Dictionary] = []
var building_types: Dictionary
var site_random: RandomNumberGenerator
var randomized_opening := false
var clearings: Array[Vector3] = []
var map_edges: Array = []
var world_cities: Array[Dictionary] = []
var _city_footprint: Array[Vector2i] = []
var city_markers: Dictionary[int, Node3D] = {}
var fog_mask := Image.create_empty(Landscape.SIZE, Landscape.SIZE, false, Image.FORMAT_RG8)
var fog_texture: ImageTexture
@export_file("*.json") var preview_layout_file := ""
@export_file("*.json") var preview_objects_file := ""
@export_range(0, 4) var preview_region := 0
var layout: Dictionary
var overview: ImageTexture
var surveyed := Image.create_empty(Landscape.SIZE, Landscape.SIZE, false, Image.FORMAT_RGB8)
var _sight: Dictionary[Vector2i, int] = {}
var _next_sight: Dictionary[Vector2i, int] = {}
var _sight_counts := PackedInt32Array()
var hidden_props: Dictionary[Vector2i, Array] = {}
var overview_changed := false
var minimap_revision := 0
var has_exploration := false
var source_map := false
var scouting := false


func _ready() -> void:
	if layout.is_empty() and not preview_layout_file.is_empty():
		layout = JSON.parse_string(FileAccess.get_file_as_string(preview_layout_file))[preview_region]
		if not preview_objects_file.is_empty():
			layout.source_objects = JSON.parse_string(FileAccess.get_file_as_string(preview_objects_file))
	if layout.is_empty():
		var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/mission.json"))
		layout = JSON.parse_string(FileAccess.get_file_as_string(config.layout))[preview_region]
		var connections := Connections.new(config)
		map_edges = connections.edges[preview_region]
		if preview_region == Connections.FIELD:
			world_cities = connections.cities
	source_map = layout.has("source_objects")
	if source_map:
		path_grid = BuildingPreviewGrid.new()
		if not world_cities.is_empty() and layout.source_objects.models.has("MODEL-048"):
			_build_city_footprint(layout.source_objects.models["MODEL-048"])
		var edge := playable_cells.size.x
		fog_mask = Image.create_empty(edge, edge, false, Image.FORMAT_RG8)
		surveyed = Image.create_empty(edge, edge, false, Image.FORMAT_RGB8)
	if not source_map and grass_meshes.is_empty():
		grass_meshes = _model_meshes(GRASS_MODEL)
		rock_meshes = _model_meshes(ROCK_MODEL)
	terrain.set_camera($CameraRig/Camera3D)
	if layout.get("terrain_3d", false):
		landscape = Relief.new(layout)
		$CameraRig.follow_terrain = false
	else:
		landscape = Langzhong.new(layout) if layout.has("ground") else Landscape.new(layout)
	if not terrain.data.has_region(Vector2i.ZERO):
		landscape.prepare(terrain)
	for edge: Dictionary in map_edges:
		if edge.terrain == "road" and not edge.field:
			gates.append(edge.point)
	for city: Dictionary in world_cities:
		var point: Vector3 = city.center
		clearings.append(Vector3(point.x, 18.0, point.z))
	if not source_map:
		landscape.prepare_connections(terrain, map_edges, world_cities)
	if not source_map and site_random != null:
		randomized_opening = Settlement.place(terrain, opening_sites, building_types,
			playable_cells, layout.mines, gates, site_random)
		if not randomized_opening:
			push_warning("Using authored town sites because no separated dry plots were found.")
	for entry in opening_sites:
		var radius := 22.0 if entry.kind == "office" else 13.0
		clearings.append(Vector3(entry.at[0], radius, entry.at[1] + 4.0))
	if not layout.has("ground"):
		landscape.paint_settlement_ground(terrain, clearings)
	landscape.read_overview(terrain)
	var standalone := get_parent() is Window
	scouting = not standalone and (not source_map or layout.get("scouting", false))
	if not scouting:
		fog_mask.fill(Color.WHITE)
		surveyed = landscape.colors.duplicate()
	else:
		reset_exploration()
	overview = ImageTexture.create_from_image(surveyed)
	fog_texture = ImageTexture.create_from_image(fog_mask)
	if landscape is Relief:
		ReliefWater.add_to(self, landscape.heights, Relief.WATER_LEVEL)
	elif not layout.has("ground"):
		_make_water()
	if scouting:
		_add_fog_pass()
	_populate()
	super._ready()
	for source: WoodSource in wood_sources.get_children():
		source.depleted.connect(_resource_depleted)
	if landscape is Relief:
		for prop: Node3D in placements.get_children():
			if prop.get_meta("model_id", "") == "MODEL-124":
				ReliefWater.splash(prop, Relief.WATER_LEVEL)
		_details = ReliefProps.new()
		_details.name = "ReliefProps"
		add_child(_details)
		_details.setup(self, layout, (landscape as Relief).masks, Relief.WATER_LEVEL)
	if source_map or standalone:
		return
	var cities := city_markers.values()
	for collection: Node3D in [placements, wood_sources]:
		for prop: Node3D in collection.get_children():
			# The fog pass uncovers each wall as scouts approach the city.
			if prop in cities:
				continue
			var cell := world_to_cell(prop.position)
			if not hidden_props.has(cell):
				hidden_props[cell] = []
			hidden_props[cell].append(prop)
			prop.hide()


func reserve_plot(cells: Rect2i, change: int) -> void:
	super.reserve_plot(cells, change)
	if _details != null:
		_details.cover(cells, change)


func cover_foundation(area: Rect2i, change: int) -> void:
	if _details != null:
		_details.cover(area.grow(1), change)


func ground_position(point: Vector3) -> Vector3:
	if not landscape is Relief:
		return super.ground_position(point)
	if not playable_cells.has_point(world_to_cell(point)):
		return Vector3(point.x, 0, point.z)
	# get_height() returns a single vertex. Sample the actual triangle for
	# footsteps, picking and props, including the last cell at the map edge.
	var end := float(Relief.SIZE - 1) - 0.0001
	var probe := Vector3(clampf(point.x, 0.0, end), 0.0, clampf(point.z, 0.0, end))
	point.y = terrain.data.get_surface_height(probe)
	return point


func ground_hit(origin: Vector3, direction: Vector3) -> Vector3:
	if landscape is Relief:
		var hit := (landscape as Relief).ray_hit(self, origin, direction)
		return building_floor_hit(origin, direction, hit)
	var depth := -origin.y / direction.y
	for i in 5:
		var sample := ground_position(origin + direction * depth)
		depth = (sample.y - origin.y) / direction.y
	return building_floor_hit(origin, direction, ground_position(origin + direction * depth))


func _populate() -> void:
	if layout.has("source_objects"):
		_populate_source_objects(layout.source_objects)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(layout.get("seed", 303))
	for row: Array in layout.get("trees", []):
		_plant_tree(_location(row), rng)
	for patch: Array in layout.get("groves", []):
		var center := Vector2(patch[0], patch[1])
		var extent := Vector2(patch[2], patch[3])
		for z in range(-int(extent.y), int(extent.y), 4):
			for x in range(-int(extent.x), int(extent.x), 4):
				var at := center + Vector2(x + rng.randf_range(-1.5, 1.5), z + rng.randf_range(-1.5, 1.5))
				if ((at - center) / extent).length() > rng.randf_range(0.75, 1.06):
					continue
				var cell := Vector2i(at.floor())
				if not playable_cells.grow(-2).has_point(cell) or not _ground_is_walkable(cell) or landscape.road_distance(at) < 5.5 or _in_clearing(at):
					continue
				_plant_tree(Vector3(at.x, 0, at.y), rng)
	for ore: Array in layout.mines:
		var deposit := WoodSource.new()
		deposit.resource_kind = "iron"
		deposit.capacity = int(ore[2])
		deposit.position = _location(ore)
		deposit.mine = WoodSource.IronMine.new({}, deposit.position.x > playable_cells.get_center().x)
		deposit.add_child(deposit.mine)
		wood_sources.add_child(deposit)
	if layout.has("walls"):
		_add_city_walls()
		_dress_lane_edges(rng)
	_populate_ground_details(rng)
	for ford: float in layout.get("fords", []):
		_mark_crossing(ford, rng)
	for edge: Dictionary in map_edges:
		if edge.terrain == "road" and not edge.field:
			_add_gate(edge.point, edge.axis)
	for city: Dictionary in world_cities:
		_add_world_city(city)


func _populate_source_objects(data: Dictionary) -> void:
	var walls := preload("res://scripts/rts/map/source_wall_line.gd").build(data, layout.ground)
	# Seed 38 preserves the standalone Langzhong inspection samples 0,1,2.
	# Actual matches supply one stream shared across all their regions.
	var reserves: MineReserves = layout.get("mine_reserves", MineReserves.new(38))
	var mines: Dictionary[Vector2i, WoodSource] = {}
	for record: Dictionary in data.objects:
		var model: Dictionary = data.models[record.model_id]
		var model_class := int(record.class_index)
		var reserve := 0
		var visual: Node3D = walls.get(int(record.source_index))
		if model_class == 9:
			reserve = reserves.draw()
			# Five deposits at the same Yanchen anchor share one physical entrance.
			var cell := Vector2i(record.at[0], record.at[1])
			if mines.has(cell):
				mines[cell].capacity += reserve
				mines[cell].remaining += reserve
				continue
			visual = WoodSource.IronMine.new(model, record.model_id in ["MODEL-239", "MODEL-242"],
					layout.get("ground", []), cell)
		if record.model_id == "MODEL-048" and not world_cities.is_empty():
			var point := Vector3(record.at[0], 0, record.at[1])
			for city: Dictionary in world_cities:
				if city.center == point:
					visual = _world_city_model(city)
					break
		if visual == null:
			visual = SourceMapArt.make(record, model.label)
			if visual != null and data.map_id == "small17_langzhong_128" and record.model_id == "MODEL-141":
				SourceMapArt.add_detached_head(visual)
		if visual == null:
			visual = SourcePlaceholder.make(model.label)
		var instance: Node3D = visual
		var parent_node := placements
		if model_class == 30 or model_class == 9:
			var source := WoodSource.new()
			source.resource_kind = "wood" if model_class == 30 else "iron"
			if model_class == 9:
				source.mine = visual
				mines[Vector2i(record.at[0], record.at[1])] = source
				source.capacity = reserve
			else:
				source.capacity = int(record.capacity)
				source.set_meta("canopy_height", visual.get_meta("canopy_height", 2.6))
			visual.name = "Canopy"
			source.add_child(visual)
			instance = source
			parent_node = wood_sources
		elif model_class == 37:
			# The preview reserves the wall anchor. Its full original movement mask is unresolved.
			instance.set_meta("footprint", Vector2i.ONE)
		instance.name = "Source_%03d" % int(record.source_index)
		instance.set_meta("source_index", int(record.source_index))
		instance.set_meta("model_id", record.model_id)
		instance.set_meta("class_index", model_class)
		instance.position = Vector3(record.at[0], 0, record.at[1])
		parent_node.add_child(instance)


func _plant_tree(at: Vector3, rng: RandomNumberGenerator) -> void:
	var tree := WoodSource.new()
	tree.position = at
	tree.scale = Vector3(rng.randf_range(0.9, 1.07), rng.randf_range(0.91, 1.1), rng.randf_range(0.92, 1.06))
	tree.rotation.y = rng.randf_range(0, TAU)
	var index := int(at.x * 31 + at.z * 13) + rng.randi_range(0, 3)
	var canopy := SourceMapArt.Trees.make(FOREST_VARIANTS[posmod(index, FOREST_VARIANTS.size())], index)
	canopy.name = "Canopy"
	tree.set_meta("canopy_height", canopy.get_meta("canopy_height"))
	tree.add_child(canopy)
	wood_sources.add_child(tree)


func _populate_ground_details(rng: RandomNumberGenerator) -> void:
	var bounds := Rect2(playable_cells.grow(-3))
	for patch in 160:
		var center := Vector2(
			rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y))
		var channel := landscape.river_distance(center)
		var bank := channel > -0.5 and channel < 4.5
		var road := landscape.road_distance(center)
		var verge := road > 3.0 and road < 6.0
		if not bank and not verge and landscape.noise.get_noise_2dv(center) < 0.08:
			continue
		var rocky := rng.randf() < (0.44 if bank else 0.15)
		var meshes := rock_meshes if rocky else grass_meshes
		for i in rng.randi_range(3, 7):
			var spot := center + Vector2.from_angle(rng.randf_range(0.0, TAU)) * rng.randf_range(0.0, 2.4)
			if not bounds.has_point(spot) or _in_clearing(spot) or landscape.road_distance(spot) < 2.8:
				continue
			var point := ground_position(Vector3(spot.x, 0, spot.y))
			if point.y < Landscape.WATER_HEIGHT + 0.15:
				continue
			var scale_3d := rng.randf_range(0.28, 0.85) if rocky else rng.randf_range(1.5, 3.7)
			var detail := _detail(meshes[rng.randi_range(0, meshes.size() - 1)], point, rng, scale_3d)
			if not rocky:
				detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			placements.add_child(detail)


func _in_clearing(point: Vector2) -> bool:
	for center in clearings:
		if point.distance_squared_to(Vector2(center.x, center.z)) < center.y * center.y:
			return true
	return false


func _dress_lane_edges(rng: RandomNumberGenerator) -> void:
	for lane in landscape.roads:
		var start := Vector2(lane.x, lane.y)
		var end := Vector2(lane.z, lane.w)
		var normal := start.direction_to(end).orthogonal()
		for i in ceili(start.distance_to(end) * 0.8):
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var edge := start.lerp(end, rng.randf()) + normal * rng.randf_range(2.2, 3.8) * side
			if landscape.road_distance(edge) < 2.1:
				continue
			for tuft in rng.randi_range(2, 4):
				var point := edge + Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(0, 0.8)
				var grass := grass_meshes[rng.randi_range(0, grass_meshes.size() - 1)]
				var clump := _detail(grass, Vector3(point.x, 0, point.y), rng, rng.randf_range(1.2, 2.1))
				clump.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				placements.add_child(clump)


func _mark_crossing(z: float, rng: RandomNumberGenerator) -> void:
	var banks := float(layout.river[3]) + 3.5
	for side: float in [-1.0, 1.0]:
		var point := Vector3(landscape.river_center(z) + side * banks, 0, z)
		for offset: float in [-2.9, 2.9]:
			var post := Node3D.new()
			post.position = point + Vector3.BACK * offset
			placements.add_child(post)
			_block(post, Vector3(0, 0.49, 0), Vector3(0.16, 0.98, 0.16), Color("#695242"))
			_block(post, Vector3(0, 0.81, 0), Vector3(0.19, 0.12, 0.19), Color("#b69a66"))
			var stone := _detail(rock_meshes[0], post.position + Vector3.RIGHT * side * 0.75, rng, 0.65)
			placements.add_child(stone)


func _add_city_walls() -> void:
	# The imported wall anchors follow the city boundary west to east. Leave the gate passage open.
	var gate := _location(layout.gates[0])
	_add_gate(gate, Vector3.BACK)
	var stone := _ink(Color("#88887b"))
	stone.albedo_texture = preload("res://assets/environment/terrain/gravel_albedo_height.png")
	stone.uv1_triplanar = true
	stone.uv1_scale = Vector3.ONE * 0.5
	var wall_path: Array[Vector3] = []
	for row: Array in layout.walls:
		var anchor := _location(row)
		if not wall_path.is_empty() and wall_path.back().x < gate.x and anchor.x > gate.x:
			wall_path.append(gate)
		wall_path.append(anchor)
		if int(row[2]) == 52:
			var tower := Node3D.new()
			tower.position = anchor
			tower.set_meta("footprint", Vector2i(3, 3))
			placements.add_child(tower)
			_block(tower, Vector3.UP * 2.0, Vector3(3.4, 4, 3.4), Color("#77766a"))
			_block(tower, Vector3.UP * 4.1, Vector3(3.8, 0.35, 3.8), Color("#605d51"))
	for i in range(1, wall_path.size()):
		var a := wall_path[i-1]
		var b := wall_path[i]
		var axis := (b - a).normalized()
		if a == gate:
			a += axis * 3.3
		if b == gate:
			b -= axis * 3.3
		var length := a.distance_to(b)
		var section := Node3D.new()
		section.position = (a + b) * 0.5
		section.rotation.y = -atan2(axis.z, axis.x)
		placements.add_child(section)
		_block(section, Vector3.UP * 1.38, Vector3(length + 0.12, 2.76, 1.4), Color.WHITE)
		(section.get_child(0) as MeshInstance3D).material_override = stone
		for j in ceili(length / 1.25):
			_block(section, Vector3(j * 1.25 - length * 0.5 + 0.4, 2.96, 0.45),
					Vector3(0.72, 0.55, 0.52), Color("#898778"))
		for j in range(ceili(length) + 1):
			var blocker := Marker3D.new()
			blocker.position = a.lerp(b, minf(j / length, 1.0))
			blocker.set_meta("footprint", Vector2i.ONE)
			placements.add_child(blocker)


func _add_gate(at: Vector3, axis: Vector3) -> void:
	var gate := Node3D.new()
	gate.position = at
	gate.rotation.y = PI * 0.5 if absf(axis.x) > 0.5 else 0.0
	placements.add_child(gate)
	for direction in [-1, 1]:
		var offset := float(direction) * 3.15
		var pier := Marker3D.new()
		pier.position = at + Vector3(axis.z, 0, -axis.x) * offset
		pier.set_meta("footprint", Vector2i(3, 2) if absf(axis.x) > 0.5 else Vector2i(2, 3))
		placements.add_child(pier)
		_block(gate, Vector3(offset, 0.82, 0), Vector3(2.15, 1.65, 2.8), Color("#6e6759"))
		_block(gate, Vector3(offset, 2.55, 0), Vector3(1.38, 2.2, 1.8), Color("#665143"))
		_block(gate, Vector3(offset, 3.78, 0), Vector3(2.4, 0.32, 2.65), Color("#424846"))
	_block(gate, Vector3(0, 3.65, 0), Vector3(5, 0.49, 1.9), Color("#513e31"))
	var roof := MeshInstance3D.new()
	var tiles := PrismMesh.new()
	tiles.size = Vector3(8.6, 1.16, 2.9)
	roof.mesh = tiles
	roof.position.y = 4.55
	roof.material_override = _ink(Color("#424846"))
	gate.add_child(roof)
	Occlusion.mark_structure(gate)


func _add_world_city(city: Dictionary) -> void:
	placements.add_child(_world_city_model(city))


func _world_city_model(city: Dictionary) -> Node3D:
	var scene := load(WORLD_CITY_PATH) as PackedScene
	var marker := Node3D.new()
	city_markers[int(city.map)] = marker
	marker.position = city.center
	marker.rotation.y = city.yaw
	marker.set_meta("footprint", Vector2i.ONE * Connections.CITY_RADIUS * 2)
	var model := scene.instantiate() as Node3D
	model.scale = Vector3.ONE * CITY_MODEL_SCALE
	marker.add_child(model)
	# Each face of world_city.glb has a 3.75 x 5.25 passage. The door art
	# is static here, independent of the gate in the playable city.
	var facade := preload("res://assets/buildings/gate/gate.glb").instantiate()
	var inset := Transform3D(Basis.from_scale(Vector3(0.87, 1.10, 0.82)), Vector3(0.07, -0.29, 6.45))
	for part in ["LeftDoor", "RightDoor"]:
		var leaf := facade.get_node(part) as MeshInstance3D
		for face in 4:
			var panel := MeshInstance3D.new()
			panel.mesh = leaf.mesh
			panel.transform = (inset * leaf.transform).rotated(Vector3.UP, face * PI / 2.0)
			marker.add_child(panel)
	facade.free()
	return marker


func _build_city_footprint(model: Dictionary) -> void:
	# 4AC38C..4AC4C8 marks the object occupying a newly explored cell.
	var offset := Vector2i(int(model.mask_origin[0]) - int(model.anchor[0]),
			int(model.mask_origin[1]) - int(model.anchor[1]))
	for y in model.mask_rows.size():
		var row: String = model.mask_rows[y]
		for x in row.length():
			if row[x] != ".":
				_city_footprint.append(offset + Vector2i(x, y))


func is_world_city_explored(city: Dictionary) -> bool:
	if is_explored(city.center):
		return true
	if not _city_footprint.is_empty():
		var anchor := world_to_cell(city.center)
		for offset in _city_footprint:
			var cell := anchor + offset
			if playable_cells.has_point(cell) and fog_mask.get_pixelv(cell).r > 0.0:
				return true
		return false
	# Procedural maps have square walls and no source model mask.
	var extent := Vector2i.ONE * Connections.CITY_RADIUS
	var cells := Rect2i(world_to_cell(city.center) - extent, extent * 2 + Vector2i.ONE)
	cells = cells.intersection(playable_cells)
	for z in range(cells.position.y, cells.end.y):
		for x in range(cells.position.x, cells.end.x):
			if fog_mask.get_pixel(x, z).r > 0.0:
				return true
	return false


func world_city_at(origin: Vector3, direction: Vector3, discovered: Callable) -> int:
	var best := INF
	var index := -1
	for city: Dictionary in world_cities:
		var hit: Variant = world_city_bounds(city).intersects_ray(origin, direction)
		if hit is Vector3 and origin.distance_squared_to(hit) < best and discovered.call(city.map):
			best = origin.distance_squared_to(hit)
			index = int(city.map)
	return index


func world_city_bounds(city: Dictionary) -> AABB:
	var radius := Connections.CITY_RADIUS
	var marker := city_markers.get(int(city.map)) as Node3D
	var center := marker.position if marker != null else ground_position(city.center)
	var corner := center - Vector3(radius, 0, radius)
	return AABB(corner, Vector3(radius * 2, 15, radius * 2))


func _add_fog_pass() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var fog := MeshInstance3D.new()
	fog.name = "FogOfWar"
	fog.mesh = quad
	fog.position.z = -1.0
	fog.extra_cull_margin = 2.0
	fog.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = COVER
	material.render_priority = Material.RENDER_PRIORITY_MAX
	material.set_shader_parameter("visibility_texture", fog_texture)
	material.set_shader_parameter("map_size", float(playable_cells.size.x))
	fog.material_override = material
	$CameraRig/Camera3D.add_child(fog)


func _make_water() -> void:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var bed := Image.create_empty(Landscape.SIZE, Landscape.SIZE, false, Image.FORMAT_RF)
	for z in Landscape.SIZE:
		for x in Landscape.SIZE:
			bed.set_pixel(x, z, Color(ground_position(Vector3(x, 0, z)).y, 0, 0))
		var center := landscape.river_center(float(z))
		var width := float(layout.river[3]) + 5.2
		vertices.append(Vector3(center - width, Landscape.WATER_HEIGHT, z))
		vertices.append(Vector3(center + width, Landscape.WATER_HEIGHT, z))
		if z < Landscape.SIZE - 1:
			var index := z * 2
			indices.append_array([index, index + 1, index + 2, index + 1, index + 3, index + 2])
	for segment in landscape.edge_water:
		var a := Vector2(segment.x, segment.y)
		var b := Vector2(segment.z, segment.w)
		var across := (b - a).normalized().orthogonal() * 6.0
		var first := vertices.size()
		for at in [a - across, a + across, b - across, b + across]:
			vertices.append(Vector3(at.x, Landscape.WATER_HEIGHT, at.y))
		indices.append_array([first, first + 1, first + 2, first + 1, first + 3, first + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var surface := MeshInstance3D.new()
	surface.mesh = mesh
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = WATER
	material.set_shader_parameter("bed_height", ImageTexture.create_from_image(bed))
	material.set_shader_parameter("water_height", Landscape.WATER_HEIGHT)
	surface.material_override = material
	add_child(surface)


static func _model_meshes(scene: PackedScene) -> Array[Mesh]:
	var model := scene.instantiate() as Node3D
	var meshes: Array[Mesh] = []
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		meshes.append(node.mesh)
		for i in node.mesh.get_surface_count():
			var material := node.mesh.surface_get_material(i) as StandardMaterial3D
			if material != null and material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				material.alpha_scissor_threshold = 0.34
	model.free()
	return meshes


func _detail(mesh: Mesh, at: Vector3, rng: RandomNumberGenerator, size: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.scale = Vector3.ONE * size
	node.rotation.y = rng.randf_range(0, TAU)
	return node


func _location(pair: Array) -> Vector3:
	return Vector3(float(pair[0]) + 0.5, 0, float(pair[1]) + 0.5)


func _block(parent_node: Node3D, point: Vector3, size: Vector3, color: Color) -> void:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _ink(color)
	node.mesh = mesh
	node.position = point
	parent_node.add_child(node)


func _ink(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.96
	return material


func _resource_depleted(_source: WoodSource) -> void:
	minimap_revision += 1


func reset_exploration() -> void:
	has_exploration = false
	_sight.clear()
	_next_sight.clear()
	_sight_counts.resize(fog_mask.get_width() * fog_mask.get_height())
	_sight_counts.fill(0)
	fog_mask.fill(Color.BLACK)
	surveyed.fill(Color("#090d0b"))
	overview_changed = true
	minimap_revision += 1


func reveal(point: Vector3, radius: int, strict := false) -> void:
	if not scouting:
		return
	_mark_sight(world_to_cell(point), radius, 0, strict)


func observe(point: Vector3, radius: int) -> void:
	if not scouting:
		return
	var center := world_to_cell(point)
	_next_sight[center] = maxi(_next_sight.get(center, 0), radius)


# A zero change explores terrain without contributing to current vision.
func _mark_sight(center: Vector2i, radius: int, change: int, strict := false) -> void:
	var width := fog_mask.get_width()
	for y in range(maxi(playable_cells.position.y, center.y - radius), mini(playable_cells.end.y, center.y + radius + 1)):
		var span := floori(sqrt(radius * radius - (y - center.y) * (y - center.y)))
		for x in range(maxi(playable_cells.position.x, center.x - span), mini(playable_cells.end.x, center.x + span + 1)):
			if strict and roundi(center.distance_to(Vector2i(x, y))) >= radius:
				continue
			if change != 0:
				var index := y * width + x
				_sight_counts[index] += change
				# Only the first observer and the last departure change a pixel.
				if _sight_counts[index] != (1 if change > 0 else 0):
					continue
			elif fog_mask.get_pixel(x, y).r > 0.0:
				continue
			var cell := Vector2i(x, y)
			_set_explored_cell(cell, change > 0)
			if change < 0 or not hidden_props.has(cell):
				continue
			for prop: Node3D in hidden_props[cell]:
				if is_instance_valid(prop):
					prop.show()
			hidden_props.erase(cell)


func _set_explored_cell(cell: Vector2i, visible_now: bool) -> void:
	has_exploration = true
	# Current visibility changes the texture in place. Only discoveries add markers.
	if fog_mask.get_pixelv(cell).r == 0.0:
		minimap_revision += 1
	fog_mask.set_pixelv(cell, Color(1.0, float(visible_now), 0.0))
	var ink := landscape.colors.get_pixelv(cell)
	surveyed.set_pixelv(cell, ink if visible_now else ink.darkened(0.46))
	overview_changed = true


func is_explored(point: Vector3) -> bool:
	var cell := world_to_cell(point)
	return playable_cells.has_point(cell) and fog_mask.get_pixelv(cell).r > 0.0


func can_see(point: Vector3) -> bool:
	var cell := world_to_cell(point)
	return playable_cells.has_point(cell) and fog_mask.get_pixelv(cell).g > 0.0


func refresh_overview() -> void:
	if not scouting:
		return
	if _sight != _next_sight:
		# Add new circles first so their overlap with the old ones stays lit.
		for center in _next_sight:
			if _next_sight[center] != _sight.get(center, -1):
				_mark_sight(center, _next_sight[center], 1)
		for center in _sight:
			if _sight[center] != _next_sight.get(center, -1):
				_mark_sight(center, _sight[center], -1)
		_sight = _next_sight
	_next_sight = {}
	if overview_changed:
		overview.update(surveyed)
		fog_texture.update(fog_mask)
		overview_changed = false


func is_water(cell: Vector2i) -> bool:
	return playable_cells.has_point(cell) and layout.has("ground") and layout.ground[cell.y][cell.x] == "~"


func _ground_is_walkable(cell: Vector2i) -> bool:
	if source_map:
		# Imported ground-mask preview. Startup and pathfinding in the original use live flags.
		return playable_cells.has_point(cell) and layout.ground[cell.y][cell.x] == "."
	if layout.has("ground") and layout.ground[cell.y][cell.x] != ".":
		return false
	if not playable_cells.grow(-1).has_point(cell) or landscape.blocks_ridge(Vector2(cell) + Vector2.ONE * 0.5):
		return false
	var point := ground_position(Vector3(cell.x + 0.5, 0, cell.y + 0.5))
	if point.y < Landscape.WATER_HEIGHT + 0.16:
		return false
	for direction in [Vector3.RIGHT, Vector3.BACK]:
		if absf(point.y - ground_position(point + direction).y) > 0.85:
			return false
	return true
