extends RefCounted
## Procedural two-hand carry on top of the farmer's loaded gait. All targets
## are in the rig's local metres (+Z forward); the animation drives the legs.
const Head := preload("res://assets/environment/landmarks/buddha_head.glb")
const BEND := 0.48
const RISE := 0.58
const REACH := 0.61
const STONE := 0.415
const FLOOR := Vector3(0, 0.008, REACH)
const RECOVER := 0.37
var rising := 0.0
var recover := 0.0
var _offer := 0.0
var _stow := 0.0
var _yaw := 0.0
var amount := 0
var _stones: Array[Node3D] = []
var _mode := "carry"
var _bend := 0.0
var _source := Vector3.ZERO
var _previous := {}
static var _crouch := {}


func attach(worker, total: int) -> void:
	amount = total
	while _stones.size() < total:
		var stone := Head.instantiate() as Node3D
		stone.name = "StoneHead" if _stones.is_empty() else "SpareHead%d" % _stones.size()
		worker._model.skeleton.add_child(stone)
		_stones.append(stone)
	while _stones.size() > total:
		_stones.pop_back().free()


func release(worker) -> void:
	var model: CharacterModel = worker._model
	if is_instance_valid(model.skeleton) and worker.kind == "worker":
		before_advance(model.skeleton)
		if model.props.has("CarryBasket"):
			model.props.CarryBasket.hide()
			model.props.CarryStraps.hide()
			if model.current_action == "idle":
				model.props.HatBack.show()
	for stone in _stones:
		if is_instance_valid(stone):
			stone.free()
	_stones.clear()


func contact(worker, node: Node3D) -> void:
	_source = worker._model.skeleton.to_local(node.global_position)
	_yaw = angle_difference(worker._model.skeleton.global_rotation.y, node.global_rotation.y)


func lift(worker, node: Node3D) -> void:
	contact(worker, node)
	_mode = "reach"
	recover = 0.0
	_offer = 0.0
	_stow = 0.0
	rising = RISE + BEND
	worker.play("idle")


func offer(distance: float) -> void:
	_offer = 1.0 - smoothstep(0.05, 1.1, distance)


func stow(distance: float) -> void:
	_stow = 1.0 - smoothstep(0.0, 1.25, distance)


func handover(worker, remaining: int) -> void:
	attach(worker, remaining)
	_mode = "release"
	recover = RECOVER
	_offer = 1.0


func finished() -> bool:
	return _mode == "release" and recover <= 0.0


func cancel_action() -> void:
	if rising <= 0.0 and recover <= 0.0:
		_mode = "carry"
		_bend = 0.0
		_offer = 0.0
		_stow = 0.0


func before_advance(rig: Skeleton3D) -> void:
	# Restore the unaltered clip before the mixer evaluates its next sample.
	for i: int in _previous:
		rig.set_bone_pose(i, _previous[i])
	_previous.clear()


func _save(rig: Skeleton3D, i: int) -> void:
	if not _previous.has(i):
		_previous[i] = rig.get_bone_pose(i)


func _kneel(model: CharacterModel) -> void:
	var rig := model.skeleton
	if _crouch.is_empty():
		var clip := model.anim.get_animation("kneel_hammer")
		for track in clip.get_track_count():
			var path := clip.track_get_path(track)
			if path.get_subname_count() != 1:
				continue
			var bone := rig.find_bone(path.get_subname(0))
			if bone < 0:
				continue
			var pose: Transform3D = _crouch.get(bone, rig.get_bone_rest(bone))
			match clip.track_get_type(track):
				Animation.TYPE_POSITION_3D:
					pose.origin = clip.position_track_interpolate(track, 0.0)
				Animation.TYPE_ROTATION_3D:
					pose.basis = Basis(clip.rotation_track_interpolate(track, 0.0))
				_:
					continue
			_crouch[bone] = pose
	for i: int in _crouch:
		_save(rig, i)
		rig.set_bone_pose(i, rig.get_bone_pose(i).interpolate_with(_crouch[i], _bend))


func _lean(rig: Skeleton3D, angle: float) -> void:
	var spine := rig.find_bone("Spine")
	_save(rig, spine)
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(spine)).basis
	var lean := Quaternion((parent.inverse() * Vector3.RIGHT).normalized(), angle)
	rig.set_bone_pose_rotation(spine, lean * rig.get_bone_pose_rotation(spine))


func _aim(rig: Skeleton3D, bone: int, tip: int, target: Vector3, weight: float) -> void:
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone))
	var origin := rig.get_bone_global_pose(bone).origin
	var current := origin.direction_to(rig.get_bone_global_pose(tip).origin)
	var turn := Quaternion(current, origin.direction_to(target))
	var desired := parent.basis.inverse() * Basis(turn) * rig.get_bone_global_pose(bone).basis
	_save(rig, bone)
	rig.set_bone_pose_rotation(bone, rig.get_bone_pose_rotation(bone).slerp(desired.get_rotation_quaternion(), weight))


func _arm(rig: Skeleton3D, side: String, sign_x: float, stone: Vector3, weight: float) -> void:
	var upper := rig.find_bone(side + "Arm")
	var lower := rig.find_bone(side + "ForeArm")
	var palm := rig.find_bone(side + "Hand")
	var shoulder := rig.get_bone_global_pose(upper).origin
	var wrist := stone + Vector3(sign_x * 0.17, 0.122 + 0.145 * _bend, -0.083)
	var len_a := rig.get_bone_pose_position(lower).length()
	var len_b := rig.get_bone_pose_position(palm).length()
	var distance := clampf(shoulder.distance_to(wrist), absf(len_a - len_b) + 0.001, len_a + len_b - 0.002)
	var direction := shoulder.direction_to(wrist)
	var projected := (len_a * len_a - len_b * len_b + distance * distance) / (2.0 * distance)
	var pole := Vector3(0.64 * sign_x, -1.0, -0.45).slide(direction).normalized()
	var elbow := shoulder + direction * projected + pole * sqrt(maxf(0.0, len_a * len_a - projected * projected))
	_aim(rig, upper, lower, elbow, weight)
	_aim(rig, lower, palm, shoulder + direction * distance, weight)
	# Thumb up, fingers folding around the lower sides of the stone.
	var along := rig.get_bone_rest(rig.find_bone(side + "HandMiddle1")).origin.normalized()
	var across := rig.get_bone_rest(rig.find_bone(side + "HandIndex1")).origin.slide(along).normalized()
	var finger := Vector3(-0.31 * sign_x, -0.20, 1.0).normalized()
	var thumb := Vector3.UP.slide(finger).normalized()
	var orientation := Basis(finger, thumb, finger.cross(thumb)) * Basis(along, across, along.cross(across)).transposed()
	var local := rig.get_bone_global_pose(lower).basis.inverse() * orientation
	_save(rig, palm)
	rig.set_bone_pose_rotation(palm, rig.get_bone_pose_rotation(palm).slerp(local.get_rotation_quaternion(), weight))


func animate(model: CharacterModel, delta: float) -> void:
	var rig := model.skeleton
	if rising > 0:
		rising = maxf(0.0, rising - delta)
		if rising > RISE:
			_mode = "reach"
			_bend = smoothstep(0, BEND, BEND + RISE - rising)
		else:
			_mode = "lift" if rising > 0 else "carry"
			_bend = smoothstep(0, RISE, rising)
	if recover > 0.0:
		recover = maxf(0.0, recover - delta)
		_offer = smoothstep(0, RECOVER, recover)
		if recover == 0.0 and amount > 0:
			_mode = "carry"
	# Move a spare round the worker's left shoulder before the next bend,
	# reversing the same path when taking one out after a handover.
	var transfer := _offer if _mode == "release" and amount > 0 else _stow
	var reserve := amount if transfer > 0.01 else amount - 1
	model.props.CarryBasket.visible = reserve > 0
	model.props.CarryStraps.visible = reserve > 0
	model.props.HatBack.visible = reserve <= 0
	if _bend > 0.0:
		_kneel(model)
		_lean(rig, _bend * 0.27)
	elif _offer > 0.0:
		_lean(rig, _offer * 0.14)
	var spine := rig.get_bone_global_pose(rig.find_bone("Spine2"))
	var chest := spine.origin
	var basket := Transform3D(spine.basis, spine * Vector3(0, -0.36, -0.28))
	if reserve > 0:
		# The back socket is at the spine in idle and has its own walk track.
		# Use one mount for the basket and all of its contents in either clip.
		var socket := rig.find_bone("BackLoadSocket")
		_save(rig, socket)
		rig.set_bone_global_pose(socket, basket)
	var cradle := chest + Vector3(0, -0.295 + 0.19 * _offer, 0.347 + 0.072 * _offer)
	var resting := _source if _mode in ["lift", "reach"] and not _source.is_zero_approx() else FLOOR
	var point := cradle.lerp(resting, _bend)
	point.z += sin(_bend * PI) * 0.022
	var weight := smoothstep(0.0, 0.87, _bend) if _mode == "reach" else 1.0
	if _mode == "release" and amount == 0:
		weight = _offer
	var other_hand := point
	if transfer > 0.0:
		point = point.lerp(_slot(basket, amount - 1, amount), transfer)
		point += Vector3(0.355, 0.39, 0) * sin(transfer * PI)
	_arm(rig, "Left", 1.0, point, weight)
	_arm(rig, "Right", -1.0, other_hand, weight * (1.0 - smoothstep(0, 0.46, transfer)))
	for i in amount:
		var held := i == amount - 1 and _mode != "reach"
		var stone := _stones[i]
		if _mode == "reach" and i == amount - 1:
			stone.position = _source
			stone.scale = Vector3.ONE * STONE
			stone.rotation = Vector3(0, _yaw, 0)
		elif held:
			stone.position = point
			stone.scale = Vector3.ONE * lerpf(STONE, 0.225, transfer)
			stone.rotation = Vector3(lerpf(0.12 * (1.0 - _bend), -0.18, transfer), _yaw * _bend, 0)
		else:
			stone.transform = Transform3D(basket.basis.rotated(Vector3.RIGHT, -0.18), _slot(basket, i, reserve))
			stone.scale = Vector3.ONE * 0.225


func _slot(basket: Transform3D, i: int, reserve: int) -> Vector3:
	return basket * Vector3(0.095 * (i * 2 - reserve + 1), 0.28, 0)
