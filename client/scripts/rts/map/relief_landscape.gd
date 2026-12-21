extends "res://scripts/rts/map/skirmish_landscape.gd"
## Build a relief from map semantics. Neither the native atlas nor its survey
## colours are used here. The original grid remains the authority for orders.
const WATER_LEVEL := -0.32
const SURFACE := preload("res://scenes/maps/relief_ground.gdshaderinc")
const COUNT := SIZE * SIZE
const FAR := 256.0

# RGBA: paths/soil, leaf litter, shingle, exposed rock. One sample per cell.
var masks := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
var _highest := 0.0
var _woodland := PackedFloat32Array()
var _level := PackedFloat32Array()
var _road := PackedFloat32Array()
var _inland := PackedFloat32Array()
var _offshore := PackedFloat32Array()
var _ridge := PackedFloat32Array()


func _init(definition: Dictionary) -> void:
	super(definition)
	noise.seed = String(layout.source_objects.map_id).hash()
	noise.frequency = 0.095
	noise.fractal_octaves = 3


func prepare(terrain: Terrain3D) -> void:
	assert(layout.ground.size() == SIZE)
	_classify()
	# Average neighbouring cells at shared vertices. Keep all corners of
	# buildable land clear of river cuts and steep faces.
	var values := PackedFloat32Array()
	values.resize(COUNT)
	var field := not layout.has("office")
	for z in SIZE:
		for x in SIZE:
			var i := z * SIZE + x
			var west := int(x > 0)
			var north := SIZE * int(z > 0)
			var p := Vector2(x, z)
			var relief := noise.get_noise_2dv(p)
			var detail := noise.get_noise_2dv(p * 3.7)
			var crest := _vertex_depth(_ridge, i, west, north)
			var depth := _vertex_depth(_offshore, i, west, north)
			var level := _level[i]
			var h := 0.0
			if depth > 0.0:
				var cut := 0.23 + (depth - 1.0) * 0.55 + 0.18 * relief + 0.14 * detail
				h = WATER_LEVEL - clampf(cut, 0.10, 2.28)
			elif _inland[i] <= 1.5 and level < 1.0:
				# Round concave bends while leaving every dry corner above water.
				var wet := _offshore[i] + _offshore[i-west] + _offshore[i-north] + _offshore[i-west-north]
				h = -clampf((wet - 0.8) * 0.082 + wet * detail * 0.046, 0.0, 0.26) * (1.0 - level)
			elif crest > 0.0:
				var shelf := 1.0 - exp(-0.19 * crest)
				h = shelf * (7.3 + relief * 3.6 + detail * 1.15)
				h += 0.24 * sin(h * 3.2 + relief) * smoothstep(0.0, 2.0, crest)
				h *= 1.0 - level
			else:
				var rolling := noise.get_noise_2dv(p * 0.32) * 0.55 + 0.5 + relief * 0.19
				h = maxf(0.0, rolling) * (0.66 if field else 0.075)
				h *= (1.0 - level) * smoothstep(0.0, 6.0, _inland[i])
			values[i] = h
			_highest = maxf(_highest, h)
			_paint(x, z, i, h, relief, detail)
	heights = Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, values.to_byte_array())
	terrain.data.import_images([heights, null, null], Vector3.ZERO)
	for layer: PackedFloat32Array in [_road, _level, _woodland, _ridge, _inland, _offshore]:
		layer.clear()


# The fixed-point ground picker can oscillate between opposite sides of a
# steep slope. Bracket the first crossing and refine it along the camera ray.
func ray_hit(region: RtsRegion, origin: Vector3, direction: Vector3) -> Vector3:
	var near := (_highest + 0.01 - origin.y) / direction.y
	var limit := (WATER_LEVEL - origin.y) / direction.y
	var far := near
	while far < limit:
		near = far
		far = minf(limit, near + 0.5)
		var sample := origin + direction * far
		if sample.y <= region.ground_position(sample).y:
			break
	for step in 12:
		var mid := (near + far) * 0.5
		var sample := origin + direction * mid
		if sample.y > region.ground_position(sample).y:
			near = mid
		else:
			far = mid
	var hit := origin + direction * far
	hit.y = maxf(WATER_LEVEL, region.ground_position(hit).y)
	return hit


# Two sweeps of an eight-neighbour distance transform. Infinity on dry
# maps stays well outside every blend band, including at the world border.
static func _distances(a: PackedFloat32Array) -> void:
	for step in [1, -1]:
		var dz: int = step * SIZE
		for n in COUNT:
			var i := n if step == 1 else COUNT - 1 - n
			if a[i] == 0.0:
				continue
			var left: bool = i % SIZE != (0 if step == 1 else SIZE - 1)
			var right: bool = i % SIZE != (SIZE - 1 if step == 1 else 0)
			var v := a[i]
			if left:
				v = minf(v, a[i - step] + 1.0)
			if i - dz >= 0 and i - dz < COUNT:
				v = minf(v, a[i - dz] + 1.0)
				if left:
					v = minf(v, a[i - dz - step] + 1.4142)
				if right:
					v = minf(v, a[i - dz + step] + 1.4142)
			a[i] = v


static func _vertex_depth(a: PackedFloat32Array, i: int, w: int, n: int) -> float:
	if minf(minf(a[i], a[i-w]), minf(a[i-n], a[i-w-n])) <= 0.0:
		return 0.0
	return (a[i] + a[i-w] + a[i-n] + a[i-w-n]) * 0.25


func _classify() -> void:
	for layer: PackedFloat32Array in [_road, _level, _woodland, _ridge, _inland, _offshore]:
		layer.resize(COUNT)
	var tiles := Marshalls.base64_to_raw(layout.tiles).decompress(COUNT * 4, FileAccess.COMPRESSION_DEFLATE)
	for z in SIZE:
		var row: String = layout.ground[z]
		for x in SIZE:
			var i := z * SIZE + x
			var base := tiles.decode_u16(i * 4)
			var cover := tiles.decode_u16(i * 4 + 2)
			# Water tiles include impassable littoral cells and dry, passable
			# margins. The latter must never be flooded. Dirt and stone trails
			# are overlays, independent of the base meadow variation.
			var wet := row[x] == "~" or (row[x] == "#" and base >= 2560 and base < 4608)
			_inland[i] = 0.0 if wet else FAR
			_offshore[i] = FAR if wet else 0.0
			_ridge[i] = FAR if row[x] == "#" and not wet else 0.0
			if cover >= 384 and cover < 512:
				_road[i] = 1.0
			elif cover >= 640 and cover < 1056:
				_road[i] = 0.66
			else:
				_road[i] = 0.23 * smoothstep(1670.0, 2045.0, base) if base < 2048 else 0.0
			if cover >= 1056 and cover < 1536:
				_woodland[i] = 0.48
	for a: PackedFloat32Array in [_inland, _offshore, _ridge]:
		_distances(a)
	for record: Dictionary in layout.source_objects.objects:
		var at := Vector2(record.at[0], record.at[1])
		match int(record.class_index):
			30, 31: _stamp(_woodland, at, 0.45, 3.8)
			9: _stamp(_level, at, 1.8, 4.5)
			37, 38, 45: _stamp(_level, at, 3.0, 5.5)
			39: _stamp(_level, at, 9.0, 13.0)
	for village: Array in layout.villages:
		_stamp(_level, Vector2(village[0], village[1]), 6.5, 10.5)
	for key in ["office", "arch"]:
		if layout.has(key):
			var site: Array = layout[key]
			_stamp(_level, Vector2(site[0], site[1]), 9.0, 13.0)
	for gate: Array in layout.gates:
		_stamp(_road, Vector2(gate[0], gate[1]), 1.8, 4.6)


static func _stamp(a: PackedFloat32Array, center: Vector2, core: float, edge: float) -> void:
	for z in range(maxi(0, floori(center.y - edge)), mini(SIZE, ceili(center.y + edge))):
		for x in range(maxi(0, floori(center.x - edge)), mini(SIZE, ceili(center.x + edge))):
			var i := z * SIZE + x
			var d := Vector2(x + 0.5, z + 0.5).distance_to(center)
			a[i] = maxf(a[i], 1.0 - smoothstep(core, edge, d))


func _paint(x: int, z: int, i: int, h: float, relief: float, detail: float) -> void:
	var trail := _road[i] * 0.44 + 0.14 * (_road[i - int(x > 0)] + _road[i + int(x < SIZE - 1)]
			+ _road[i - SIZE * int(z > 0)] + _road[i + SIZE * int(z < SIZE - 1)])
	var litter := clampf(_woodland[i] * 0.94 + detail * 0.11, 0.0, 1.0)
	var shore := 1.0 - smoothstep(0.0, 3.8 + relief * 1.65, _inland[i])
	var face := smoothstep(0.1, 1.9, _ridge[i]) * (1.0 - _level[i])
	masks.set_pixel(x, z, Color(trail, litter, shore, face))
	var ink: Color = COLORS[0].lerp(COLORS[1], trail).lerp(COLORS[2], litter)
	ink = ink.lerp(COLORS[3], maxf(shore, face))
	if _inland[i] == 0.0:
		ink = Color("#467e80").lerp(Color("#275660"), clampf(-h * 0.42, 0.0, 1.0))
	colors.set_pixel(x, z, ink * (1.0 + relief * 0.14 + h * 0.035))


func read_overview(terrain: Terrain3D) -> void:
	# The minimap was painted from the same masks as the terrain.
	if DisplayServer.get_name() == "headless":
		return
	var material := terrain.material
	var template := RenderingServer.shader_get_code(material.get_shader_rid())
	var fragment := template.find("void fragment()")
	if fragment < 0:
		push_error("Terrain3D vertex shader unavailable")
		return
	var shader := Shader.new()
	shader.code = template.left(fragment) + SURFACE.code
	material.shader_override = shader
	material.shader_override_enabled = true
	material.set_shader_param("relief_mask", ImageTexture.create_from_image(masks))
	material.set_shader_param("relief_bed", ImageTexture.create_from_image(heights))
