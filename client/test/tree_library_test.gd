extends SceneTree
## Check model identity, shared GPU resources, and the harvestable lifetime of every tree.
const Art := preload("res://scripts/rts/map/source_map_art.gd")
const Fallen := preload("res://scripts/rts/map/felled_tree.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error(detail)


func _run() -> void:
	var game := RtsMatch.new()
	var codes := range(9, 16) + [33, 45, 46] + range(61, 71) + range(187, 211) + [212, 213] + range(223, 237)
	var meshes := {}
	var materials := {}
	for code: int in codes:
		var brush := code >= 208 and code <= 210
		var bamboo := code >= 193 and code <= 206
		var record := {"model_id": "MODEL-%03d" % code, "class_index": 31 if brush else 30, "source_index": 1}
		var visual := Art.make(record, "")
		record.source_index = 2
		var other := Art.make(record, "")
		var mesh := visual.get_child(0) as MeshInstance3D
		var copy := other.get_child(0) as MeshInstance3D
		_check(mesh.mesh == copy.mesh and mesh.transform != copy.transform, "Share mesh, vary orientation %d" % code)
		_check(mesh.mesh.get_surface_count() == 1 and mesh.get_aabb().size.y > 0.1, "Nonempty single surface %d" % code)
		_check(mesh.material_override.get_shader_parameter("atlas") is Texture2D, "Missing atlas %d" % code)
		_check(visual.has_meta("culms") == bamboo, "Bamboo culms %d" % code)
		meshes[mesh.mesh.get_rid()] = true
		materials[mesh.material_override.get_rid()] = true
		other.free()
		if brush:
			visual.free()
			continue
		var tree := WoodSource.new()
		visual.name = "Canopy"
		tree.add_child(visual)
		root.add_child(tree)
		var fallen := Fallen.new()
		fallen.fell(game, tree, Vector3.LEFT)
		game.elapsed += 0.4
		fallen._process(0.0)
		_check(visual.visible and not fallen.visible and visual.basis.y.x > 0.0, "Falling away from worker %d" % code)
		game.elapsed += 0.6
		fallen._process(0.0)
		_check(fallen.visible and not visual.visible and tree.remaining == tree.capacity, "Felling %d" % code)
		var remains := fallen.get_child(0) as MeshInstance3D
		_check((remains.mesh.get_aabb().size.y < 0.21) == bamboo, "Felled tree or bamboo poles %d" % code)
		tree.harvest(tree.capacity)
		_check(not fallen.visible and tree.get_node("Stump").is_visible_in_tree(), "Exhausted stump %d" % code)
		tree.free()
	game.free()
	_check(meshes.size() == 60 and materials.size() == 1, "Unique models with shared material")
	print("Tree library: %d models, %d materials, %d failures" % [meshes.size(), materials.size(), failures])
	quit(1 if failures else 0)
