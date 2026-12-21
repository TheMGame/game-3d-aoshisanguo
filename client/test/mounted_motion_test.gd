extends SceneTree
## godot --headless --path client --fixed-fps 30 --script res://test/mounted_motion_test.gd

# The saddle mesh already uses the name Saddle, so Godot suffixes the joint.
const SADDLE := &"Saddle_2"
const CYCLE := 28
const UNITS := {
	"axeman": 16, "gold_spearman": 11, "crossbowman": 10, "defender": 18, "mystic": 22,
	"warrior": 20, "strategist": 17, "swordsman": 10, "spearman": 9, "archer": 10,
}
const GRIPS := {
	# Prop, handle midpoint in mesh space, hand, grip midpoint in bone space.
	"axeman": [
		["axe_1", Vector3(0, 0.154, -0.008), "RightHand", Vector3(-0.036, 0.046, -0.009)],
		["axe_2", Vector3(0, 0.154, -0.005), "LeftHand", Vector3(0.036, 0.046, -0.009)],
	],
	"gold_spearman": [
		["spear", Vector3(0, 0.205, 0), "RightHand", Vector3(-0.032, 0.056, -0.009)],
		["shield", Vector3(0, 0.50, -0.091), "LeftHand", Vector3(0.023, 0.056, -0.009)],
	],
	"crossbowman": [["crossbow", Vector3(-0.036, 0.185, 0.018), "RightHand", Vector3(-0.024, 0.053, 0)]],
	"defender": [["guandao", Vector3(0, 0, 0.007), "RightHand", Vector3(-0.032, 0.056, 0)]],
	"warrior": [["spear", Vector3(0, 0, -0.001), "RightHand", Vector3(-0.032, 0.056, 0)]],
	"mystic": [["staff", Vector3(-0.0009, 0, -0.0008), "LeftHand", Vector3(0.032, 0.056, 0)]],
}
var actor: CharacterModel
var failures := 0
var rides := 0
var start_hips: Vector3


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		if failures <= 20:
			push_error(message)


func bone(name: String) -> Transform3D:
	var rig := actor.skeleton
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(name))


func check_grips(id: String, action: String, tick: int, label: String) -> void:
	for side in ["Left", "Right"]:
		var hand := bone(side + "Hand")
		var forearm := hand.origin - bone(side + "LowerArm").origin
		check(hand.basis.y.angle_to(forearm) < deg_to_rad(36), label + " " + side + " wrist")
	if action == "death" and tick > 12:
		return
	for grip: Array in GRIPS[id]:
		var prop: Node3D = actor.props[grip[0]]
		var distance := prop.to_global(grip[1]).distance_to(bone(grip[2]) * grip[3])
		check(distance < 0.003, "%s %s grip error %.4f" % [label, grip[0], distance])
	if id == "crossbowman" and action.ends_with("attack"):
		var stock: Node3D = actor.props.crossbow
		var bolt: Node3D = actor.props.Bolt
		var release := 27 if action == "mounted_attack" else 15
		check((bolt.scale.x > 0.6) == (tick < release), label + " bolt release")
		var support := bone("LeftHand") * Vector3(0.025, 0.053, 0)
		check(stock.to_global(Vector3(0.010, 0.387, 0.021)).distance_to(support) < 0.003, label + " fore-end")
		if tick == release - 1:
			check(-bolt.global_basis.x.normalized().z > 0.995, label + " bolt aim")
	if id in ["defender", "warrior"] and action == "attack":
		var shaft: Node3D = actor.props[GRIPS[id][0][0]]
		var front := shaft.to_local(bone("LeftHand") * Vector3(0.032, 0.056, 0))
		check(front.y > 0.16 and Vector2(front.x, front.z).length() < 0.02, label + " guide hand")
	if id == "defender" and action.ends_with("blade_raise"):
		var blade: Node3D = actor.props.guandao
		var left := bone("LeftHand") * Vector3(0.032, 0.056, 0)
		var shaft := blade.global_basis.y.normalized()
		var head := bone("Head").origin
		if action == "mounted_blade_raise":
			var guide := blade.to_local(left)
			check(guide.y > 0.65 and Vector2(guide.x, guide.z).length() < 0.02, label + " wide grip")
			check(absf(shaft.y) < 0.1, label + " horizontal blade")
			if tick >= 12:
				check(minf(left.y, blade.global_position.y) > head.y + 0.22, label + " helmet clearance")
		elif tick >= 12:
			check(left.y < bone("Hips").origin.y + 0.20, label + " hand at belt")
			check(shaft.x > 0.20 and shaft.y > 0.85, label + " blade tilts inwards")
			check(blade.global_position.y > head.y + 0.13, label + " arm raised")


func horse_pose(rig: Skeleton3D, joint: int) -> Transform3D:
	return rig.get_bone_global_pose(joint) * rig.get_bone_global_rest(joint).affine_inverse()


func check_warhorse() -> void:
	var body := actor.horse.find_child("Horse", true, false) as MeshInstance3D
	var rig := body.get_node(body.skeleton) as Skeleton3D
	var arrays := body.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var soles := {}
	var belly := 0
	var hock := 0
	var weakest := 1.0
	for i in points.size():
		var p := points[i]
		# Sample the rigid parts of the four soles and the underside of the barrel.
		if p.y < 0.03 and weights[4 * i] > 0.999:
			var joint := rig.find_bone(body.skin.get_bind_name(joints[4 * i]))
			if not soles.has(joint):
				soles[joint] = []
			soles[joint].append(p)
		elif absf(p.x) < 0.16 and p.y < 0.74 and p.y > 0.53 and p.z > -0.20 and p.z < 0.075:
			belly += 1
			var bind := body.skin.get_bind_name(joints[4 * i])
			weakest = minf(weakest, weights[4 * i] if bind == SADDLE else 0.0)
		elif p.x > 0.08 and p.y > 0.33 and p.y < 0.54 and p.z < -0.755:
			# The left hock passes very close to the tail in the bind pose.
			hock += 1
			for k in range(4 * i, 4 * i + 4):
				check(weights[k] == 0.0 or body.skin.get_bind_name(joints[k]) != &"Tail", "Tail pulls left hock")
	check(hock > 0, "Missing left hock sample")
	check(belly > 0 and weakest > 0.95, "Legs pulling the belly, minimum saddle weight %.3f" % weakest)
	check(soles.size() == 4, "Expected four hoof soles")
	check_hoof_contacts(rig, soles)


func check_hoof_contacts(rig: Skeleton3D, soles: Dictionary) -> void:
	var player := actor.horse.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in ["stand", "march"]:
		player.play(clip, 0)
		check(absf(player.current_animation_length * 30 - CYCLE) < 0.01, clip + " horse cycle")
		var clearance := 0.0
		var contact := {}
		for tick in CYCLE:
			player.seek(tick / 30.0, true)
			var lowest := INF
			for joint: int in soles:
				var pose := horse_pose(rig, joint)
				var height := INF
				for point: Vector3 in soles[joint]:
					height = minf(height, (pose * point).y)
				if clip == "stand":
					check(height < 0.035 and pose.origin.length() < 0.01, "Standing hoof moved")
				elif height < 0.035:
					# One bit per tick, including contacts spanning the loop boundary.
					contact[joint] = contact.get(joint, 0) | (1 << tick)
				lowest = minf(lowest, height)
			clearance = maxf(clearance, lowest)
		if clip == "march":
			check(clearance > 0.045, "Gallop has no suspension phase")
			for joint: int in soles:
				var mask: int = contact.get(joint, 0)
				check(mask != 0 and contact.values().count(mask) == 1, "Missing or identical hoof contact patterns")


func check_seat(action: String, tick: int, label: String) -> void:
	var horse_player := actor.horse.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var march := action == "mounted_walk"
	check(horse_player.assigned_animation == ("march" if march else "stand"), label + " horse action")
	var expected := fmod(tick / 30.0, horse_player.current_animation_length)
	var error := absf(horse_player.current_animation_position - expected)
	check(minf(error, absf(error - horse_player.current_animation_length)) < 0.001, label + " horse clock")
	var rig := actor.horse.find_child("Skeleton3D", true, false) as Skeleton3D
	var to_saddle := (rig.global_transform * horse_pose(rig, rig.find_bone(SADDLE))).affine_inverse()
	var hips := to_saddle * bone("Hips").origin
	if tick == 0:
		start_hips = hips
	if march:
		check(hips.distance_to(start_hips) < 0.035, label + " rider sliding in saddle")
	check(hips.y > 1.31 and hips.y < 1.44 and absf(hips.z + 0.11) < 0.12, label + " saddle")
	var left := to_saddle * bone("LeftFoot").origin
	var right := to_saddle * bone("RightFoot").origin
	check(left.x > 0.30 and right.x < -0.30, label + " leg spread")


func check_actor(id: String) -> void:
	actor = CharacterModel.new()
	root.add_child(actor)
	if not actor.setup("res://assets/characters/" + id):
		check(false, id + " failed to load")
		return
	await process_frame
	check(actor.horse == null, id + " dismounted unit loads horse")
	var count := 0
	for info: Dictionary in actor.meta.actions:
		var action: String = info.name
		if info.has("group"):
			continue
		count += 1
		var mounted := action.begins_with("mounted_")
		actor.anim.stop()
		actor.play(action)
		actor.anim.advance(0)
		actor.anim.pause()
		check(actor.anim.assigned_animation == action, id + " missing " + action)
		check(absf(actor.anim.current_animation_length - info.duration) < 0.003, id + " length " + action)
		check((actor.horse != null and actor.horse.visible) == mounted, id + " mount state " + action)
		if mounted:
			rides += 1
			check(not info.has("missing_props"), id + " missing tack")
		elif not GRIPS.has(id):
			continue
		var strike := id in ["warrior", "defender"] and action in ["attack", "mounted_attack"]
		var sweep := AABB()
		for t in range(roundi(info.duration * 30) + 1):
			actor.anim.seek(t / 30.0, true)
			await process_frame
			var label := "%s %s %d" % [id, action, t]
			if mounted and actor.horse != null:
				check_seat(action, t, label)
			if GRIPS.has(id):
				check_grips(id, action, t, label)
			if strike:
				var tip := Vector3(0, 1.692, 0) if id == "warrior" else Vector3(-0.008, 1.679, 0.141)
				var weapon: Node3D = actor.props[GRIPS[id][0][0]]
				var point := weapon.to_global(tip)
				sweep = AABB(point, Vector3.ZERO) if t == 0 else sweep.expand(point)
		if strike:
			print("%s %s tip range %s" % [id, action, sweep])
			if id == "warrior":
				check(sweep.size.z > 1.6 and sweep.size.y > 1.0, action + " spear windup and thrust")
			else:
				check(sweep.size.y > 2.5 and sweep.position.y < 0.4, action + " overhead cut")
	check(count == UNITS[id], id + " native clips")
	if id == "axeman" and actor.horse != null:
		check_warhorse()
	print("%s %d clips, cumulative failures %d" % [id, count, failures])
	actor.free()


func _run() -> void:
	for id in UNITS:
		await check_actor(id)
	check(rides == 37, "Mounted clip count")
	print("Mounted motion: %d mounted clips, %d failures" % [rides, failures])
	quit(int(failures > 0))
