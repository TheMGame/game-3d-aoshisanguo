extends SceneTree
## Bake sampled native transforms into an independent library. The model's GLB stays intact.

func _initialize() -> void:
	call_deferred("bake")

func bake() -> void:
	var args := OS.get_cmdline_user_args()
	var folder := args[0]
	var output := args[1] if args.size() > 1 else "dg_animations.res"
	var catalog: Array = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("catalog.json")))
	var stream := FileAccess.open(folder.path_join("tracks.bin"), FileAccess.READ)
	var model := (load("res://assets/characters/farmer_work_rig/farmer_work_rig.glb") as PackedScene).instantiate()
	root.add_child(model)
	var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var skel := model.find_child("Skeleton3D", true, false) as Skeleton3D
	var skel_path := str(player.get_node(player.root_node).get_path_to(skel))
	var library := AnimationLibrary.new()
	var actions := []
	for entry in catalog:
		var info: Dictionary = entry.action
		var clip := Animation.new()
		clip.resource_name = info.name
		clip.length = info.seconds
		clip.step = info.frame_step
		clip.loop_mode = Animation.LOOP_LINEAR if info.loop else Animation.LOOP_NONE
		for layout in entry.layout:
			var bone: String = layout[0]
			assert(skel.find_bone(bone) >= 0)
			var rotation: bool = layout[1] == "rotation"
			var count := int(layout[2])
			var track := clip.add_track(Animation.TYPE_ROTATION_3D if rotation else Animation.TYPE_POSITION_3D)
			clip.track_set_path(track, NodePath(skel_path + ":" + bone))
			var width := 4 if rotation else 3
			var data := stream.get_buffer(count * 4 * width).to_float32_array()
			for k in count:
				var i := k * width
				var time := minf(k * clip.step, clip.length)
				if rotation:
					clip.rotation_track_insert_key(track, time, Quaternion(data[i], data[i+1], data[i+2], data[i+3]).normalized())
				else:
					clip.position_track_insert_key(track, time, Vector3(data[i], data[i+1], data[i+2]))
		clip.optimize(0.0005, 0.0005)
		if library.add_animation(info.name, clip) != OK:
			quit(1)
			return
		actions.append(info)
	assert(stream.get_position() == stream.get_length())
	library.set_meta("actions", actions)
	var error := ResourceSaver.save(library, "res://assets/characters/farmer_work_rig".path_join(output), ResourceSaver.FLAG_COMPRESS)
	print("Saved ", actions.size(), " dg clips: ", error_string(error))
	quit(0 if error == OK else 1)
