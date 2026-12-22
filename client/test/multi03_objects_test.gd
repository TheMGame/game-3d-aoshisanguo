extends SceneTree

const Region := preload("res://scenes/maps/skirmish_region.tscn")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const TowerPassage := preload("res://scripts/rts/map/tower_passage.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error(detail)


func _check_v3_material(visual: MeshInstance3D) -> void:
	var material := visual.mesh.surface_get_material(0) as StandardMaterial3D
	_check(material != null and material.albedo_texture != null
		and material.albedo_texture.get_size() == Vector2(4096, 4096),
		"Full-resolution V3 masonry atlas on %s" % visual.name)


func _run() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_objects.json"))
	var region := Region.instantiate()
	region.preview_layout_file = "res://data/mvp/multi03.json"
	region.preview_objects_file = "res://data/mvp/multi03_objects.json"
	region.get_node("Terrain").data_directory = "res://scenes/maps/langzhong"
	var container := Node.new()
	root.add_child(container)
	container.add_child(region)
	var found: Dictionary = {}
	var trees := 0
	var variants := {}
	var wood := 0
	var mines := 0
	var heads := 0
	for parent_node: Node3D in [region.placements, region.wood_sources]:
		for instance: Node3D in parent_node.get_children():
			_check(instance.has_meta("source_index"), "Unexpected unindexed prop")
			if not instance.has_meta("source_index"):
				continue
			var index := int(instance.get_meta("source_index"))
			_check(not found.has(index), "Duplicate source index %d" % index)
			found[index] = true
			var row: Dictionary = data.objects[index]
			_check(instance.get_meta("model_id") == row.model_id, "Wrong model ID at %d" % index)
			if int(row.class_index) in [37, 38]:
				if row.class_index == 38:
					var gate := instance.get_node_or_null("Gate") as CityGate
					_check(gate != null and gate.has_node("Gatehouse/gate") and not gate.is_open
						and not gate.locked and gate.left_door.basis.is_equal_approx(Basis.IDENTITY)
						and gate.right_door.basis.is_equal_approx(Basis.IDENTITY)
						and gate.scale.is_equal_approx(Vector3.ONE * CityGate.MODEL_SCALE),
						"Gatehouse and closed, unlocked doors at uniform scale")
					if gate != null:
						_check_v3_material(gate.get_node("Gatehouse/gate"))
						_check_v3_material(gate.left_door)
						_check_v3_material(gate.right_door)
				else:
					_check(instance.get_child(0) is MeshInstance3D, "Solid wall geometry")
					_check_v3_material(instance.get_child(0))
					if row.model_id == "MODEL-052":
						var tower := instance.get_node_or_null("Tower") as MeshInstance3D
						_check(tower != null and tower.mesh != null
							and is_equal_approx(tower.basis.x.length(), 1.0)
							and is_equal_approx(tower.basis.y.length(), 1.0)
							and is_equal_approx(tower.basis.z.length(), TowerPassage.DEPTH_SCALE),
							"v3 masonry tower only stretched along the wall depth")
			elif int(row.class_index) != 9:
				var visual := instance.get_node("Canopy") if instance is WoodSource else instance
				var model := visual.get_child(0) as Node3D
				if int(row.class_index) in [30, 31]:
					var id := int(String(row.model_id).trim_prefix("MODEL-"))
					_check(model is MeshInstance3D and model.name == "Tree_%03d" % id
						and model.mesh.resource_path.begins_with("res://assets/environment/vegetation/tree_library.glb::"),
						"Wrong tree mesh at %d" % index)
				else:
					_check(model != null and model.scene_file_path.ends_with(".glb"),
						"Missing source object GLB at %d" % index)
				if instance.has_node("DetachedHead"):
					var head := instance.get_node("DetachedHead")
					_check(head.scene_file_path.ends_with("/buddha_head.glb"), "Detached Buddha head")
					heads += 1
			_check(instance.visible and Vector2(instance.position.x, instance.position.z) == Vector2(row.at[0], row.at[1]),
					"Hidden or misplaced object %d" % index)
			if instance is WoodSource:
				if instance.resource_kind == "wood":
					var crown := instance.get_node("Canopy").get_child(0) as MeshInstance3D
					if crown != null:
						variants[crown.mesh.get_rid()] = true
						_check(is_equal_approx(float(instance.get_meta("canopy_height")), crown.get_aabb().end.y * crown.scale.y),
							"Wrong tree pick height at %d" % index)
					_check(instance.remaining == int(row.capacity), "Wrong tree capacity at %d" % index)
					trees += 1
					wood += instance.remaining
				else:
					_check(instance.mine.has_node("Tunnel") and instance.mine.has_node("Platform")
							and instance.mine.has_node("Cliff2"), "Iron mine gallery embedded in the cliff")
					_check(int(row.record_reserve) == 3500 and row.capacity == null, "Mine table value and unknown live reserve")
					_check(instance.remaining == [8000, 9000, 10000][mines], "Wrong preview mine capacity")
					mines += 1
			elif int(row.class_index) == 200:
				_check(instance.position.x == 21.0 and instance.position.z == 123.0, "Eagle subcell coordinates")
				_check(instance.get_child(0).scene_file_path.ends_with("/eagle.glb"), "Eagle visual")
	region.observe(Vector3(42, 0, 42), 3)
	region.refresh_overview()
	_check(region.can_see(Vector3(126, 0, 126)) and region.is_explored(Vector3.ZERO), "Whole city visibility")
	_check(found.size() == 380 and region.placements.get_child_count() == 49, "Static source count")
	_check(heads == 1, "One detached head next to the Langzhong statues")
	_check(trees == 328 and wood == 56531 and mines == 3, "Resource totals")
	_check(variants.size() == 18, "All 18 Langzhong tree models are distinct")
	_check(region.wood_sources.get_child_count() == 331, "Harvestable source count")
	print("Langzhong source projections: %d objects, %d wood, %d mines, %d failures" % [found.size(), wood, mines, failures])
	container.free()
	quit(1 if failures else 0)
