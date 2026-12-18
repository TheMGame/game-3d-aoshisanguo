extends SceneTree

const Art := preload("res://scripts/rts/map/source_construction_art.gd")
const Study := preload("res://scripts/rts/map/source_model_study.gd")

class FlatRegion extends RtsRegion:
	func ground_position(point: Vector3) -> Vector3:
		return Vector3(point.x, 0.0, point.z)

var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	call_deferred("_run")


func check_model(node: Node3D, path: String) -> void:
	check(node != null and node.scene_file_path == path, "GLB scene path " + path)
	if node != null:
		check(node is MeshInstance3D or not node.find_children("*", "MeshInstance3D", true, false).is_empty(),
				"Model has rendered geometry " + path)
		check(node.transform == Transform3D.IDENTITY, "Keep authored pivot and scale " + path)
		node.free()


func _run() -> void:
	var paths := {}
	for frame in 30:
		var path := Art.frame_path(frame)
		paths[path] = true
		check_model(Art.make(frame), path)
	check(paths.size() == 30, "Ten distinct three-phase groups")
	check(Art.frame_path(9).ends_with("/construction/construction_stage_0.glb"), "Fourth group default directory")
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json"))
	for kind: String in ["barracks", "spear_barracks", "bow_barracks", "market"]:
		var asset: String = catalog.buildings[kind].asset
		var path := "res://assets/buildings/%s/%s.glb" % [asset, asset]
		var scene := load(path) as PackedScene
		check_model(scene.instantiate() if scene != null else null, path)
	for id: String in ["spear_rack", "archery_target"]:
		check_model(Art.make_accessory(id), "res://assets/buildings/barracks/props/%s.glb" % id)
	var absent := Art.make_accessory("unknown")
	check(not absent.find_children("*", "Label3D", true, false).is_empty(), "Unknown accessory uses labelled cube")
	absent.free()
	var unavailable := Art._load_visual("res://assets/buildings/missing_item.glb", "枪架（缺少模型）")
	var unavailable_labels := unavailable.find_children("*", "Label3D", true, false)
	check(unavailable_labels.size() == 1 and unavailable_labels[0].text == "枪架（缺少模型）", "Unavailable registered file")
	unavailable.free()
	for frame in range(30, 36):
		var missing := Art.make(frame)
		var labels := missing.find_children("*", "Label3D", true, false)
		check(labels.size() == 1 and labels[0].text.contains(str(frame)), "Missing frame caption %d" % frame)
		missing.free()
	var slots := [
		{"kind": 0, "delta": [-4, 2]}, {"kind": 1, "delta": [-2, -1]},
		{"kind": 2, "delta": [0, 0]}, {"kind": 3, "delta": [4, 2]}]
	var layout := Art.initialize_slots(slots, 1)
	var alt := Art.initialize_slots(slots, 2)
	check(layout != alt and layout == Art.initialize_slots(slots, 1), "Reproducible fixture seed")
	var region := FlatRegion.new()
	for stage in 3:
		var expected := [15 + stage, 18 + stage, 24 + stage, 27 + stage]
		var parts := Art.parts_for_stage(layout, stage)
		var study := Study.make(region, Vector2i(15, 20), {"geometry": null, "slots": slots}, [], {}, stage, 1)
		check(study.get_child_count() == slots.size(), "One piece for each source slot")
		for i in slots.size():
			check(parts[i].frame == expected[i], "Stable slot variant across stage %d, slot %d" % [stage, i])
			var piece := study.get_child(i) as Node3D
			check(piece.scene_file_path == Art.frame_path(expected[i]), "Piece at slot %d" % i)
			var delta: Array = slots[i].delta
			check(piece.position == Vector3(15.5 + delta[0], 0, 20.5 + delta[1]) and piece.scale == Vector3.ONE,
					"Place native-sized piece at source anchor")
		study.free()
	var hole := [{"kind": 1, "delta": [4, 8]}, {"kind": null, "delta": [-1, -1]},
			{"kind": 0, "delta": [0, 0]}]
	var hole_phase := Art.parts_for_stage(Art.initialize_slots(hole, 1), 2)
	check(hole_phase == [{"frame": 20, "delta": [4, 8]}, {"frame": 0, "delta": [4, 8]}],
			"Original prefix scan and missing-slot frame/anchor fallback")
	check(Art.parts_for_stage(Art.initialize_slots([], 1), 0).is_empty(), "No construction slots")
	region.free()
	print("Construction art: 36 GLBs, 6 missing frames, %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
