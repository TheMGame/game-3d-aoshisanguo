extends SceneTree
## Bake the archer's existing dg-公共 motion into each infantry skeleton's local axes.
## godot --headless --path client --script ../tools/animation/save_infantry_common.gd

const DIRECTORY := "res://assets/characters/"
const UNITS := ["crossbowman", "spearman", "gold_spearman", "swordsman", "axeman", "warrior", "defender", "strategist", "mystic"]

func _initialize() -> void:
	call_deferred("_save_all")

func _save_all() -> void:
	var source_scene := load(DIRECTORY + "archer/archer_rigged.glb") as PackedScene
	var source := source_scene.instantiate()
	var source_rig := source.find_child("Skeleton3D", true, false) as Skeleton3D
	var library := load(DIRECTORY + "archer/dg_animations.res") as AnimationLibrary
	var requested := OS.get_cmdline_user_args()
	for unit: String in UNITS:
		if not requested.is_empty() and not requested.has(unit):
			continue
		var dir := DIRECTORY + unit + "/"
		var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + unit + ".json"))
		var model := (load(dir + str(meta.model)) as PackedScene).instantiate()
		var result := _retarget(library, source_rig, model, meta)
		model.free()
		if result == null or ResourceSaver.save(result, dir + "dg_common.res", ResourceSaver.FLAG_COMPRESS) != OK:
			printerr("Could not build dg-公共 for ", unit)
			source.free()
			quit(1)
			return
		print(unit, "  dg-公共  ", result.get_animation_list().size())
	source.free()
	quit()

func _retarget(source: AnimationLibrary, from: Skeleton3D, model: Node, meta: Dictionary, common_only := true) -> AnimationLibrary:
	var rig := model.find_child("Skeleton3D", true, false) as Skeleton3D
	var player := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var path := str(player.get_node(player.root_node).get_path_to(rig))
	var corrections: Dictionary[StringName, Quaternion] = {}
	for i in from.get_bone_count():
		var bone := from.get_bone_name(i)
		var target := rig.find_bone(bone)
		if target < 0:
			push_error("Missing target bone " + bone)
			return null
		var s := from.get_bone_global_rest(i).basis.orthonormalized()
		var d := rig.get_bone_global_rest(target).basis.orthonormalized()
		# Both rigs point bone +Y down the limb. Retain the target's bind roll.
		corrections[bone] = (s.get_rotation_quaternion().inverse() * Quaternion(d.y, s.y) * d.get_rotation_quaternion()).normalized()
	var src_hips := from.get_bone_global_rest(from.find_bone("Hips")).origin
	var dst_hips := rig.get_bone_global_rest(rig.find_bone("Hips")).origin
	var result := AnimationLibrary.new()
	var catalog := []
	for item: Dictionary in source.get_meta("actions"):
		if common_only and item.group != "公共":
			continue
		var clip := source.get_animation(item.name).duplicate() as Animation
		for track in clip.get_track_count():
			var bone := clip.track_get_path(track).get_concatenated_subnames()
			var parent := rig.get_bone_parent(rig.find_bone(bone))
			var parent_inverse := Quaternion.IDENTITY if parent < 0 else corrections[rig.get_bone_name(parent)].inverse()
			clip.track_set_path(track, NodePath(path + ":" + bone))
			for key in clip.track_get_key_count(track):
				match clip.track_get_type(track):
					Animation.TYPE_ROTATION_3D:
						var q: Quaternion = clip.track_get_key_value(track, key)
						clip.track_set_key_value(track, key, (parent_inverse * q * corrections[bone]).normalized())
					Animation.TYPE_POSITION_3D:
						if bone != &"Hips":
							return null
						var p: Vector3 = clip.track_get_key_value(track, key)
						clip.track_set_key_value(track, key, dst_hips + (p - src_hips) * (dst_hips.y / src_hips.y))
					_:
						return null
		# Restore the mounts and the matching finger curl after a dropped pose.
		var equipped: Array = meta.props.keys()
		equipped.erase("Bolt")
		var pose := player.get_animation(&"idle")
		if meta.props.has("sheathed_sword"):
			var drawn := String(item.name).begins_with("dg-attack-") or String(item.name).contains("tense")
			equipped.erase("sheathed_sword" if drawn else "sword")
			if drawn:
				pose = player.get_animation(&"attack")
		for t in (pose.get_track_count() if common_only else 0):
			var native_path := pose.track_get_path(t)
			if pose.track_get_type(t) != Animation.TYPE_BLEND_SHAPE and not str(native_path).ends_with("Anchor"):
				continue
			var track := clip.add_track(pose.track_get_type(t))
			clip.track_set_path(track, native_path)
			clip.track_insert_key(track, 0.0, pose.track_get_key_value(t, 0))
		var info := item.duplicate(true)
		if item.has("missing_props"):
			if "近战武器" in item.missing_props and not meta.props.has("crossbow"):
				info.erase("missing_props")
			else:
				equipped = ["Quiver"] if meta.props.has("Quiver") else []
		if common_only:
			info.props = equipped
		catalog.append(info)
		if result.add_animation(item.name, clip) != OK:
			return null
	result.set_meta("actions", catalog)
	return result if not catalog.is_empty() else null
