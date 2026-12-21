extends SceneTree
## godot --headless --path client --script res://test/strategist_motion_test.gd

const HANDLE := Vector3(0.0005, 0.8, 0.002)
const PALM := Vector3(-0.017, 0.04981, -0.01096)
var actor := CharacterModel.new()
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func bone(name: String) -> Transform3D:
	var rig := actor.skeleton
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(name))


func sample(tick: int) -> void:
	actor.anim.seek(tick / 30.0, true)
	await process_frame


func start(action: String) -> void:
	actor.anim.stop()
	actor.play(action)
	actor.anim.advance(0.2)
	actor.anim.pause()


func _run() -> void:
	root.add_child(actor)
	if not actor.setup("res://assets/characters/strategist"):
		quit(1)
		return
	await process_frame
	var native := 0
	var common := 0
	for info: Dictionary in actor.meta.actions:
		var action: String = info.name
		check(actor.anim.has_animation(action), "Missing clip " + action)
		check(absf(actor.anim.get_animation(action).length - info.duration) < 0.003, "Timing " + action)
		check(not ("sword" in info.props and "sheathed_sword" in info.props), "Duplicate sword " + action)
		if info.has("group"):
			common += 1
			continue
		native += 1
		start(action)
		var resting := action.begins_with("idle") or action in ["walk", "mounted_idle", "mounted_walk"]
		check(actor.props.sword.visible != resting and actor.props.sheathed_sword.visible == resting
				and actor.props.scabbard.visible, "Equipment " + action)
	check(native == 17 and common == 166, "Native and common clip counts")
	start("idle_alt23")
	await sample(0)
	var relaxed := bone("RightHand").origin
	for tick in [54, 70]:
		await sample(tick)
		var raised := bone("RightHand").origin
		check(raised.y > relaxed.y + 0.35 and absf(raised.x) < 0.10, "Cuff crosses chest at %d" % tick)
		await sample(tick + 8)
		check(bone("RightHand").origin.distance_to(relaxed) < 0.025, "Cuff returns to rest")
	for action in ["attack", "mounted_attack", "sword_raise", "mounted_sword_raise", "hit", "death"]:
		start(action)
		var previous := Vector3.ZERO
		for t in range(roundi(actor.anim.current_animation_length * 30) + 1):
			await sample(t)
			var hand := bone("RightHand")
			var sword: Transform3D = actor.props.sword.global_transform
			var chape: Vector3 = actor.props.scabbard.global_transform * Vector3(0, -0.72, 0)
			check(chape.y > 0.02, "%s scabbard below ground at %d" % [action, t])
			if action == "death" and t > 12:
				continue
			check((sword * HANDLE).distance_to(hand * PALM) < 0.001, "%s grip at %d" % [action, t])
			var forearm := hand.origin - bone("RightLowerArm").origin
			check(hand.basis.y.angle_to(forearm) < deg_to_rad(34), "%s wrist at %d" % [action, t])
			if (action == "attack" and t == 19) or (action == "mounted_attack" and t == 11):
				var tip := sword * Vector3(0, -0.101, 0)
				check(tip.y < hand.origin.y - 0.1
						and tip.z > hand.origin.z + 0.5, "Forward downstroke " + action)
			if t > 0:
				check(previous.angle_to(sword.basis.y) < deg_to_rad(40), "%s blade flip at %d" % [action, t])
			previous = sword.basis.y
	check(actor.props.sword.global_position.y < 0.06, "Dropped sword rests on the floor")
	start("dg-attack-attack-stab-01")
	await sample(0)
	var grip: Vector3 = actor.props.sword.global_transform * HANDLE
	check(actor.props.sword.visible and grip.distance_to(bone("RightHand") * PALM) < 0.001,
			"Common attack restores the hand mount")
	start("dg-navigation-walk-calm-f-01")
	check(actor.props.sheathed_sword.visible and not actor.props.sword.visible, "Common walk sheath")
	start("walk")
	for t in range(16):
		await sample(t)
		var scabbard: Transform3D = actor.props.scabbard.global_transform
		var seated: Vector3 = scabbard.affine_inverse() * actor.props.sheathed_sword.global_position
		check(seated.distance_to(Vector3(0, -0.5843, -0.0015)) < 0.001, "Sword seated after fall")
		var planted := "RightFoot" if t >= 4 and t < 12 else "LeftFoot"
		var ankle := bone(planted).origin
		check(absf(ankle.y - 0.10) < 0.004, "Support ankle at %d" % t)
		await sample((t + 1) % 16)
		check(ankle.z - bone(planted).origin.z > 0.04, "Stance foot travels backwards at %d" % t)
	print("Strategist motion checks: %d native, %d common, %d failures" % [native, common, failures])
	quit(int(failures > 0))
