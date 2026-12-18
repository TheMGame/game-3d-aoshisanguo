extends SceneTree
## Rebuild the shared meshes with godot --headless --path client -s ../tools/map/build_stockade.gd.
## One indexed surface per piece. Bark, cut faces, bindings and metal fittings
## share a single material. The village replaces only the cloth material.

const TARGET := "res://assets/environment/props/stockade.res"
const LOG := Color(0.64, 0.49, 0.36)
const RAIL := Color(0.86, 0.67, 0.48)
const PLANK := Color(0.51, 0.37, 0.26)
const GOLD := Color(1.0, 0.76, 0.32)
const ROPE := Color(1.0, 0.94, 0.78)
const IRON := Color(0.18, 0.14, 0.12)
const ANGLE := TAU / 4.0
var library := MeshLibrary.new()
var timber := StandardMaterial3D.new()
var builder := SurfaceTool.new()
var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	rng.seed = 10731
	timber.albedo_texture = preload("res://assets/environment/terrain/river_tree_island_tree_01_diff_1k.jpg")
	timber.albedo_color = Color(1.53, 1.34, 1.14)
	timber.vertex_color_use_as_albedo = true
	timber.roughness = 0.93
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for length in range(2, 11):
		_fence(length)
		_pack("Fence%d" % length)
	_fence(6)
	_footing()
	_pack("RockFence")
	_tower()
	_pack("Tower")
	_gate()
	_pack("Gate")
	_flag()
	_pack("Standard")
	_cloth()
	var dye := StandardMaterial3D.new()
	dye.albedo_texture = _brocade()
	dye.roughness = 0.86
	_pack("Cloth", dye)
	quit(ResourceSaver.save(library, TARGET, ResourceSaver.FLAG_COMPRESS))


func _pack(label: String, material := timber) -> void:
	builder.index()
	builder.set_material(material)
	var mesh := builder.commit()
	mesh.resource_name = label
	var slot := library.get_last_unused_item_id()
	library.create_item(slot)
	library.set_item_name(slot, label)
	library.set_item_mesh(slot, mesh)
	print(label, " ", mesh.surface_get_array_index_len(0) / 3, " triangles")
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)


func _vertex(point: Vector3, uv: Vector2) -> void:
	builder.set_uv(uv)
	builder.add_vertex(point)


func _face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	var uv := Vector2(rng.randf(), rng.randf())
	var u := Vector2.RIGHT * maxf(c.distance_to(b), d.distance_to(a)) * 0.82
	var v := Vector2.DOWN * a.distance_to(b) * 0.115
	builder.set_normal(((c if b != c else d) - a).cross(b - a).normalized())
	builder.set_color(color)
	if b != c:
		_vertex(a, uv)
		_vertex(b, uv + v)
		_vertex(c, uv + u + v)
	if d != a:
		_vertex(a, uv)
		_vertex(c, uv + u + v)
		_vertex(d, uv + u)


# Rectangular cross section or a tapered round pole. UV grain follows its long axis.
func _beam(a: Vector3, b: Vector3, width: float, color: Color, sides := 4, taper := 1.0, caps := true) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.RIGHT if absf(axis.y) > 0.99 else Vector3.UP).normalized()
	var v := axis.cross(u)
	var radius := width * (0.707107 if sides == 4 else 0.5)
	var start := PI * 0.25 if sides == 4 else 0.0
	var edge := (u * cos(start) + v * sin(start)) * radius
	var tone := color * rng.randf_range(0.84, 1.06)
	for i in range(1, sides + 1):
		var theta := start + TAU * i / sides
		var next := (u * cos(theta) + v * sin(theta)) * radius
		_face(a + edge, b + edge * taper, b + next * taper, a + next, tone)
		if caps:
			_face(a, a + edge, a + next, a, tone * 0.78)
			_face(b, b + next * taper, b + edge * taper, b, tone * 1.09)
		edge = next


func _fence(length: int) -> void:
	var pitch := sqrt(5.0) / 6.0
	var span := length * pitch
	for i in length:
		var base := Vector3((i - 0.5 * (length - 1)) * pitch, -0.03, rng.randf_range(-0.037, 0.037))
		var tip := base + Vector3(0, rng.randf_range(2.25, 2.40), 0)
		_beam(base, tip, 0.226, LOG, 9, 0.83, false)
		_beam(tip, tip + Vector3(0, 0.26, 0), 0.189, RAIL, 7, 0.065)
		for level: float in [0.46, 1.94]:
			var knot := base + Vector3(0, level, 0)
			for j in 3:
				_beam(knot, knot + Vector3.UP * 0.042, 0.248 - level * 0.012, ROPE, 8, 1.0, j != 1)
				knot.y += 0.045
			_beam(knot + Vector3(-0.13, -0.16, 0.09), knot + Vector3(0.10, 0, 0.18), 0.031, ROPE)
	for level: float in [0.5, 1.88, 2.02]:
		_beam(Vector3(-span/2, level, 0.14), Vector3(span/2, level, 0.14), 0.115, RAIL)


func _footing() -> void:
	# The four late stockade variants carry ballast against the foot of the stakes.
	for i in 6:
		var origin := Vector3(rng.randf_range(-0.78, 0.78), -0.06, -rng.randf_range(0.16, 0.48))
		var top := origin + Vector3(rng.randf_range(-0.06, 0.06), rng.randf_range(0.17, 0.34), 0)
		_beam(origin, top, rng.randf_range(0.24, 0.44), Color(0.60, 0.68, 0.66), 6, 0.60)


# Each storey has a timber frame, vertical boarding and a recessed slit.
func _storey(y: float, height: float, x: float, z: float, slit: bool, origin := Vector3.ZERO) -> void:
	for side in 4:
		var outward := Vector3.BACK.rotated(Vector3.UP, side * ANGLE)
		var along := Vector3.RIGHT.rotated(Vector3.UP, side * ANGLE)
		var center := origin + Vector3.UP * y + outward * (z if side % 2 == 0 else x)
		var radius := x if side % 2 == 0 else z
		var top := Vector3.UP * height
		var corner := center - along * radius
		_beam(corner, corner + top, 0.108, RAIL)
		for offset in [Vector3.ZERO, top]:
			_beam(corner + offset, center + along * radius + offset, 0.097, RAIL)
		var end := top * (0.63 if slit else 1.0)
		if slit:
			_beam(corner + end, center + along * radius + end, 0.075, RAIL)
		else:
			_beam(corner + outward * 0.03, center + top + along * radius + outward * 0.03, 0.083, LOG)
			_beam(corner + top + outward * 0.02, center + along * radius + outward * 0.02, 0.062, LOG)
		var boards := ceili(radius * 12.0)
		var step := along * radius * 2.0 / boards
		for j in boards:
			var edge := corner + j * step - outward * 0.025
			_face(edge, edge + end, edge + end + step, edge + step, PLANK * rng.randf_range(0.61, 1.15))
			if slit and j % 2 == 0:
				_beam(edge + end, edge + top, 0.039, LOG)


func _gallery(y: float, x: float, z: float, shields: bool) -> void:
	for side in 4:
		var outward := Vector3.BACK.rotated(Vector3.UP, side * ANGLE)
		var along := Vector3.RIGHT.rotated(Vector3.UP, side * ANGLE)
		var center := Vector3.UP * y + outward * (z if side % 2 == 0 else x)
		var radius := x if side % 2 == 0 else z
		var corner := center - along * radius
		var lift := Vector3.UP * 0.41
		for k in [-0.67, 0.67]:
			var edge: Vector3 = center + k * along * radius
			_beam(edge, edge - 0.31 * outward - Vector3.UP * 0.35, 0.068, LOG)
		_face(corner, corner - outward * 0.42, center + along * radius - outward * 0.42, center + along * radius, LOG)
		_beam(corner, center + along * radius, 0.096, RAIL)
		_beam(corner + lift, center + along * radius + lift, 0.055, RAIL)
		var count := roundi(radius * 5.0)
		for j in count:
			var foot := corner + along * (2.0 * radius * j / count)
			_beam(foot, foot + lift * 1.18, 0.057, RAIL)
			if j == 0:
				_beam(foot + lift, foot + lift * 1.23, 0.084, GOLD, 6)
			if shields and j % 2 == 1:
				var boss := foot + lift * 0.44 + outward * 0.04
				_beam(boss, boss + outward * 0.057, 0.483, GOLD, 12)
				_beam(boss, boss + outward * 0.074, 0.428, IRON, 12)
				_beam(boss, boss + outward * 0.147, 0.244, GOLD, 8, 0.35)
				for pin in 6:
					var angle := pin * TAU / 6
					var spot := boss + (cos(angle) * along + sin(angle) * Vector3.UP) * 0.158
					_beam(spot + outward * 0.072, spot + outward * 0.094, 0.038, GOLD, 5, 0.63)


# Hip roof with plank ridges running down each slope.
func _roof(y: float, ridge: float, height: float) -> void:
	var eave := 0.81
	var apex := Vector3.UP * (y + height)
	if ridge > 0.0:
		_beam(apex - Vector3.RIGHT * ridge, apex + Vector3.RIGHT * ridge, 0.11, RAIL)
	for side in 4:
		var outward := Vector3.BACK.rotated(Vector3.UP, side * ANGLE)
		var along := Vector3.RIGHT.rotated(Vector3.UP, side * ANGLE)
		var center := Vector3.UP * y + outward * (eave if side % 2 == 0 else eave + ridge)
		var radius := eave + ridge if side % 2 == 0 else eave
		var corner := center - along * radius
		_beam(corner, center + along * radius, 0.074, LOG)
		var end := apex - along * ridge if side % 2 == 0 else apex + outward * ridge
		_beam(corner, end, 0.07, RAIL)
		var count := ceili(radius * 18.0)
		var step := along * radius * 2.0 / count
		for j in count:
			var start := corner + j * step
			var high := end + along * (2.0 * ridge * j / count if side % 2 == 0 else 0.0)
			var next := end + along * (2.0 * ridge * (j + 1) / count if side % 2 == 0 else 0.0)
			_face(start, high, next, start + step, Color(1.0, 0.66, 0.39) * rng.randf_range(0.77, 1.11))
			if j > 0:
				_beam(start, high, 0.031, RAIL, 5, 0.72)


func _tower() -> void:
	_storey(0.0, 1.14, 0.61, 0.61, false)
	_storey(1.14, 1.18, 0.61, 0.61, false)
	_gallery(2.32, 0.86, 0.86, true)
	_storey(2.34, 1.34, 0.54, 0.54, true)
	_gallery(3.68, 0.70, 0.70, false)
	_storey(3.70, 0.83, 0.42, 0.42, true)
	_roof(4.53, 0.0, 0.62)
	_beam(Vector3.UP * 5.04, Vector3.UP * 6.14, 0.08, LOG, 8, 0.60)


func _gate() -> void:
	for sign_x: int in [-1, 1]:
		var start := Vector3.RIGHT * (1.14 * sign_x)
		_storey(0, 1.94, 0.45, 0.61, false, start)
	_gallery(1.94, 1.77, 0.83, true)
	_storey(1.97, 1.32, 1.55, 0.62, true)
	_roof(3.29, 0.98, 0.61)


func _silk(t: float, y: float) -> Vector3:
	return Vector3(-t * 0.98, 2.87 - 1.46 * y - sin(t * 3.5) * 0.064 - t * y * 0.09,
			0.17 * sin(t * 7 + 1.12 * y) * t)


func _flag() -> void:
	_beam(Vector3.ZERO, Vector3.UP * 3.02, 0.082, LOG, 8, 0.82)
	_beam(Vector3.UP * 2.98, Vector3.UP * 3.23, 0.13, GOLD, 7, 0.08)
	for y: float in [0.5, 1.34, 2.87]:
		_beam(Vector3.UP * y, Vector3.UP * (y + 0.10), 0.117, GOLD, 8)
	for y in [0.0, 1.0]:
		for i in 9:
			_beam(_silk(i/9.0, y), _silk((i+1)/9.0, y), 0.052, GOLD)
	_beam(Vector3.UP * 2.92, Vector3(-1.07, 2.92, 0.0), 0.052, RAIL)
	for x in [0.18, 0.48, 0.79]:
		_beam(_silk(x, 0), Vector3(-x, 2.94, 0.0), 0.046, ROPE)


func _cloth() -> void:
	for i in 9:
		for j in 5:
			var a := _silk(i/9.0, j/5.0)
			var b := _silk((i+1)/9.0, j/5.0)
			var c := _silk((i+1)/9.0, (j+1)/5.0)
			var d := _silk(i/9.0, (j+1)/5.0)
			for side in [1, -1]:
				var corners := [a, b, c, d]
				builder.set_normal((c - a).cross(b - a).normalized() * side)
				for idx: int in ([0, 1, 2, 0, 2, 3] if side == 1 else [3, 2, 0, 2, 1, 0]):
					_vertex(corners[idx], Vector2((i + int(idx in [1, 2]))/9.0, (j + int(idx >= 2))/5.0))


func _brocade() -> ImageTexture:
	# Woven sun and flames on an ivory field. Claimed villages replace this with team silk.
	var cloth := Image.create_empty(128, 192, false, Image.FORMAT_RGB8)
	for y in 192:
		for x in 128:
			var edge := mini(mini(x, 127 - x), mini(y, 191 - y))
			var point := Vector2(x - 64, y - 78)
			var radius := point.length()
			var motif := radius < 17.0 or absf(radius - 24) < 2.0
			if radius < 42 and radius > 25:
				motif = sin(8.0 * point.angle() + radius * 0.17) > (radius - 28.0) / 16.0
			if y > 113 and y < 164:
				var w := float(y - 113) / 51.0
				var d := absf(x - 64.0 - 7.0 * sin(TAU * w))
				motif = motif or d < 11.0 * (1.0 - w) or absf(d - 20.0 * (1.15 - w)) < 5.0 * (1.0 - w)
			var tone := Color("#9a2815") if edge < 9 or edge == 13 or motif else Color("#fde5b4")
			cloth.set_pixel(x, y, tone * rng.randf_range(0.86, 1.0))
	cloth.generate_mipmaps()
	return ImageTexture.create_from_image(cloth)
