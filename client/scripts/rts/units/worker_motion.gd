extends RefCounted
## Sprite 2000 in the supplied material. Times are gameplay updates.
## Both states of woodcutting reuse directions 35..42. Only the progress
## counter changes on felling. The axe keeps moving through that transition.
const STEP := preload("res://scripts/rts/map/harvest_step.gd").STEP_SECONDS
const WALK := 24
const CARRY := 32
const HAMMER := 27
const AXE := 32
const CONTACT := 18
const AXE_TIMES := [0, 3, 6, 9, 15, 18, 26, 29, 32]
# Map the contact and held poses of the 3D two-handed clip to those eight
# frames. Interpolate the skeleton through the arc instead of holding a mesh.
const AXE_PHASE := [0.01, 0.115, 0.24, 0.35, 0.456, 0.71, 0.773, 0.86, 1.01]
const BLADE := Vector3(0, 0.66, -0.128)
static var _swing: Animation


static func install(model: CharacterModel) -> void:
	var bank := model.anim.get_animation_library(&"")
	if bank == null or not bank.has_animation("chop_tree_2") or not model.props.has("Axe"):
		return
	if _swing == null:
		_swing = _bake_swing(bank.get_animation("chop_tree_2"))
	# The character loader creates a private combined library for this rig.
	bank.remove_animation("chop_tree_2")
	bank.add_animation("chop_tree_2", _swing)
	# Lengthen the haft beyond the two grips.
	model.props.Axe.scale.y *= 1.36


static func _bake_swing(clip: Animation) -> Animation:
	var swing := Animation.new()
	swing.length = AXE * STEP
	swing.loop_mode = Animation.LOOP_LINEAR
	for i in clip.get_track_count():
		var type := clip.track_get_type(i)
		if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			continue
		var track := swing.add_track(type)
		var path := clip.track_get_path(i)
		swing.track_set_path(track, path)
		var spine := path.get_subname_count() > 0 and path.get_subname(0) == &"Spine"
		for stage in AXE_TIMES.size() - 1:
			var start: int = AXE_TIMES[stage]
			var span: int = AXE_TIMES[stage + 1] - start
			for n in span:
				var tick := start + n
				var phase := lerpf(AXE_PHASE[stage], AXE_PHASE[stage + 1], float(n) / span)
				var at := fposmod(phase, 1.0) * clip.length
				match type:
					Animation.TYPE_POSITION_3D:
						swing.position_track_insert_key(track, tick * STEP, clip.position_track_interpolate(i, at))
					Animation.TYPE_SCALE_3D:
						swing.scale_track_insert_key(track, tick * STEP, clip.scale_track_interpolate(i, at))
					Animation.TYPE_ROTATION_3D:
						var rotation := clip.rotation_track_interpolate(i, at)
						if spine:
							# Lean over the stump at the bottom of the stroke, feet planted.
							var lean := smoothstep(14, 18, tick) * (1.0 - smoothstep(25, 32, tick))
							rotation = Quaternion(Vector3.RIGHT, 0.185 * lean) * rotation
						swing.rotation_track_insert_key(track, tick * STEP, rotation)
	return swing


static func tool_position(model: CharacterModel, wood: bool) -> Vector3:
	var rig := model.skeleton
	var socket := rig.get_bone_global_pose(rig.find_bone("RightToolSocket"))
	var prop: Node3D = model.props.Axe if wood else model.props.Shovel
	return rig.to_global(socket * prop.transform * (BLADE if wood else Vector3(0, 1.09, 0)))
