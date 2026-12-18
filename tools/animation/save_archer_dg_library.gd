extends SceneTree
## Save the staged Blender retarget as a library for the existing archer rig.
## godot --headless --path client --script ../tools/animation/save_archer_dg_library.gd -- <staging folder>

const ARCHER := "res://assets/characters/archer/archer_rigged.glb"
const OUTPUT := "res://assets/characters/archer/dg_animations.res"


func _initialize() -> void:
	call_deferred("_save")


func _save() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("Expected the staging folder containing archer_dg.glb and actions.json")
		return
	var folder := args[0]
	var actions = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("actions.json")))
	if typeof(actions) != TYPE_ARRAY:
		_fail("Could not read actions.json")
		return

	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(folder.path_join("archer_dg.glb"), state) != OK:
		_fail("Could not import the staged GLB")
		return
	var source := document.generate_scene(state)
	var target := (load(ARCHER) as PackedScene).instantiate()
	root.add_child(source)
	root.add_child(target)

	var from_player := source.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var to_player := target.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var from_rig := source.find_child("Skeleton3D", true, false) as Skeleton3D
	var to_rig := target.find_child("Skeleton3D", true, false) as Skeleton3D
	if not _matching_rigs(from_rig, to_rig):
		_fail("The staged and runtime archer bind poses differ")
		return
	var rig_path := to_player.get_node(to_player.root_node).get_path_to(to_rig)
	var library := AnimationLibrary.new()
	for info: Dictionary in actions:
		var name := StringName(info["name"])
		if not from_player.has_animation(name) or to_player.has_animation(name):
			_fail("Missing or conflicting animation: " + name)
			return
		var clip := from_player.get_animation(name).duplicate() as Animation
		if not is_equal_approx(clip.length, float(info["duration"])):
			_fail("Duration mismatch: " + name)
			return
		for track in clip.get_track_count():
			var path := clip.track_get_path(track)
			var bone := path.get_concatenated_subnames()
			if to_rig.find_bone(bone) < 0:
				_fail("Unknown bone track: " + str(path))
				return
			clip.track_set_path(track, NodePath(str(rig_path) + ":" + bone))
		clip.step = info["frame_step"]
		clip.loop_mode = Animation.LOOP_LINEAR if info["loop"] else Animation.LOOP_NONE
		clip.optimize(0.0005, 0.0005)
		if library.add_animation(name, clip) != OK:
			_fail("Could not add animation: " + name)
			return
	library.set_meta("actions", actions)
	var error := ResourceSaver.save(library, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		_fail(error_string(error))
		return
	print("Saved ", library.get_animation_list().size(), " dg clips to ", OUTPUT)
	quit()


func _matching_rigs(source: Skeleton3D, target: Skeleton3D) -> bool:
	if source.get_bone_count() != target.get_bone_count():
		return false
	for i in source.get_bone_count():
		var j := target.find_bone(source.get_bone_name(i))
		if j < 0 or not source.get_bone_global_rest(i).is_equal_approx(target.get_bone_global_rest(j)):
			return false
	return true


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
