extends RefCounted

const SIZE := 128
const WATER_HEIGHT := -0.42
const COLORS := [Color("#747f51"), Color("#99825d"), Color("#514832"), Color("#8e8b78")]
const SURFACES := ["meadow", "soil", "forest", "gravel"]

var layout: Dictionary
var noise := FastNoiseLite.new()
var roads: Array[Vector4] = []
var edge_water: Array[Vector4] = []
var ridges: Array[Vector4] = []
var colors := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGB8)
var heights := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RF)


func _init(definition: Dictionary) -> void:
	layout = definition
	noise.seed = int(layout.get("seed", 303))
	noise.frequency = 0.069
	for route: Array in layout.get("roads", []):
		for i in range(1, route.size()):
			var a: Array = route[i - 1]
			var b: Array = route[i]
			roads.append(Vector4(a[0], a[1], b[0], b[1]))


static func create_assets() -> Terrain3DAssets:
	var assets := Terrain3DAssets.new()
	for index in SURFACES.size():
		var path: String = "res://assets/environment/terrain/" + SURFACES[index]
		var surface := Terrain3DTextureAsset.new()
		surface.name = SURFACES[index]
		surface.albedo_texture = load(path + "_albedo_height.png")
		surface.normal_texture = load(path + "_normal_roughness.png")
		surface.uv_scale = [0.26, 0.24, 0.24, 0.16][index]
		assets.set_texture_asset(index, surface)
	return assets


func prepare(terrain: Terrain3D) -> void:
	var controls := PackedByteArray()
	controls.resize(SIZE * SIZE * 4)
	for z in SIZE:
		for x in SIZE:
			var spot := Vector2(x, z)
			var hill := _relief(spot)
			var path := road_distance(spot)
			var river := river_distance(spot)
			var ford := _ford_strength(spot.y)
			var uneven_edge := noise.get_noise_2dv(spot) * 2.0
			var height := lerpf(hill, -1.18, 1.0 - smoothstep(-2.1, 4.8, river + uneven_edge * 0.36))
			height = lerpf(height, -0.08, ford * (1.0 - smoothstep(0.0, 3.5, river)))
			heights.set_pixel(x, z, Color(height, 0, 0))
			var surface := 0
			var mix_amount := 0.0
			if path + uneven_edge * 0.28 < 5.2:
				surface = 1
				mix_amount = 1.0 - smoothstep(1.7, 5.2, path + uneven_edge * 0.28)
			elif river < 5.1 or hill > 2.2 and uneven_edge > -0.26:
				surface = 3
				mix_amount = maxf(1.0 - smoothstep(0.2, 5.1, river), smoothstep(2.2, 6.8, hill + uneven_edge))
			else:
				surface = 2
				mix_amount = clampf(1.0 - _grove_distance(spot) + uneven_edge * 0.16, 0, 0.95)
			var control := Terrain3DUtil.enc_overlay(surface) | Terrain3DUtil.enc_blend(roundi(mix_amount * 255))
			controls.encode_u32(4 * (z * SIZE + x), control)

	if not terrain.data.has_region(Vector2i.ZERO):
		var control_map := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, controls)
		terrain.data.import_images([heights, control_map, null], Vector3.ZERO)


func prepare_connections(terrain: Terrain3D, edges: Array, cities: Array[Dictionary]) -> void:
	if edges.is_empty():
		return
	var region := terrain.data.get_region(Vector2i.ZERO).duplicate() as Terrain3DRegion
	var height_map := region.get_map(Terrain3DRegion.TYPE_HEIGHT).duplicate() as Image
	var control_map := region.get_map(Terrain3DRegion.TYPE_CONTROL)
	var controls := control_map.get_data()
	for city: Dictionary in cities:
		var center := _xz(city.center)
		_shape(height_map, controls, center, center, 9.0, 14.0, 0.08, -1)
	for edge: Dictionary in edges:
		var at := _xz(edge.point)
		var axis := _xz(edge.axis)
		var a := at - axis * (3.5 if edge.field else 26.0)
		var b := at + axis * (12.0 if edge.field else 14.0)
		match edge.terrain:
			"road":
				roads.append(Vector4(a.x, a.y, b.x, b.y))
				_shape(height_map, controls, a, b, 3.7, 8.0, 0.08, 1)
			"river":
				a = at - axis * (3.0 if edge.field else 10.0)
				edge_water.append(Vector4(a.x, a.y, b.x, b.y))
				_shape(height_map, controls, a, b, 3.6, 6.0, -1.1, 3)
			"mountain":
				var across := axis.orthogonal()
				var crest := at + axis * 2.0
				var left := crest + across * 8.0
				var right := crest - across * 8.0
				ridges.append(Vector4(left.x, left.y, right.x, right.y))
				_shape(height_map, controls, left, right, 2.5, 11.0, 7.8, 3)
	region.set_map(Terrain3DRegion.TYPE_HEIGHT, height_map)
	region.set_map(Terrain3DRegion.TYPE_CONTROL, Image.create_from_data(
		control_map.get_width(), control_map.get_height(), false, Image.FORMAT_RF, controls))
	terrain.data.add_region(region, false)
	terrain.data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)
	terrain.data.calc_height_range(true)


func blocks_ridge(at: Vector2) -> bool:
	for ridge in ridges:
		var p := Geometry2D.get_closest_point_to_segment(at, Vector2(ridge.x, ridge.y), Vector2(ridge.z, ridge.w))
		if p.distance_squared_to(at) < 25.0:
			return true
	return false


func _shape(map: Image, controls: PackedByteArray, a: Vector2, b: Vector2,
		core: float, rim: float, elevation: float, surface: int) -> void:
	var low := Vector2i((a.min(b) - Vector2.ONE * rim).floor()).max(Vector2i.ZERO)
	var high := Vector2i((a.max(b) + Vector2.ONE * rim).ceil()).min(Vector2i.ONE * SIZE)
	for z in range(low.y, high.y):
		for x in range(low.x, high.x):
			var at := Vector2(x, z)
			var closest := a if a == b else Geometry2D.get_closest_point_to_segment(at, a, b)
			var distance := at.distance_to(closest)
			if distance >= rim:
				continue
			var blend := 1.0 - smoothstep(core, rim, distance)
			var relief := noise.get_noise_2dv(at) * 1.35 if elevation > 3.0 else 0.0
			map.set_pixel(x, z, Color(lerpf(map.get_pixel(x, z).r, elevation + relief, blend), 0, 0))
			if surface >= 0:
				var address := 4 * (z * map.get_width() + x)
				var mask := Terrain3DUtil.enc_overlay(31) | Terrain3DUtil.enc_blend(255)
				var control := controls.decode_u32(address) & ~mask
				control |= Terrain3DUtil.enc_overlay(surface) | Terrain3DUtil.enc_blend(roundi(blend * 255))
				controls.encode_u32(address, control)


func paint_settlement_ground(terrain: Terrain3D, clearings: Array[Vector3]) -> void:
	if clearings.is_empty():
		return
	var region := terrain.data.get_region(Vector2i.ZERO).duplicate() as Terrain3DRegion
	var heights_map := region.get_map(Terrain3DRegion.TYPE_HEIGHT)
	var control_map := region.get_map(Terrain3DRegion.TYPE_CONTROL)
	var controls := control_map.get_data()
	var blend_mask := Terrain3DUtil.enc_overlay(31) | Terrain3DUtil.enc_blend(255)
	for z in SIZE:
		for x in SIZE:
			if heights_map.get_pixel(x, z).r < WATER_HEIGHT + 0.18:
				continue
			var point := Vector2(x, z)
			var yard := INF
			for clearing in clearings:
				var offset := point - _xz(clearing)
				yard = minf(yard, (offset / Vector2(1.0, 0.84)).length() / clearing.y)
			var edge := noise.get_noise_2dv(point) * 0.12
			var blend := 1.0 - smoothstep(0.48, 0.91, yard + edge)
			if blend <= 0.0:
				continue
			var address := 4 * (z * control_map.get_width() + x)
			var control := controls.decode_u32(address)
			control = (control & ~blend_mask) | Terrain3DUtil.enc_overlay(1) | Terrain3DUtil.enc_blend(roundi(blend * 255))
			controls.encode_u32(address, control)
	region.set_map(Terrain3DRegion.TYPE_CONTROL, Image.create_from_data(
		control_map.get_width(), control_map.get_height(), false, Image.FORMAT_RF, controls))
	terrain.data.add_region(region, false)
	terrain.data.update_maps(Terrain3DRegion.TYPE_CONTROL, true, false)


static func _xz(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


func read_overview(terrain: Terrain3D) -> void:
	for z in SIZE:
		for x in SIZE:
			var position_3d := Vector3(x, 0, z)
			var base := terrain.data.get_control_base_id(position_3d)
			var overlay := terrain.data.get_control_overlay_id(position_3d)
			var blend := terrain.data.get_control_blend(position_3d)
			var ink: Color = COLORS[clampi(base, 0, COLORS.size() - 1)]
			ink = ink.lerp(COLORS[clampi(overlay, 0, COLORS.size() - 1)], blend)
			if terrain.data.get_height(position_3d) < WATER_HEIGHT:
				ink = Color("#527172")
			colors.set_pixel(x, z, ink)


func river_center(z: float) -> float:
	var spec: Array = layout.river
	return float(spec[0]) + float(spec[1]) * sin(z * float(spec[2])) + 1.6 * sin(z * 0.119 + 2.0)


func river_distance(point: Vector2) -> float:
	return absf(point.x - river_center(point.y)) - float(layout.river[3])


func _ford_strength(z: float) -> float:
	var strength := 0.0
	for ford: float in layout.fords:
		strength = maxf(strength, 1.0 - smoothstep(3.2, 6.5, absf(z - ford)))
	return strength


func _relief(spot: Vector2) -> float:
	var height := noise.get_noise_2dv(spot * 0.49) * 0.62 + noise.get_noise_2dv(spot * 0.15) * 0.4
	for shelf: Array in layout.shelves:
		var offset := (spot - Vector2(shelf[0], shelf[1])) / Vector2(shelf[2], shelf[3])
		height += float(shelf[4]) * pow(maxf(0.0, 1.0 - offset.length()), 1.45)
	return height


func road_distance(spot: Vector2) -> float:
	var nearest := INF
	for edge in roads:
		var p := Geometry2D.get_closest_point_to_segment(spot, Vector2(edge.x, edge.y), Vector2(edge.z, edge.w))
		nearest = minf(nearest, spot.distance_to(p))
	return nearest


func _grove_distance(spot: Vector2) -> float:
	var nearest := INF
	for grove: Array in layout.groves:
		var delta := (spot - Vector2(grove[0], grove[1])) / Vector2(grove[2], grove[3])
		nearest = minf(nearest, delta.length())
	return nearest
