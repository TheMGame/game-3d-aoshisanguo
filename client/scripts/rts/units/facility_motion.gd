extends RefCounted
## Build a few farm-specific clips once for the worker skeleton. IK is baked
## into animation tracks so locomotion, tool contacts and pausing share a clock.
const RIG := "Armature/Skeleton3D:"
const MORTAR := Vector3(-0.025, 0.0, 0.44)
const VAT := Vector3(0.0, 0.0, 0.465)
const KEYS := 36
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const FIELD_TIME := 36 * STEP
const POUND_TIME := 48 * STEP
const BREW_TIME := 48 * STEP
const FEED_TIMES := [20, 4, 4, 6, 8, 8, 8, 10, 4, 4]
const FEED_TIME := 76 * STEP
static var _library: AnimationLibrary


static func prepare_library(model: CharacterModel) -> void:
	if _library == null:
		_library = AnimationLibrary.new()
		_library.add_animation("pound", _work_clip(model, true))
		_library.add_animation("stir", _work_clip(model, false))
		for side in [5, 7]:
			_library.add_animation("feed%d" % side, _feed_clip(model, side))


static func prepare(model: CharacterModel) -> void:
	if model.anim.has_animation_library("craft"):
		return
	prepare_library(model)
	model.anim.add_animation_library("craft", _library)
	for side in [5, 7]:
		model.meta.actions.append({"name": "craft/feed%d" % side, "props": ["HatBack", "SeedBasket", "Seeds"]})
	model.meta.actions.append({"name": "craft/pound", "props": ["Hat"]})
	model.meta.actions.append({"name": "craft/stir", "props": ["HatBack"]})


static func _feed_clip(model: CharacterModel, side: int) -> Animation:
	var clip := model.anim.get_animation("sow").duplicate() as Animation
	# Keep the basket scoop and hand release. The source scatters seeds on
	# the ground. Here the handful lands on the raised rim of the near stall.
	var track := clip.find_track("Armature/SeedsMount", Animation.TYPE_POSITION_3D)
	var release := clip.length * 0.694
	var start := clip.position_track_interpolate(track, release)
	var landing := Vector3(-0.06, 0.30, 1.50 if side == 7 else 0.74)
	for i in range(clip.track_get_key_count(track) - 1, -1, -1):
		if clip.track_get_key_time(track, i) >= release:
			clip.track_remove_key(track, i)
	for i in 11:
		var t := float(i) / 10
		var point := start.lerp(landing, t) + Vector3.UP * (1.42 * t * (1 - t))
		clip.position_track_insert_key(track, release + clip.length * 0.228 * t, point)
	clip.position_track_insert_key(track, clip.length, landing)
	# Worker groups 43 and 44 hold the initial pose for 20 updates. Map
	# the ten intervals to the existing joint and grain keys together.
	for i in clip.get_track_count():
		var times := PackedFloat32Array()
		for key in clip.track_get_key_count(i):
			var sample := clampf(clip.track_get_key_time(i, key) / clip.length * 10.0, 0, 10)
			var frame := mini(9, floori(sample))
			var step := float(FEED_TIMES[frame]) * (sample - frame)
			for n in frame:
				step += FEED_TIMES[n]
			times.append(step / 76.0 * clip.length)
		# Remapped times can overtake the next key. Move all keys clear first.
		for key in range(times.size() - 1, -1, -1):
			clip.track_set_key_time(i, key, clip.length * 2 + key)
		for key in times.size():
			clip.track_set_key_time(i, key, times[key])
	return clip


static func _work_clip(model: CharacterModel, pounding: bool) -> Animation:
	var source := model.anim.get_animation("kneel_hammer" if pounding else "sow")
	var clip := source.duplicate() as Animation
	var skel := model.skeleton
	var tool := "Pestle" if pounding else "Paddle"
	var pos_track := clip.add_track(Animation.TYPE_POSITION_3D)
	var rot_track := clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(pos_track, NodePath(tool))
	clip.track_set_path(rot_track, NodePath(tool))
	var joints := {}
	for arm in ["Right", "Left"]:
		for bone in ["Arm", "ForeArm", "Hand"]:
			var path := NodePath(RIG + arm + bone)
			var index := clip.find_track(path, Animation.TYPE_ROTATION_3D)
			if index >= 0:
				while clip.track_get_key_count(index) > 0:
					clip.track_remove_key(index, clip.track_get_key_count(index) - 1)
			else:
				index = clip.add_track(Animation.TYPE_ROTATION_3D)
				clip.track_set_path(index, path)
			joints[arm + bone] = index
	for key in KEYS + 1:
		var phase := float(key) / KEYS
		var time := phase * source.length
		var angle := TAU * phase
		var foot: Vector3
		var axis: Vector3
		if pounding:
			# Hands rise on the torso's upstroke. Both stay on the shaft as
			# its weighted tip drops vertically into the centre of the mortar.
			var lift := smoothstep(0.01, 0.32, phase) * (1.0 - smoothstep(0.39, 0.65, phase))
			foot = MORTAR + Vector3(0, 0.212 + 0.349 * lift, -0.076 * lift)
			axis = Vector3(0, 1, -0.245 * lift).normalized()
		else:
			foot = VAT + Vector3(0.092 * cos(angle), 0.47 + 0.026 * sin(angle * 2), 0.068 * sin(angle))
			axis = Vector3(-0.09 * cos(angle), 1.0, -0.218 - 0.062 * sin(angle)).normalized()
		clip.position_track_insert_key(pos_track, time, foot)
		clip.rotation_track_insert_key(rot_track, time, Quaternion(Vector3.UP, axis))
		for side in [-1, 1]:
			var grip := (0.39 if side == -1 else 0.238) if pounding else (0.776 if side == -1 else 0.63)
			var contact := foot + axis * grip
			var wrist := contact + Vector3(side * 0.058, -0.008, -0.095)
			_arm(clip, joints, skel, source, time, side, wrist, contact)
	return clip


static func _pose(skel: Skeleton3D, clip: Animation, name: String, time: float) -> Transform3D:
	var transform := skel.get_bone_rest(skel.find_bone(name))
	var track := clip.find_track(NodePath(RIG + name), Animation.TYPE_ROTATION_3D)
	if track >= 0:
		transform.basis = Basis(clip.rotation_track_interpolate(track, time))
	if name == "Hips":
		transform.origin = clip.position_track_interpolate(clip.find_track(NodePath(RIG + name), Animation.TYPE_POSITION_3D), time)
	return transform


static func _arm(clip: Animation, joints: Dictionary, skel: Skeleton3D, source: Animation, time: float, side: int, wrist: Vector3, contact: Vector3) -> void:
	var hand := "Left" if side > 0 else "Right"
	var shoulder := Transform3D.IDENTITY
	for bone in ["WorkerRoot", "Hips", "Spine", "Spine1", "Spine2", hand + "Shoulder"]:
		shoulder *= _pose(skel, source, bone, time)
	var upper := shoulder * _pose(skel, source, hand + "Arm", time)
	var fore := upper * _pose(skel, source, hand + "ForeArm", time)
	var palm := fore * _pose(skel, source, hand + "Hand", time)
	var a := upper.origin.distance_to(fore.origin)
	var b := fore.origin.distance_to(palm.origin)
	var reach := wrist - upper.origin
	var d := clampf(reach.length(), absf(a - b) + 0.001, a + b - 0.001)
	var direction := reach.normalized()
	var h := (a * a - b * b + d * d) / (2.0 * d)
	var outside := Vector3(side * 0.89, -0.84, -0.18)
	var elbow := upper.origin + direction * h + outside.slide(direction).normalized() * sqrt(maxf(0, a * a - h * h))
	var arm_basis := Basis(Quaternion(upper.origin.direction_to(fore.origin), upper.origin.direction_to(elbow))) * upper.basis
	var fore_basis := Basis(Quaternion(fore.origin.direction_to(palm.origin), elbow.direction_to(wrist))) * fore.basis
	var knuckle := palm * _pose(skel, source, hand + "HandMiddle1", time)
	var curl := knuckle * _pose(skel, source, hand + "HandMiddle2", time)
	var grip := elbow + elbow.direction_to(wrist) * b
	var hand_basis := Basis(Quaternion(palm.origin.direction_to(curl.origin), grip.direction_to(contact))) * palm.basis
	clip.rotation_track_insert_key(joints[hand + "Arm"], time, (shoulder.basis.inverse() * arm_basis).get_rotation_quaternion())
	clip.rotation_track_insert_key(joints[hand + "ForeArm"], time, (arm_basis.inverse() * fore_basis).get_rotation_quaternion())
	clip.rotation_track_insert_key(joints[hand + "Hand"], time, (fore_basis.inverse() * hand_basis).get_rotation_quaternion())
