extends RefCounted
## Fit whole tiles between the two shared joint planes to keep crenellations intact.

# Local dimensions of wall_kit_v3. The coping stays the same thickness.
# At 1.08 scale this gives a 6.6-wide crown and a 7.9-wide battered base.
const DECK := 5.34
const EXTRA_DECK := 0.86
const BATTER := 0.52
const HALF_CROWN := 2.18 + EXTRA_DECK
const HALF_BASE := 2.27 + EXTRA_DECK + BATTER

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var texcoords := PackedVector2Array()
var tangents := PackedFloat32Array()
var indices := PackedInt32Array()


static func widen(source: Mesh, gatehouse := false) -> ArrayMesh:
	# Shape one tile before fitting it to the mitres. Scaling individual
	# finished sections would separate their joints on bends.
	var arrays := source.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var shading: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var basis := PackedFloat32Array()
	if arrays[Mesh.ARRAY_TANGENT] != null:
		basis = arrays[Mesh.ARRAY_TANGENT]
	for i in points.size():
		var p := points[i]
		# The gate model includes a short run of wall on its right.
		# Blend the profile in past the pier, leaving the gate untouched.
		if gatehouse and p.x <= 6.6:
			continue
		var weight := smoothstep(6.6, 7.45, p.x) if gatehouse else 1.0
		var side := clampf(p.z / 1.4, -1.0, 1.0)
		var shift := weight * (EXTRA_DECK + BATTER * clampf(1.0 - p.y / DECK, 0.0, 1.0))
		var slope := -weight * side * BATTER / DECK if p.y < DECK else 0.0
		var stretch := 1.0 + shift / 1.4 if absf(p.z) < 1.4 else 1.0
		p.z += side * shift
		points[i] = p
		var n := shading[i]
		n.z /= stretch
		n.y -= slope * n.z
		shading[i] = n.normalized()
		if basis.is_empty():
			continue
		var t := Vector3(basis[i * 4], basis[i * 4 + 1], basis[i * 4 + 2])
		t.z = t.z * stretch + t.y * slope
		t = t.normalized()
		for axis in 3:
			basis[i * 4 + axis] = t[axis]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = shading
	if not basis.is_empty():
		arrays[Mesh.ARRAY_TANGENT] = basis
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, source.surface_get_material(0))
	return mesh


static func open_landing(wall: MeshInstance3D, center: Vector3, normal: Vector3, radius: float) -> void:
	# Lower just the inner coping at the top of the horse ramp. Use the
	# shared world-space landing so adjacent, mitred tiles agree on the cut.
	var across := Vector3.UP.cross(normal)
	var frame := wall.global_transform
	var length: float = wall.get_meta("deck_length")
	var local := wall.to_local(center)
	if local.x < -5.0 or local.x > length + 5.0:
		return
	var arrays := wall.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var changed := false
	for i in points.size():
		var p := points[i]
		if p.z < 1.26 + EXTRA_DECK or p.y < 5.28:
			continue
		var edge := absf(across.dot(frame * p - center))
		if edge <= radius:
			p.y = lerpf(minf(p.y, 5.31), p.y, smoothstep(radius - 0.24, radius, edge))
			points[i] = p
			changed = true
	if changed:
		arrays[Mesh.ARRAY_VERTEX] = points
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, wall.mesh.surface_get_material(0))
		wall.mesh = mesh


static func fit_tiles(source: Mesh, cap: Mesh, length: float, left_normal: Vector3,
		right_normal: Vector3, close_left: bool, close_right: bool) -> ArrayMesh:
	var fitted := new()
	var bounds := source.get_aabb()
	var tile_length := bounds.size.x
	var tile_count := maxi(1, roundi(length / tile_length))
	var left := Plane(left_normal, 0)
	var right := Plane(-right_normal, -right_normal.x * length)
	var base := source.surface_get_arrays(0)
	var source_vertices: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
	var source_indices: PackedInt32Array = base[Mesh.ARRAY_INDEX]
	for tile in tile_count:
		var vertex_offset: int = fitted.vertices.size()
		for vertex in source_vertices:
			var u := (tile + (vertex.x - bounds.position.x) / tile_length) / tile_count
			var start := -left_normal.z * vertex.z / left_normal.x
			var end := length - right_normal.z * vertex.z / right_normal.x
			vertex.x = lerpf(start, end, u)
			fitted.vertices.append(vertex)
		fitted.normals.append_array(base[Mesh.ARRAY_NORMAL])
		fitted.texcoords.append_array(base[Mesh.ARRAY_TEX_UV])
		fitted.tangents.append_array(base[Mesh.ARRAY_TANGENT])
		for index in source_indices:
			fitted.indices.append(vertex_offset + index)
	if close_left or close_right:
		var cap_arrays := cap.surface_get_arrays(0)
		if close_left:
			fitted._cap(cap_arrays, left, false)
		if close_right:
			fitted._cap(cap_arrays, right, true)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = fitted.vertices
	arrays[Mesh.ARRAY_NORMAL] = fitted.normals
	arrays[Mesh.ARRAY_TEX_UV] = fitted.texcoords
	arrays[Mesh.ARRAY_TANGENT] = fitted.tangents
	arrays[Mesh.ARRAY_INDEX] = fitted.indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, source.surface_get_material(0))
	return mesh


func _cap(arrays: Array, plane: Plane, reverse: bool) -> void:
	var first := vertices.size()
	var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var source_tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	for i in source.size():
		var point := source[i]
		# Reuse the end face from the supplied wall to close the exposed masonry.
		point.x = (plane.d - plane.normal.z * point.z + 0.012) / plane.normal.x
		vertices.append(point)
		normals.append(-plane.normal)
		var t := Vector3(0, source_tangents[i * 4 + 1], source_tangents[i * 4 + 2])
		t.x = -plane.normal.z * t.z / plane.normal.x
		t = t.normalized()
		tangents.append_array(PackedFloat32Array([t.x, t.y, t.z,
			source_tangents[i * 4 + 3] * (-1.0 if reverse else 1.0)]))
	texcoords.append_array(arrays[Mesh.ARRAY_TEX_UV])
	var source_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, source_indices.size(), 3):
		indices.append(first + source_indices[i])
		indices.append(first + source_indices[i + (2 if reverse else 1)])
		indices.append(first + source_indices[i + (1 if reverse else 2)])
