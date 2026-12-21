extends SceneTree
## godot --headless --path client --script res://test/infantry_motion_test.gd

const FPS := 30.0
const COUNTS := {"swordsman": [10, 166], "spearman": [9, 166], "archer": [10, 221]}
var actor: CharacterModel
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func bone(name: String) -> Transform3D:
	var rig := actor.skeleton
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(name))


func start(action: String) -> void:
	actor.anim.stop()
	actor.play(action)
	actor.anim.advance(0.2)
	actor.anim.pause()


func sample(tick: int) -> void:
	actor.anim.seek(tick / FPS, true)
	await process_frame


func check_walk(id: String) -> void:
	start("walk")
	var steps := 24 if id == "archer" else 16
	for t in steps:
		await sample(t)
		var left := (t >= steps / 4 and t < 3 * steps / 4) != (id == "archer")
		var support := "LeftFoot" if left else "RightFoot"
		var ankle := bone(support).origin
		check(ankle.y > 0.09 and ankle.y < 0.135, "%s support height at %d" % [id, t])
		if t == 0 or t == steps / 2:
			var swing := "RightFoot" if left else "LeftFoot"
			check(bone(swing).origin.y > ankle.y + 0.07, "%s foot clearance at %d" % [id, t])
		await sample((t + 1) % steps)
		check(ankle.z - bone(support).origin.z > 0.016, "%s sliding stance foot at %d" % [id, t])
	start("run")
	for side in ["LeftFoot", "RightFoot"]:
		var contact := steps / 4 if (side == "LeftFoot") != (id == "archer") else 3 * steps / 4
		await sample(contact)
		var landing := bone(side).origin
		await sample((contact + steps / 8) % steps)
		var support := bone(side).origin
		check(support.y < 0.10 and absf(landing.z - support.z - 2.16 / 8) < 0.02, id + " run stance")
		await sample((contact + roundi(steps * 0.375)) % steps)
		check(minf(bone("LeftFoot").origin.y, bone("RightFoot").origin.y) > 0.12, id + " run flight")


func check_saber(action: String, t: int, label: String) -> void:
	var blade: Transform3D = actor.props.saber.global_transform
	var shield: Transform3D = actor.props.shield.global_transform
	var right := bone("RightHand") * Vector3(-0.014, 0.053715, -0.011818)
	var left := bone("LeftHand") * Vector3(0.014, 0.053715, -0.011818)
	check(right.distance_to(blade * Vector3(0.0005, 0.022, 0.014)) < 0.002, label + " saber grip")
	check(left.distance_to(shield * Vector3(0, 0.30, -0.072)) < 0.002, label + " shield grip")
	if action == "attack":
		var tip := blade * Vector3(0, 0.837, 0)
		if t == 8:
			check(tip.z < right.z - 0.50 and tip.y > right.y, "Wind-up behind shoulder")
			check(left.z > 0.32 and shield.basis.z.z > 0.70, "Shield covers chest")
		elif t == 20:
			check(tip.z > right.z + 0.6 and tip.y < right.y and tip.y < 0.70, "Forward downstroke")


# The mesh centreline is slightly tilted relative to the polearm's local Y axis.
func shaft(y: float) -> Vector3:
	return actor.props.halberd.global_transform * Vector3(0.0002, y, 0.0044 - 0.0125 * y)


func check_spear(action: String, t: int, label: String) -> void:
	var right := bone("RightHand") * Vector3(-0.026, 0.070, 0)
	var height := 0.284 if action in ["idle", "hit", "death"] else -0.18
	check(right.distance_to(shaft(height)) < 0.002, label + " rear grip")
	if action == "idle":
		check(absf(shaft(-0.841).y) < 0.015, label + " planted butt")
	if action == "attack":
		var left := bone("LeftHand") * Vector3(0.029, 0.070, 0)
		var front: Vector3 = actor.props.halberd.to_local(left)
		check(front.y > height + 0.30 and left.distance_to(shaft(front.y)) < 0.003, label + " guide hand")
		if t == 10:
			check(shaft(1.56).z < 1.5, "Spear withdrawn before thrust")
		if t == 25:
			var tip := shaft(1.56)
			check(tip.z > 1.91 and absf(tip.x) < 0.02, "Thrust towards target")


func check_bow(action: String, t: int, label: String) -> void:
	var bow := actor.props.NativeBow as MeshInstance3D
	var arrow := bow.get_node("NockedArrow") as Node3D
	var grip := bow.to_global(Vector3(-0.08, 0.65, 0))
	check(grip.distance_to(bone("LeftHand") * Vector3(0.021, 0.076, 0)) < 0.002, label + " bow grip")
	if action not in ["shoot", "mounted_shoot"]:
		if action == "walk" and t in [6, 18]:
			var tilt := bow.global_basis.y.y
			check(tilt < -0.30 if t == 6 else tilt > 0.30, label + " bow swings with opposite leg")
		return
	var release := 14 if action == "shoot" else 28
	var draw := bow.get_blend_shape_value(0)
	check((arrow.scale.x > 0.99) == (t < release), label + " arrow visibility")
	if t < release:
		var string := bow.to_global(Vector3(0.113 + 0.37 * draw, 0.709, -0.026))
		var fingers := bone("RightHand") * Vector3(-0.027, 0.09, -0.005)
		check(arrow.global_position.distance_to(string) < 0.001, label + " arrow on string")
		check(fingers.distance_to(string) < 0.006, label + " fingers on string")
	if t == release - 1:
		check(draw > 0.98 and -arrow.global_basis.x.normalized().z > 0.995, label + " full draw")
	if t == release:
		check(draw < 0.001, label + " string released")


func check_actor(id: String) -> void:
	actor = CharacterModel.new()
	root.add_child(actor)
	if not actor.setup("res://assets/characters/" + id):
		check(false, "Cannot load " + id)
		return
	await process_frame
	var native := 0
	var common := 0
	for info: Dictionary in actor.meta.actions:
		var action: String = info.name
		if not actor.anim.has_animation(action):
			check(false, id + " missing " + action)
			continue
		var clip := actor.anim.get_animation(action)
		check(absf(clip.length - info.duration) < 0.003, id + " timing " + action)
		if info.has("group"):
			common += 1
			continue
		native += 1
		start(action)
		for t in range(roundi(clip.length * FPS) + 1):
			await sample(t)
			var label := "%s %s %d" % [id, action, t]
			for side in ["Left", "Right"]:
				var hand := bone(side + "Hand")
				var forearm := hand.origin - bone(side + "LowerArm").origin
				check(hand.basis.y.angle_to(forearm) < deg_to_rad(35), label + " " + side + " wrist")
			if action == "death" and t > 12:
				continue
			match id:
				"swordsman": check_saber(action, t, label)
				"spearman": check_spear(action, t, label)
				"archer": check_bow(action, t, label)
	check([native, common] == COUNTS[id], id + " clip counts")
	await check_walk(id)
	print("%s motion checks: %d native, %d common" % [id, native, common])
	actor.free()


func check_march(id: String, stats: Dictionary) -> void:
	var unit := RtsUnit.new()
	root.add_child(unit)
	unit.configure(id, 0, 0, stats)
	var model := unit._model
	unit.play("walk")
	model.anim.advance(0.2)
	var t := model.anim.current_animation_position
	unit.play("walk")
	check(model.current_action == "walk" and model.anim.current_animation == "run", id + " fast march")
	check(is_equal_approx(model.anim.current_animation_position, t), id + " march does not restart")
	var cycle := model.anim.current_animation_length / model.anim.get_playing_speed()
	check(absf(cycle * unit.travel_speed() - 2.16 * model.scale.z) < 0.001, id + " stride length")
	unit.play("idle")
	unit.data = stats.duplicate()
	unit.data.speed = 1.2
	unit.play("walk")
	check(model.anim.current_animation == "walk", id + " slow walk")
	unit.free()


func check_launch(stats: Dictionary) -> void:
	var unit := RtsUnit.new()
	var target := Node3D.new()
	root.add_child(unit)
	root.add_child(target)
	unit.configure("archer", 0, 0, stats.archer)
	var aim := Vector3(1.2, 1.28, 4.0)
	unit.face(aim)
	check(unit.ready_bow(target, aim), "RTS archer starts draw")
	check(unit.draw_bow(aim, 13.0 / FPS) == Vector3.INF, "No early projectile")
	var nock := unit._nocked_arrow.global_position
	var forward := -unit._nocked_arrow.global_basis.x.normalized()
	check(absf(unit._model.rotation.y) < deg_to_rad(5), "Archer faces target without spinning")
	var origin := unit.draw_bow(aim, 1.01 / FPS)
	check(origin.is_finite() and unit.bow_target == null, "RTS release at tick 14")
	check(origin.distance_to(nock + 0.37 * unit._model.scale.x * forward) < 0.025, "Launch follows bowstring")
	target.free()
	unit.free()


func _run() -> void:
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/mission.json")).units
	for id in COUNTS:
		await check_actor(id)
		check_march(id, stats[id])
	check_launch(stats)
	print("Infantry motion checks: %d failures" % failures)
	quit(int(failures > 0))
