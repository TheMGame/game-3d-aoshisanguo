extends RefCounted
## Each occupied tile supports a split slab of shale and a toe of loose stones.
## UV2 encodes the light caught by each facet and the seal on a broad face.
const OUTLINE := [Vector2(-.62, .89), Vector2(.58, .89), Vector2(1, .44), Vector2(.92, -.42),
		Vector2(.48, -.92), Vector2(-.7, -.84), Vector2(-1, -.51), Vector2(-.98, .54)]


static func build(wall: Array[Vector3], site: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3127 + wall.size() + site
	for pos in wall:
		var normal := Vector3(pos.x, 0, pos.z).normalized()
		var turn := atan2(normal.x, normal.z)
		var seal := absf(normal.x) < .1 or absf(normal.z) < .1
		var h := rng.randf_range(1.25, 1.72) if seal else rng.randf_range(.58, 1.18)
		var spin := turn + rng.randf_range(-.29, .29)
		var center := pos + normal * rng.randf_range(-.1, .1)
		_slab(st, rng, center, spin, Vector3(.66, h, rng.randf_range(.41, .56)), seal)
		for i in 6:
			var a := turn + (PI if i == 1 else 0.) + rng.randf_range(-1., 1.)
			var offset := Vector3(sin(a), 0, cos(a)) * rng.randf_range(.42, .86)
			var width := rng.randf_range(.18, .38) if i < 2 else rng.randf_range(.06, .16)
			_slab(st, rng, pos + offset, a, Vector3(width, width * rng.randf_range(.6, 1.55), width), false)
	st.index()
	return st.commit()


static func _slab(st: SurfaceTool, rng: RandomNumberGenerator, pos: Vector3, angle: float, size: Vector3, seal: bool) -> void:
	var axis := Basis(Vector3.UP, angle)
	var lean := Vector3(rng.randf_range(-.22, .22), 0., rng.randf_range(-.08, .24))
	var slope := rng.randf_range(-.22, .22)
	var value := rng.randf_range(.69, 1.14)
	var previous: Array[Vector3] = []
	for band in 3:
		var ring: Array[Vector3] = []
		var scale: float = [1.08, .83, .53][band]
		for corner: Vector2 in OUTLINE:
			var rise := -.25 if band == 0 else float([0., .77, 1.][band]) + slope * corner.x + rng.randf_range(-.06, .06)
			var local := Vector3(corner.x * scale, rise, corner.y * scale)
			local += lean * rise
			ring.append(pos + axis * (size * local) - Vector3.UP * .055)
		if band > 0:
			# The smallest rubble is only a few screen pixels across.
			# Keep its uneven outline but collapse the bevel and top to a peak.
			if size.x < .18:
				if band == 1:
					continue
				var peak := pos + axis * (size * (lean + Vector3.UP)) - Vector3.UP * .055
				for n in range(0, previous.size(), 2):
					_face(st, [previous[n], previous[(n+2)%previous.size()], peak],
							[Vector2.ZERO, Vector2.RIGHT, Vector2.ONE], value, 0.)
				return
			for n in ring.size():
				var m := (n + 1) % ring.size()
				var paper := float(seal and band == 1 and n in [0, 4])
				_face(st, [previous[n], previous[m], ring[m]], [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE], value, paper)
				_face(st, [previous[n], ring[m], ring[n]], [Vector2.ZERO, Vector2.ONE, Vector2.DOWN], value, paper)
		previous = ring
	for i in range(1, previous.size() - 1):
		_face(st, [previous[0], previous[i], previous[i + 1]], [Vector2.ONE, Vector2.ONE, Vector2.ONE], value, 0.)


static func _face(st: SurfaceTool, points: Array, uv: Array, value: float, paper: float) -> void:
	var edge: Vector3 = points[1] - points[0]
	var normal := edge.cross(points[2] - points[0]).normalized()
	var light := .74 + .67 * normal.dot(Vector3(-.55, .81, .21))
	for i in 3:
		st.set_uv(uv[i])
		st.set_uv2(Vector2(maxf(.32, light) * value, paper))
		st.add_vertex(points[i])
