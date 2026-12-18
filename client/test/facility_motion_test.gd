extends SceneTree
## Exercise the actual imported worker rig and the procedural tool tracks.
const Motion := preload("res://scripts/rts/units/facility_motion.gd")
const Tools := preload("res://scripts/rts/units/workshop_tools.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	if not ok:
		push_error(description)
		failures += 1


func _run() -> void:
	var model := CharacterModel.new()
	root.add_child(model)
	model.setup("res://assets/characters/farmer_work_rig")
	model.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var tools := Tools.new(model)
	var skeleton := model.skeleton
	check(Motion.POUND_TIME == Motion.STEP * 48 and Motion.BREW_TIME == Motion.STEP * 48,
			"All five workshop stations use 48 updates")
	check(Motion.FIELD_TIME == Motion.STEP * 36 and Motion.FEED_TIME == Motion.STEP * 76,
			"Field and trough durations are independent")
	for job in ["food", "wine"]:
		var action := "craft/pound" if job == "food" else "craft/stir"
		var tool := tools._pestle if job == "food" else tools._paddle
		var clip := model.anim.get_animation(action)
		tools.work(job)
		model.anim.play(action, 0.0)
		var reach_error := 0.0
		var span := AABB()
		for i in 48:
			model.anim.seek(clip.length * i / 48.0, true)
			model.anim.advance(0.0)
			skeleton.force_update_all_bone_transforms()
			for finger in ["RightHandMiddle1", "LeftHandMiddle1"]:
				var knuckle := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone(finger)).origin)
				var error := (knuckle - tool.global_position).cross(tool.global_basis.y).length()
				reach_error = maxf(reach_error, error)
			if i == 0:
				span.position = tool.position
			span = span.expand(tool.position)
		check(reach_error < 0.05, "%s grip too far from tool shaft (%f m)" % [job, reach_error])
		if job == "food":
			check(span.size.y > 0.33 and span.position.y < 0.22 and span.size.z < 0.1, "Pestle meets bowl on downstroke")
		else:
			check(span.size.x > 0.17 and span.size.z > 0.12 and span.end.y < 0.69, "Stirrer rotates inside the vat")
		tools.stop()
		check(not tool.visible, "Stow tool during break")
	for size in [5, 7]:
		var action := "craft/feed%d" % size
		var clip := model.anim.get_animation(action)
		model.anim.play(action, 0.0)
		model.anim.seek(clip.length * 0.96, true)
		model.anim.advance(0.0)
		var point: Vector3 = model.props.Seeds.global_position
		check(absf(point.y - 0.3) < 0.04 and absf(point.z - (1.5 if size == 7 else 0.74)) < 0.04,
				"Grain lands on trough at pen size %d" % size)
	model.free()
	print("Facility animation: %d failures" % failures)
	quit(1 if failures else 0)
