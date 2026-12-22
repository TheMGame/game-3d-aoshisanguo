extends RefCounted

const SILHOUETTE := preload("res://scenes/maps/character_behind_structure.gdshader")
const BUILDING_STENCIL := 42
const PICK_SURFACE := &"_rts_pick_surface"


class PickSurface:
	var triangles := TriangleMesh.new()
	var task := -1

	func finish() -> TriangleMesh:
		if task != -1:
			WorkerThreadPool.wait_for_task_completion(task)
			task = -1
			var window := (Engine.get_main_loop() as SceneTree).root
			if window.tree_exiting.is_connected(finish):
				window.tree_exiting.disconnect(finish)
		return triangles


## The gate alone has 870k triangles. Read the immutable model arrays on the
## main thread, then build its ray index without accessing the renderer or scene.
## Each shared mesh owns just one index, released with the last instance.
static func prepare_picking(root: Node3D) -> void:
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		if mesh == null or mesh.has_meta(PICK_SURFACE):
			continue
		# Headless simulations rarely pick large city meshes. surface_distance
		# can request the same triangle index lazily on an actual ray hit.
		if DisplayServer.get_name() == "headless" and mesh.get_surface_count() > 0 \
				and mesh.surface_get_array_index_len(0) > 300000:
			continue
		var surfaces := []
		for i in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays := mesh.surface_get_arrays(i)
			surfaces.append([arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX]])
		if not surfaces.is_empty():
			var pick := PickSurface.new()
			mesh.set_meta(PICK_SURFACE, pick)
			pick.task = WorkerThreadPool.add_task(_build_pick_surface.bind(pick, surfaces))
			# Closing during a load must join the worker before scripts unload.
			(Engine.get_main_loop() as SceneTree).root.tree_exiting.connect(pick.finish)


static func _build_pick_surface(pick: PickSurface, surfaces: Array) -> void:
	var faces := PackedVector3Array()
	for surface: Array in surfaces:
		var vertices: PackedVector3Array = surface[0]
		if surface[1] == null:
			faces.append_array(vertices)
			continue
		var indices: PackedInt32Array = surface[1]
		var offset := faces.size()
		faces.resize(offset + indices.size())
		for i in indices.size():
			faces[offset + i] = vertices[indices[i]]
	pick.triangles.create_from_faces(faces)
	pick.finish.call_deferred()


static func surface_distance(root: Node3D, origin: Vector3, direction: Vector3, visible_only := true) -> float:
	var best := INF
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.mesh == null or (visible_only and not mesh.is_visible_in_tree()):
			continue
		var inverse := mesh.global_transform.affine_inverse()
		var start := inverse * origin
		var ray := inverse.basis * direction
		if mesh.get_aabb().intersects_ray(start, ray) == null:
			continue
		# A roof's bounding box includes air above its eaves. Only the actual
		# surface can hide a building behind it. An immediate click before the
		# worker finishes must use that same surface, never a bounding box.
		var pick: PickSurface = mesh.mesh.get_meta(PICK_SURFACE) if mesh.mesh.has_meta(PICK_SURFACE) else null
		var triangles := pick.finish() if pick != null else mesh.mesh.generate_triangle_mesh()
		if triangles == null:
			continue
		var hit := triangles.intersect_ray(start, ray.normalized())
		if not hit.is_empty():
			best = minf(best, origin.distance_to(mesh.to_global(hit.position)))
	return best


static func mark_structure(root: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for model: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if model.mesh == null:
			continue
		if model.material_override != null:
			model.material_override = _stencil_material(model.material_override)
			continue
		for index in model.mesh.get_surface_count():
			model.set_surface_override_material(index, _stencil_material(model.get_active_material(index)))


static func reveal_character(model: Node3D) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or mesh.mesh.get_surface_count() == 0:
			continue
		var source := mesh.get_active_material(0) as BaseMaterial3D
		var overlay := ShaderMaterial.new()
		overlay.shader = SILHOUETTE
		overlay.render_priority = 1
		if source != null:
			if source.albedo_texture != null:
				overlay.set_shader_parameter("character_texture", source.albedo_texture)
			overlay.set_shader_parameter("character_color", source.albedo_color)
			if source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
				overlay.set_shader_parameter("alpha_cutoff", source.alpha_scissor_threshold)
		mesh.material_overlay = overlay


static func _stencil_material(source: Material) -> Material:
	if source != null and not source is BaseMaterial3D:
		return source
	var material := StandardMaterial3D.new() if source == null else source.duplicate() as BaseMaterial3D
	material.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
	material.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
	material.stencil_reference = BUILDING_STENCIL
	return material
