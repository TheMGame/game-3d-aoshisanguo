extends RefCounted
## A rigid mesh per moving part. All carts share the geometry, including
## the four copies of the wheel. The bed points along local +Z.
const WHEEL_RADIUS := 0.345
const TRUNNION := Vector3(0, 1.085, 0)
const LIMB := Vector3(0.105, 0.143, 0.693)
const TIP := Vector3(0.708, 0, -0.112)
const BOLT_LENGTH := 1.515
const OAK := "a95d2b"
const EDGE := "eb9f50"
const DARK := "542815"
const IRON := "32373c"
const STEEL := "889699"
const BRASS := "e5ab4a"
const ROPE := "ecd698"

static var _parts := {}
static var _finish: StandardMaterial3D
static var _cube: Array
static var _round: Array


static func place(parent: Node3D, id: String, at := Vector3.ZERO) -> MeshInstance3D:
	if not _parts.has(id):
		_parts[id] = _bake(id)
	var part := MeshInstance3D.new()
	part.mesh = _parts[id]
	part.name = id
	part.position = at
	parent.add_child(part)
	return part


static func _bake(id: String) -> ArrayMesh:
	if _finish == null:
		_cube = BoxMesh.new().get_mesh_arrays()
		var pin := CylinderMesh.new()
		pin.radial_segments = 12
		pin.rings = 0
		pin.height = 1.0
		_round = pin.get_mesh_arrays()
		_finish = StandardMaterial3D.new()
		_finish.vertex_color_use_as_albedo = true
		_finish.roughness = 0.69
		# Longitudinal grain across each timber, short highlights on iron bands.
		var grain := FastNoiseLite.new()
		grain.frequency = 0.128
		var image := grain.get_image(64, 64)
		for y in image.get_height():
			for x in image.get_width():
				var v := 0.65 + image.get_pixel(x, y).r * 0.35
				image.set_pixel(x, y, Color(v, v, v))
		image.generate_mipmaps()
		_finish.albedo_texture = ImageTexture.create_from_image(image)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(_finish)
	match id:
		"Chassis": _chassis(surface)
		"Wheel": _wheel(surface)
		"BowBed": _bed(surface)
		"LeftLimb", "RightLimb": _limb(surface, -1 if id == "LeftLimb" else 1)
		"Strand": _rod(surface, Vector3.ZERO, Vector3.BACK, 0.009, ROPE)
		"Bolt": _bolt(surface)
		"Windlass": _windlass(surface)
		"Livery": _livery(surface)
	surface.index()
	return surface.commit()


static func _append(s: SurfaceTool, part: Array, at: Vector3, basis: Basis, size: Vector3, color: String) -> void:
	s.set_color(Color(color).srgb_to_linear())
	for i in part[Mesh.ARRAY_INDEX]:
		var v: Vector3 = part[Mesh.ARRAY_VERTEX][i] * size
		s.set_uv(Vector2((v.x + v.y) * 3.2 + at.z, v.z * 0.56 + at.x))
		s.set_normal(basis * part[Mesh.ARRAY_NORMAL][i])
		s.add_vertex(at + basis * v)


static func _box(s: SurfaceTool, at: Vector3, size: Vector3, color: String, frame := Basis.IDENTITY) -> void:
	_append(s, _cube, at, frame, size, color)


static func _beam(s: SurfaceTool, a: Vector3, b: Vector3, w: float, h: float, color: String) -> void:
	var axis := a.direction_to(b)
	var across := Vector3.UP.cross(axis).normalized()
	var basis := Basis(across, axis.cross(across), axis)
	_box(s, a.lerp(b, 0.5), Vector3(w, h, a.distance_to(b) + 0.003), color, basis)


static func _rod(s: SurfaceTool, a: Vector3, b: Vector3, radius: float, color: String) -> void:
	var basis := Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	_append(s, _round, a.lerp(b, 0.5), basis, Vector3(2 * radius, a.distance_to(b), 2 * radius), color)


static func _axle(s: SurfaceTool, at: Vector3, length: float, radius: float, color: String) -> void:
	var half := Vector3.RIGHT * length * 0.5
	_rod(s, at - half, at + half, radius, color)


static func _wheel(s: SurfaceTool) -> void:
	# Two concentric rings of wooden felloes and iron tyres, pinned at each spoke.
	for i in 24:
		var b := Basis(Vector3.RIGHT, i * TAU / 24.0)
		_box(s, b.y * 0.291, Vector3(0.097, 0.056, 0.084), OAK if i % 2 else EDGE, b)
		_box(s, b.y * 0.331, Vector3(0.104, 0.028, 0.092), IRON, b)
		if i % 2 == 0:
			_box(s, b.y * 0.17, Vector3(0.052, 0.20, 0.038), OAK, b)
			_axle(s, b.y * 0.29, 0.108, 0.014, BRASS)
	_axle(s, Vector3.ZERO, 0.146, 0.096, DARK)
	_axle(s, Vector3.ZERO, 0.164, 0.079, IRON)
	_axle(s, Vector3.ZERO, 0.184, 0.058, BRASS)
	_axle(s, Vector3.ZERO, 0.206, 0.036, STEEL)


static func _chassis(s: SurfaceTool) -> void:
	for z in [-0.54, 0.54]:
		_axle(s, Vector3(0, WHEEL_RADIUS, z), 1.04, 0.065, DARK)
		_box(s, Vector3(0, 0.444, z), Vector3(0.773, 0.116, 0.15), EDGE)
	for side in [-1, 1]:
		var x: float = 0.29 * side
		_box(s, Vector3(x, 0.529, -0.04), Vector3(0.122, 0.126, 1.91), OAK)
		_box(s, Vector3(x, 0.598, -0.04), Vector3(0.096, 0.015, 1.82), EDGE)
		for z in [-0.963, -0.54, 0.54, 0.881]:
			_box(s, Vector3(x, 0.529, z), Vector3(0.142, 0.152, 0.092), IRON)
			_rod(s, Vector3(x, 0.604, z), Vector3(x, 0.621, z), 0.023, BRASS)
		for z in [-0.52, 0.52]:
			var foot := Vector3(x, 0.586, z)
			var hub := Vector3(x * 0.75, TRUNNION.y, 0)
			_beam(s, foot, hub, 0.105, 0.094, OAK)
			_beam(s, foot.lerp(hub, 0.15), foot.lerp(hub, 0.225), 0.119, 0.105, IRON)
			_beam(s, foot.lerp(hub, 0.718), foot.lerp(hub, 0.752), 0.119, 0.105, BRASS)
		_box(s, Vector3(x * 0.75, TRUNNION.y - 0.02, 0), Vector3(0.138, 0.194, 0.205), DARK)
		for z in [-0.08, 0.08]:
			_box(s, Vector3(x * 0.75, TRUNNION.y - 0.02, z), Vector3(0.142, 0.196, 0.023), BRASS)
		# Braced handles at the back of the trolley.
		_beam(s, Vector3(x, 0.55, -0.80), Vector3(x, 0.717, -1.093), 0.061, 0.067, DARK)
		_rod(s, Vector3(x, 0.59, -0.79), Vector3(x, 0.634, -0.79), 0.028, BRASS)
		_axle(s, Vector3(0.35 * side, 0.718, -1.092), 0.03, 0.042, IRON)
	_axle(s, Vector3(0, 0.718, -1.092), 0.758, 0.036, OAK)
	_axle(s, TRUNNION, 0.656, 0.089, IRON)
	_axle(s, TRUNNION, 0.69, 0.063, BRASS)
	_axle(s, TRUNNION, 0.723, 0.039, STEEL)
	for i in 8:
		_box(s, Vector3(0, 0.521, (i - 3.5) * 0.205), Vector3(0.474, 0.055, 0.193),
				"89502a" if i % 2 else "75411f")
	# Gilt rails edging the two faction-coloured side panels.
	for side in [-1, 1]:
		for y in [0.278, 0.484]:
			_box(s, Vector3(side * 0.355, y, 0), Vector3(0.024, 0.022, 0.341), BRASS)
		_box(s, Vector3(side * 0.37, 0.38, 0), Vector3(0.016, 0.087, 0.087),
				BRASS, Basis(Vector3.RIGHT, PI / 4))


static func _livery(s: SurfaceTool) -> void:
	for side in [-1, 1]:
		_box(s, Vector3(side * 0.35, 0.38, 0), Vector3(0.022, 0.211, 0.334), "ffffff")
		_box(s, Vector3(side * 0.289, 0.602, -0.767), Vector3(0.126, 0.045, 0.286), "ffffff")
		_box(s, Vector3(side * 0.29, 0.532, 0.714), Vector3(0.136, 0.156, 0.145), "ffffff")


static func _bed(s: SurfaceTool) -> void:
	_box(s, Vector3(0, 0, -0.012), Vector3(0.276, 0.113, 1.906), DARK)
	_box(s, Vector3(0, 0.057, 0), Vector3(0.202, 0.055, 1.903), STEEL)
	for side in [-1, 1]:
		var x: float = 0.101 * side
		_box(s, Vector3(x, 0.079, 0), Vector3(0.099, 0.066, 1.894), EDGE)
		_box(s, Vector3(x, 0.114, 0), Vector3(0.056, 0.012, 1.89), OAK)
		for z in [-0.9, -0.53, 0.485, 0.9]:
			_box(s, Vector3(x, 0.033, z), Vector3(0.105, 0.179, 0.068), IRON)
			_rod(s, Vector3(x, 0.122, z), Vector3(x, 0.135, z), 0.019, BRASS)
		_box(s, Vector3(x, 0.04, -0.73), Vector3(0.142, 0.168, 0.11), OAK)
		for i in 4:
			_box(s, Vector3(x, 0.043, 0.195 + i * 0.024), Vector3(0.111, 0.167, 0.013), ROPE)
	_box(s, Vector3(0, 0.044, LIMB.z), Vector3(0.421, 0.162, 0.176), IRON)
	for side in [-1, 1]:
		var p := Vector3(0.165 * side, 0, LIMB.z)
		_rod(s, p, p + Vector3.UP * 0.21, 0.055, BRASS)
		_rod(s, p, p + Vector3.UP * 0.225, 0.031, STEEL)


static func _limb(s: SurfaceTool, side: int) -> void:
	# A laminated recurved stave. Each limb pivots on its own bronze knuckle.
	var points := [Vector3(0, 0, 0), Vector3(0.219, 0, 0.043),
			Vector3(0.402, 0, 0.03), Vector3(0.53, 0, -0.016),
			Vector3(0.634, 0, -0.102), TIP]
	for i in points.size() - 1:
		var a: Vector3 = points[i] * Vector3(side, 1, 1)
		var b: Vector3 = points[i + 1] * Vector3(side, 1, 1)
		var width := 0.12 - i * 0.015
		var h := 0.095 - i * 0.011
		_beam(s, a, b, width, h, IRON)
		_beam(s, a.lerp(b, 0.01), b.lerp(a, 0.01), width * 0.82, h + 0.009, OAK if i < 4 else BRASS)
		_beam(s, a.lerp(b, 0.02), b.lerp(a, 0.02), width * 0.28, h + 0.014, EDGE)
		if i in [1, 3]:
			for t in [0.2, 0.46, 0.72]:
				_beam(s, a.lerp(b, t), a.lerp(b, t + 0.075), width + 0.014, h + 0.023, BRASS)
	var tip := TIP * Vector3(side, 1, 1)
	_rod(s, tip - Vector3.UP * 0.04, tip + Vector3.UP * 0.04, 0.033, IRON)


static func _windlass(s: SurfaceTool) -> void:
	_axle(s, Vector3.ZERO, 0.425, 0.043, STEEL)
	for side in [-1, 1]:
		for i in 5:
			_axle(s, Vector3(side * (0.055 + i * 0.018), 0, 0), 0.016, 0.06, ROPE)
		_axle(s, Vector3(side * 0.19, 0, 0), 0.038, 0.074, BRASS)
		_box(s, Vector3(side * 0.217, 0, 0), Vector3(0.038, 0.264, 0.039), IRON)
		_axle(s, Vector3(side * 0.264, side * 0.115, 0), 0.128, 0.028, EDGE)


static func _bolt(s: SurfaceTool) -> void:
	# The local origin marks the fired point. Feather vanes run down the shaft.
	_rod(s, Vector3.FORWARD * BOLT_LENGTH, Vector3.FORWARD * 0.183, 0.027, "ffe1a4")
	_rod(s, Vector3.FORWARD * 0.291, Vector3.FORWARD * 0.161, 0.034, IRON)
	for side in [-1, 1]:
		var wing := Vector3(0.091 * side, 0, -0.204)
		for face in [-1, 1]:
			var ridge := Vector3(0, 0.037 * face, -0.159)
			var a := wing if side == face else ridge
			var b := ridge if side == face else wing
			_facet(s, Vector3.ZERO, b, a, "d3e0e1" if side == 1 else STEEL)
			_facet(s, Vector3(0, 0, -0.267), a, b, IRON)
		_beam(s, Vector3(0, 0, -1.186), Vector3(0.074 * side, 0.044, -1.421), 0.024, 0.054, "faf0ce")


static func _facet(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: String) -> void:
	s.set_color(Color(color).srgb_to_linear())
	s.set_normal((c - a).cross(b - a).normalized())
	s.set_uv(Vector2.ZERO)
	s.add_vertex(a)
	s.add_vertex(b)
	s.add_vertex(c)
