extends RefCounted
## Raise the original watchtower and cut a continuous vault between its two
## curtain-wall sockets. All towers share the resulting mesh.
const Access := preload("res://scripts/rts/map/wall_access_art.gd")
const WallJoint := preload("res://scripts/rts/map/source_wall_joint.gd")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const SOCKET := Vector3(1.85, 0, 0.55)
const DEPTH_SCALE := 1.13
const PROJECTION := 0.44
const CENTER := (SOCKET.z - PROJECTION) / DEPTH_SCALE
const DECK := WallJoint.DECK * CityGate.MODEL_SCALE
const LIFT := 2.2
const ROOF_Y := 7.43 + LIFT
const HEIGHT := 8.97 + LIFT
const RADIUS := 2.22
const SPRING := DECK + 2.66
const RISE := 0.53
const RIM := 0.38
const FACE := 3.41
const COURSES := 7
const WEDGES := 15
const PORT_RADIUS := 0.50
const PORT_SILL := DECK + 0.70
const PORT_TOP := DECK + 2.12
const PORT_RIM := 0.16
const PORT_WEDGES := 11
static var _tower: ArrayMesh


## Local arrow origin at the outer lip of each opening, facing out of the
## tower. The pair on the city side lines up with the pair on the field side.
static func port(index: int, exterior: bool) -> Vector3:
	return Vector3(-1.32 if index == 0 else 1.32, DECK + 1.40, 4.63 if exterior else -3.43)


static func create(source: Mesh, left_end: bool, right_end: bool) -> MeshInstance3D:
	if _tower == null:
		_tower = _open_shell(source)
		_line_vault(_tower)
	var visual := MeshInstance3D.new()
	visual.mesh = _tower
	if left_end:
		_close_end(visual, -1)
	if right_end:
		_close_end(visual, 1)
	return visual


static func _close_end(visual: MeshInstance3D, side: int) -> void:
	# At the map boundary a blind arch closes the exposed side of the last tower.
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(Access.stone_material())
	var a := Vector3(2.8 * side, DECK, CENTER - RADIUS)
	var b := a + Vector3.BACK * RADIUS * 2
	var up := Vector3.UP * (SPRING + RISE - DECK)
	for normal: Vector3 in [Vector3.LEFT, Vector3.RIGHT]:
		Access._quad(s, a, b, b + up, a + up, normal, Vector2.ZERO, Vector2(5, 3), 0)
	var cap := MeshInstance3D.new()
	cap.mesh = s.commit()
	visual.add_child(cap)


static func _open_shell(source: Mesh) -> ArrayMesh:
	var arrays := source.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var remove := PackedByteArray()
	remove.resize(points.size())
	for i in points.size():
		var p := points[i]
		# Keep the plinth planted and the roof, embrasures and coping intact.
		# Only stretch the masonry below and alongside the old doorway.
		p.y += 1.4 * clampf(p.y / 4.25, 0, 1) + (LIFT - 1.4) * clampf((p.y - 4.25) / 2.25, 0, 1)
		points[i] = p
		# Strip out the original blind recesses and their triangular plugs.
		# The replacement brickwork laps over the edges of both cutouts.
		if absf(p.x) < 1.96 and p.y > PORT_SILL - 0.13 and p.y < DECK + 2.70:
			remove[i] = 1
			continue
		var z := absf(p.z - CENTER)
		if z > RADIUS + 0.025 or p.y < DECK - 0.025:
			continue
		var ceiling := SPRING + RISE * sqrt(maxf(0.0, 1.0 - z * z / (RADIUS * RADIUS)))
		if p.y < ceiling + 0.025:
			remove[i] = 1
	# Cut away the old steps and both side walls. The dressed stone surround
	# overlaps the cut edges of the irregular triangulated brickwork.
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var count := 0
	for i in range(0, indices.size(), 3):
		if remove[indices[i]] or remove[indices[i + 1]] or remove[indices[i + 2]]:
			continue
		indices[count] = indices[i]
		indices[count + 1] = indices[i + 1]
		indices[count + 2] = indices[i + 2]
		count += 3
	indices.resize(count)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, source.surface_get_material(0))
	return mesh


static func _profile(i: int, thickness: float) -> Vector3:
	var radius := RADIUS + thickness
	if i < COURSES:
		return Vector3(0, lerpf(DECK, SPRING, float(i) / COURSES), CENTER - radius)
	if i > COURSES + WEDGES:
		return Vector3(0, lerpf(SPRING, DECK, float(i - COURSES - WEDGES) / COURSES), CENTER + radius)
	var angle := PI * (i - COURSES) / WEDGES
	return Vector3(0, SPRING + (RISE + thickness) * sin(angle), CENTER - radius * cos(angle))


static func _line_vault(mesh: ArrayMesh) -> void:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(Access.stone_material())
	var brickwork := SurfaceTool.new()
	brickwork.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	material.vertex_color_use_as_albedo = true
	brickwork.set_material(material)
	var along := Vector3.RIGHT * FACE
	var a := _profile(0, 0)
	var b := _profile(2 * COURSES + WEDGES, 0)
	Access._quad(s, a - along, a + along, b + along, b - along, Vector3.UP,
			Vector2.ZERO, Vector2(FACE * 2, RADIUS * 2 * DEPTH_SCALE), 5)
	for side: int in [-1, 1]:
		var end := along * side
		var sill := Vector3.DOWN * RIM
		Access._quad(s, a + end, b + end, b + end + sill, a + end + sill, end,
				Vector2.ZERO, Vector2(RADIUS * 2, RIM), 4)
		_ports(s, brickwork, side)
	var distance := 0.0
	for i in 2 * COURSES + WEDGES:
		a = _profile(i, 0)
		b = _profile(i + 1, 0)
		var c := _profile(i + 1, RIM)
		var d := _profile(i, RIM)
		var normal := Vector3.RIGHT.cross(b - a)
		var next := distance + a.distance_to(b)
		# The two vertical walls, including the arrow ports, are built above.
		if i >= COURSES and i < COURSES + WEDGES:
			Access._quad(s, a - along, a + along, b + along, b - along, normal,
					Vector2(0, distance), Vector2(FACE * 2, next), 5)
		for side: int in [-1, 1]:
			var x := along * side
			Access._quad(s, d + x, d + x * 0.65, c + x * 0.65, c + x, -normal,
					Vector2(0, distance), Vector2(1.2, next), 4)
			_trim(s, [a + x, b + x, c + x, d + x], Vector3.RIGHT * side, distance)
		distance = next
	s.index()
	s.commit(mesh)
	brickwork.index()
	brickwork.generate_tangents()
	brickwork.commit(mesh)


static func _ports(s: SurfaceTool, brickwork: SurfaceTool, side: int) -> void:
	var normal := Vector3.BACK * side
	var outer_z := port(0, side > 0).z - side * 0.11
	var inner_z := CENTER + side * RADIUS
	var half := 2.42
	var low := DECK + 0.29
	var top := DECK + 3.0
	# Turn the panel edges into the old shell, which is slightly battered.
	var panel := [Vector3(-half, low, outer_z), Vector3(-half, top, outer_z),
			Vector3(half, top, outer_z), Vector3(half, low, outer_z)]
	for i in 4:
		var a: Vector3 = panel[i]
		var b: Vector3 = panel[(i + 1) % 4]
		var depth := normal * 0.35
		Access._quad(s, a, b, b - depth, a - depth, Vector3.BACK.cross(b - a),
				Vector2.ZERO, Vector2(a.distance_to(b), 0.35), 4)
	for index in 2:
		var center := port(index, side > 0)
		var mouth := _port_profile(center, 0.0)
		var surround := _port_profile(center, PORT_RIM)
		var inside := _port_profile(Vector3(center.x, center.y, inner_z), 0.20)
		var facade := _port_profile(Vector3(center.x, center.y, outer_z), PORT_RIM)
		_port_wall(brickwork, facade, normal, index, half, low, top)
		_port_wall(brickwork, inside, -normal, index, FACE, DECK, SPRING)
		for i in mouth.size():
			var j := (i + 1) % mouth.size()
			var inward := (mouth[j] - mouth[i]).cross(Vector3.BACK)
			# The reveals splay inwards so archers can aim across the field.
			_lining(brickwork, [mouth[i], mouth[j], inside[j], inside[i]], inward, true)
			Access._quad(s, surround[i], surround[j], facade[j], facade[i], -inward,
					Vector2(i, 0), Vector2(i + 0.4, 0.11), 4)
			_trim(s, [mouth[i], mouth[j], surround[j], surround[i]], normal, i * 0.4)


static func _port_profile(center: Vector3, extra: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	var radius := PORT_RADIUS + extra
	var spring := PORT_TOP - PORT_RADIUS
	for i in 3:
		points.append(Vector3(center.x - radius, lerpf(PORT_SILL - extra, spring, i / 3.0), center.z))
	for i in PORT_WEDGES + 1:
		var angle := PI * i / PORT_WEDGES
		points.append(Vector3(center.x - radius * cos(angle), spring + radius * sin(angle), center.z))
	for i in range(2, -1, -1):
		points.append(Vector3(center.x + radius, lerpf(PORT_SILL - extra, spring, i / 3.0), center.z))
	return points


static func _port_wall(s: SurfaceTool, profile: PackedVector3Array, normal: Vector3,
		index: int, half: float, low: float, high: float) -> void:
	var left := profile[0]
	var right := profile[-1]
	var x0 := -half if index == 0 else 0.0
	var x1 := half if index == 1 else 0.0
	_bricks(s, Vector3(x0, low, left.z), Vector3(left.x, low, left.z), high, normal)
	_bricks(s, Vector3(right.x, low, left.z), Vector3(x1, low, left.z), high, normal)
	_bricks(s, Vector3(left.x, low, left.z), Vector3(right.x, low, left.z), left.y, normal)
	for i in range(3, 3 + PORT_WEDGES):
		_bricks(s, profile[i], profile[i + 1], high, normal)


static func _bricks(s: SurfaceTool, a: Vector3, b: Vector3, high: float, normal: Vector3) -> void:
	_lining(s, [a, b, Vector3(b.x, high, b.z), Vector3(a.x, high, a.z)], normal)


static func _lining(s: SurfaceTool, corners: Array[Vector3], facing: Vector3, reveal := false) -> void:
	# Reuse the uninterrupted courses on the lower flank of wall_kit_v3.
	# Its baked UV island has the brick rows running almost along the V axis.
	const ORIGIN := Vector2(0.488678, 0.564609)
	const ROW := Vector2(-0.000186, 0.011124)
	const UP := Vector2(-0.008285, -0.000168)
	var normal := (corners[3] - corners[1]).cross(corners[2] - corners[0]).normalized()
	var reverse := normal.dot(facing) < 0
	s.set_normal(-normal if reverse else normal)
	for i in ([0, 2, 1, 0, 3, 2] if reverse else [0, 1, 2, 0, 2, 3]):
		var p := corners[i]
		var outside := absf(p.z) > 3.0
		var shade := 1.0 if outside else 0.50
		var u := absf(p.x) * (1.0 if outside else 0.70)
		var v := (p.y - DECK) * 0.71 + 1.49
		if reveal:
			# Occlusion deepens towards the hall even under flat ambient light.
			shade = 0.48 if outside else 0.075
			u = absf(p.z - corners[0].z)
			v = 1.68 + corners[0].distance_to(corners[1]) * float(i == 1 or i == 2)
		s.set_uv(ORIGIN + ROW * (u - 2.55) + UP * v)
		s.set_color(Color(shade, shade, shade))
		s.add_vertex(p)


static func _trim(s: SurfaceTool, corners: Array[Vector3], facing: Vector3, at: float) -> void:
	# Separate chamfered voussoirs catch the light around each mouth.
	var center := (corners[0] + corners[1] + corners[2] + corners[3]) * 0.25
	var inset := PackedVector3Array()
	for corner in corners:
		inset.append(corner.lerp(center, 0.08) + facing * 0.035)
	var lo := Vector2(at, 0)
	var hi := lo + Vector2(corners[0].distance_to(corners[1]), RIM)
	for i in 4:
		var j := (i + 1) % 4
		Access._quad(s, corners[i], corners[j], inset[j], inset[i], facing, lo, hi, 4)
	Access._quad(s, inset[0], inset[1], inset[2], inset[3], facing, lo, hi, 4)
