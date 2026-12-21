extends RefCounted
## One local-space mesh per final pose. Weapons remain on the original model.
const IVORY := Color("#ebd9b1")
const SHADE := Color("#c4a77f")
const SOCKET := Color("#483727")
# The work rig lacks the infantry joints. Use the measured saber landing as a whole.
const LANDING := {
	"Hips": Vector3(0, 0.197, -0.450), "Spine": Vector3(0, 0.197, -0.586),
	"Chest": Vector3(-0.004, 0.172, -0.785), "Neck": Vector3(-0.005, 0.160, -0.906),
	"Head": Vector3(-0.005, 0.162, -0.974),
	"LeftUpperArm": Vector3(0.187, 0.113, -0.834), "LeftLowerArm": Vector3(0.256, 0.165, -0.589),
	"LeftHand": Vector3(0.405, 0.117, -0.787), "RightUpperArm": Vector3(-0.204, 0.161, -0.833),
	"RightLowerArm": Vector3(-0.453, 0.168, -0.757), "RightHand": Vector3(-0.439, 0.111, -0.997),
	"LeftUpperLeg": Vector3(0.131, 0.176, -0.399), "LeftLowerLeg": Vector3(0.190, 0.147, -0.049),
	"LeftFoot": Vector3(0.249, 0.105, 0.333), "RightUpperLeg": Vector3(-0.132, 0.214, -0.399),
	"RightLowerLeg": Vector3(-0.219, 0.282, -0.062), "RightFoot": Vector3(-0.280, 0.110, 0.280),
	"LeftToes": Vector3(0.265, 0.219, 0.393), "RightToes": Vector3(-0.265, 0.213, 0.340),
}
static var _cache: Dictionary[PackedVector3Array, ArrayMesh] = {}
static var _round: Array
static var _shaft: Array
static var _material: StandardMaterial3D


static func make(model: CharacterModel) -> MeshInstance3D:
	var pose := _landing(model)
	# Ignore sub-centimeter differences from world transforms.
	var key := PackedVector3Array()
	for point: Vector3 in pose.values():
		key.append(point.snappedf(0.005))
	if not _cache.has(key):
		_cache[key] = _bake(pose)
	var remains := MeshInstance3D.new()
	remains.name = "Bones"
	remains.mesh = _cache[key]
	remains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return remains


static func _landing(model: CharacterModel) -> Dictionary:
	var rig := model.skeleton
	if not is_instance_valid(rig) or not rig.is_inside_tree():
		return LANDING
	var points := {}
	for joint: String in LANDING:
		var index := rig.find_bone(joint)
		if index < 0:
			return LANDING
		points[joint] = model.to_local(rig.to_global(rig.get_bone_global_pose(index).origin))
	var torso: Vector3 = points.Neck - points.Hips
	if Vector2(torso.x, torso.z).length_squared() < 0.04:
		return LANDING
	return points


static func _bake(pose: Dictionary) -> ArrayMesh:
	if _material == null:
		var sphere := SphereMesh.new()
		sphere.radial_segments = 8
		sphere.rings = 3
		_round = sphere.get_mesh_arrays()
		var cylinder := CylinderMesh.new()
		cylinder.radial_segments = 6
		cylinder.rings = 0
		cylinder.height = 1.0
		_shaft = cylinder.get_mesh_arrays()
		_material = StandardMaterial3D.new()
		_material.roughness = 0.94
		_material.vertex_color_use_as_albedo = true
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(_material)
	var p := {}
	for joint: String in pose:
		var v: Vector3 = pose[joint]
		v.y = clampf(0.038 + (v.y - 0.10) * 0.16, 0.035, 0.075)
		p[joint] = v
	var up := Vector3.UP
	var spine: Vector3 = p.Neck - p.Hips
	var forward := Vector3(spine.x, 0, spine.z).normalized()
	var right := forward.cross(up)
	var frame := Basis(right, up, -forward)
	_rod(s, p.Hips, p.Neck, 0.026, SHADE)
	_rod(s, p.Neck, p.Head, 0.029)
	for i in 10:
		_ball(s, p.Hips.lerp(p.Neck, i / 10.0), Vector3(0.043, 0.034, 0.022), frame)
	_rod(s, p.Neck.lerp(p.Chest, 0.63) + up * 0.113, p.Chest - forward * 0.11 + up * 0.119, 0.021)
	for side: String in ["Left", "Right"]:
		var outward := right if side == "Left" else -right
		var arm: Vector3 = p[side + "UpperArm"]
		var leg: Vector3 = p[side + "UpperLeg"]
		_rod(s, p.Neck + up * 0.046, arm, 0.017)
		_ball(s, p.Hips + outward * 0.088 + forward * 0.028, Vector3(0.057, 0.034, 0.068), frame)
		_rod(s, p.Hips, leg, 0.024, SHADE)
		_rod(s, leg, p.Hips - forward * 0.086, 0.021)
		_limb(s, arm, p[side + "LowerArm"], p[side + "Hand"], 0.019)
		_limb(s, leg, p[side + "LowerLeg"], p[side + "Foot"], 0.025)
		var hand: Vector3 = p[side + "Hand"]
		var foot: Vector3 = p[side + "Foot"]
		_digits(s, hand, hand - p[side + "LowerArm"], 0.108)
		_digits(s, foot, p[side + "Toes"] - foot + outward * 0.027, 0.136)
		for i in 5:
			var base: Vector3 = p.Neck.lerp(p.Spine, 0.19 + i * 0.166)
			var rim := base + outward * (0.144 - 0.014 * absf(i - 2.0)) + up * 0.043
			var arch := rim - outward * 0.021 + up * 0.055 - forward * 0.016
			var tip := base + outward * (0.016 if i < 4 else 0.068) + up * 0.115 - forward * 0.029
			_rod(s, base, rim, 0.012, SHADE)
			_rod(s, rim, arch, 0.015)
			_rod(s, arch, tip, 0.015)
	_skull(s, p.Head + forward * 0.052, Basis(forward, -0.29) * frame)
	s.index()
	return s.commit()


static func _skull(s: SurfaceTool, head: Vector3, frame: Basis) -> void:
	head.y = 0.106
	_ball(s, head, Vector3(0.096, 0.088, 0.107), frame)
	_ball(s, head + frame * Vector3(0, 0.019, 0.082), Vector3(0.067, 0.051, 0.052), frame, SHADE)
	_ball(s, head + frame * Vector3(0, 0.062, 0.087), Vector3(0.049, 0.015, 0.022), frame)
	_ball(s, head + frame * Vector3(0, 0.07, 0.060), Vector3(0.012, 0.011, 0.016), frame, SOCKET)
	for sign_x in [-1, 1]:
		_ball(s, head + frame * Vector3(0.036 * sign_x, 0.077, 0.025),
				Vector3(0.026, 0.013, 0.028), frame, SOCKET)


static func _limb(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, radius: float) -> void:
	_rod(s, a, b, radius)
	var offset := Vector3.UP.cross(c - b).normalized() * radius * 0.95
	_rod(s, b + offset, c + offset * 0.63, radius * 0.71)
	_rod(s, b - offset, c - offset * 0.63, radius * 0.47, SHADE)
	for point: Vector3 in [a, b, c]:
		_ball(s, point, Vector3.ONE * radius * 1.38, Basis.IDENTITY, SHADE)


static func _digits(s: SurfaceTool, wrist: Vector3, direction: Vector3, length: float) -> void:
	direction.y = 0
	var axis := direction.normalized() * length
	var spread := axis.cross(Vector3.UP) * 0.27
	for i in range(-1, 2):
		var tip := wrist + axis * (1.0 - absf(i) * 0.12) + spread * i
		tip.y = 0.03
		_rod(s, wrist + spread * i * 0.43, tip, 0.011)


static func _rod(s: SurfaceTool, a: Vector3, b: Vector3, radius: float, tint := IVORY) -> void:
	var length := a.distance_to(b)
	if length < 0.001:
		return
	_append(s, _shaft, a.lerp(b, 0.5), Basis(Quaternion(Vector3.UP, a.direction_to(b))),
			Vector3(radius * 2, length, radius * 2), tint)


static func _ball(s: SurfaceTool, center: Vector3, radii: Vector3, frame: Basis, tint := IVORY) -> void:
	_append(s, _round, center, frame, radii * 2, tint)


static func _append(s: SurfaceTool, shape: Array, center: Vector3, frame: Basis, size: Vector3, tint: Color) -> void:
	s.set_color(tint.srgb_to_linear())
	var normals: PackedVector3Array = shape[Mesh.ARRAY_NORMAL]
	var vertices: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
	for i: int in shape[Mesh.ARRAY_INDEX]:
		s.set_normal(frame * (normals[i] / size).normalized())
		s.add_vertex(center + frame * (vertices[i] * size))
