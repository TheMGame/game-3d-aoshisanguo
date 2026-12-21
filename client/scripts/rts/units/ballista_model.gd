extends CharacterModel
## A wheeled bed crossbow. One animation parameter controls the windlass,
## both bow limbs, the nock and the two spans of the moving string.
const Parts := preload("res://scripts/rts/units/ballista_parts.gd")
const RELEASE := 0.60
const REST := -0.36
const HEIGHT := 0.143

var _mount := Node3D.new()
var _bed: MeshInstance3D
var _windlass: MeshInstance3D
var _arrow := Node3D.new()
var _limbs: Array[MeshInstance3D] = []
var _strings: Array[MeshInstance3D] = []
var _wheels: Array[MeshInstance3D] = []
var _cloth := StandardMaterial3D.new()
var _previous := Vector3.INF
var nock_z := REST:
	set(value):
		nock_z = value
		_tension()


func setup(_dir: String) -> bool:
	Parts.place(self, "Chassis")
	for z in [-0.54, 0.54]:
		for x in [-0.468, 0.468]:
			_wheels.append(Parts.place(self, "Wheel", Vector3(x, Parts.WHEEL_RADIUS, z)))
	_cloth.roughness = 0.92
	_cloth.albedo_color = Color("c02d25")
	Parts.place(self, "Livery").material_override = _cloth
	_mount.name = "Trunnion"
	_mount.position = Parts.TRUNNION
	add_child(_mount)
	_bed = Parts.place(_mount, "BowBed")
	_windlass = Parts.place(_bed, "Windlass", Vector3(0, 0.05, -0.762))
	for i in 2:
		var pivot := Parts.LIMB
		pivot.x *= -1 if i == 0 else 1
		_limbs.append(Parts.place(_bed, "LeftLimb" if i == 0 else "RightLimb", pivot))
		_strings.append(Parts.place(_bed, "Strand"))
	_arrow.name = "NockedArrow"
	_bed.add_child(_arrow)
	Parts.place(_arrow, "Bolt")
	props["NockedArrow"] = _arrow
	_tension()
	_install_clips()
	set_notify_transform(true)
	return true


func set_livery(color: Color) -> void:
	_cloth.albedo_color = color


func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSFORM_CHANGED or not is_inside_tree():
		return
	# Use actual distance, so wheels stop at a blocked gate and track speed
	# changes, ramps and paused games. Do not spin when arriving on a new map.
	var here := global_position
	var distance := here.distance_to(_previous)
	_previous = here
	if distance <= 0.00001 or distance > 2.5:
		return
	for wheel in _wheels:
		wheel.rotation.x += distance / (scale.x * Parts.WHEEL_RADIUS)


func aim_at(point: Vector3) -> void:
	var offset := to_local(point) - Parts.TRUNNION
	rotation.y += atan2(offset.x, offset.z)
	var angle := atan2(offset.y, Vector2(offset.x, offset.z).length())
	var lift := asin(HEIGHT / maxf(HEIGHT, offset.length()))
	_mount.rotation.x = -clampf(angle - lift, -0.52, 0.55)


func level() -> void:
	_mount.rotation.x = 0.0


func _tension() -> void:
	_windlass.rotation.x = (REST - nock_z) * 5.5
	var center := Vector3(0, HEIGHT, nock_z)
	_arrow.position = center + Vector3.BACK * Parts.BOLT_LENGTH
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var limb := _limbs[i]
		limb.rotation.y = side * (0.208 - nock_z * 0.44)
		var tip := limb.transform * (Parts.TIP * Vector3(side, 1, 1))
		var strand := _strings[i]
		var span := tip - center
		strand.transform = Transform3D(Basis(Vector3.UP, atan2(span.x, span.z))
				.scaled_local(Vector3(1, 1, span.length())), center)


func _track(clip: Animation, path: NodePath, keys: Array) -> void:
	var index := clip.add_track(Animation.TYPE_VALUE)
	clip.track_set_path(index, path)
	for pair: Array in keys:
		clip.track_insert_key(index, pair[0], pair[1])


func _install_clips() -> void:
	anim = AnimationPlayer.new()
	anim.name = "AnimationPlayer"
	add_child(anim)
	var library := AnimationLibrary.new()
	meta = {"actions": []}
	for id: String in ["idle", "walk", "shoot"]:
		var shoot := id == "shoot"
		var clip := Animation.new()
		clip.length = 1.45 if shoot else 0.68
		clip.loop_mode = Animation.LOOP_NONE if shoot else Animation.LOOP_LINEAR
		_track(clip, ^".:nock_z", [[0, REST], [0.42, -0.646], [0.55, -0.67],
				[RELEASE, REST], [0.64, 0.402], [0.68, 0.29], [0.75, 0.368],
				[0.90, 0.32], [1.36, REST]] if shoot else [[0, REST]])
		_track(clip, ^"Trunnion/BowBed:position:z", [[0, 0.0], [RELEASE, 0.0],
				[0.675, -0.123], [0.812, 0.017], [0.99, 0.0]] if shoot else [[0, 0.0]])
		_track(clip, ^"Trunnion/BowBed:rotation:x", [[0, 0.0], [RELEASE, 0.0],
				[0.69, -0.064], [0.82, 0.022], [1.0, 0.0]] if shoot else [[0, 0.0]])
		_track(clip, ^"Trunnion/BowBed/NockedArrow:visible", [[0, true], [RELEASE, false],
				[1.36, true]] if shoot else [[0, true]])
		clip.value_track_set_update_mode(clip.get_track_count() - 1, Animation.UPDATE_DISCRETE)
		library.add_animation(id, clip)
		meta.actions.append({"name": id, "props": ["NockedArrow"], "loop": not shoot,
				"duration": clip.length, "frame_times": [0.0, 0.42, RELEASE] if shoot else [0.0]})
	anim.add_animation_library(&"", library)
	play("idle")
