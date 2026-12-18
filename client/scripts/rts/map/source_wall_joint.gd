extends RefCounted
## Fit whole tiles between the two shared joint planes to keep crenellations intact.

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var texcoords := PackedVector2Array()
var tangents := PackedFloat32Array()
var indices := PackedInt32Array()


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
