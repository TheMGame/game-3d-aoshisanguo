class_name RtsBuildingAccess
extends RefCounted
## Collision profiles and walk surfaces are measured in each source model's coordinates.

const OFFICE_FLOOR := [
	# Min X, max X, half-width in Z, height at min X and height at max X.
	Vector4(-0.528, -0.497, 0.052, 0.000),
	Vector4(-0.497, -0.391, 0.052, 0.017),
	Vector4(-0.391, -0.365, 0.052, 0.045),
	Vector4(-0.365, -0.237, 0.052, 0.045),
	Vector4(-0.237, -0.213, 0.057, 0.016),
	Vector4(-0.213, -0.060, 0.080, 0.020),
	Vector4(-0.060, 0.033, 0.159, 0.110)
]
const OFFICE_END_HEIGHTS := [0.017, 0.045, 0.045, 0.016, 0.020, 0.110, 0.110]

const ARCH_FLOOR := [
	Vector4(-0.182, -0.131, 0.077, 0.000),
	Vector4(-0.131, -0.061, 0.077, 0.022),
	Vector4(-0.061, 0.247, 0.166, 0.022)
]
const ARCH_END_HEIGHTS := [0.022, 0.022, 0.022]
const ARCH_PAVING := Rect2(-0.638, -0.12, 0.492, 0.253)
const ARCH_WALLS := [
	Rect2(-0.626, -0.232, 0.163, 0.140), Rect2(-0.626, 0.092, 0.163, 0.140),
	Rect2(-0.136, -0.274, 0.461, 0.548),
]
const OFFICE_WALLS := [Rect2(-0.482, -0.139, 0.131, 0.278), Rect2(-0.409, -0.415, 0.755, 0.830)]

var kind: String
var floor_sections: Array
var section_end_heights: Array
var model_to_world: Transform3D
var world_to_model: Transform3D
var walls: Array
var cuts_x := PackedFloat32Array()
var cuts_z := PackedFloat32Array()


func _init(building_kind: String, transform_3d: Transform3D) -> void:
	kind = building_kind
	floor_sections = ARCH_FLOOR if kind == "arch" else OFFICE_FLOOR
	section_end_heights = ARCH_END_HEIGHTS if kind == "arch" else OFFICE_END_HEIGHTS
	model_to_world = transform_3d
	world_to_model = transform_3d.affine_inverse()
	walls = ARCH_WALLS if kind == "arch" else OFFICE_WALLS
	for wall: Rect2 in walls:
		cuts_x.append(wall.position.x)
		cuts_x.append(wall.end.x)
		cuts_z.append(wall.position.y)
		cuts_z.append(wall.end.y)
	for section: Vector4 in floor_sections:
		cuts_x.append(section.x)
		cuts_x.append(section.y)
		cuts_z.append(-section.z)
		cuts_z.append(section.z)


func blocks_ground(point: Vector3) -> bool:
	return _blocks_local(world_to_model * point)


func _blocks_local(local: Vector3) -> bool:
	if _floor_index(local) >= 0:
		return false
	for wall: Rect2 in walls:
		if wall.has_point(Vector2(local.x, local.z)):
			return true
	return false


func blocks_segment(start: Vector3, end: Vector3) -> bool:
	var a := world_to_model * start
	var b := world_to_model * end
	var cuts := PackedFloat32Array([0.0, 1.0])
	_add_crossings(cuts, cuts_x, a.x, b.x)
	_add_crossings(cuts, cuts_z, a.z, b.z)
	cuts.sort()
	for i in range(1, cuts.size()):
		if cuts[i] > cuts[i-1] and _blocks_local(a.lerp(b, (cuts[i] + cuts[i-1]) * 0.5)):
			return true
	return false


func _add_crossings(result: PackedFloat32Array, bounds: PackedFloat32Array, a: float, b: float) -> void:
	if is_equal_approx(a, b):
		return
	for edge in bounds:
		var t := (edge - a) / (b - a)
		if t > 0 and t < 1:
			result.append(t)


func walking_height(point: Vector3) -> float:
	var local := world_to_model * point
	var index := _floor_index(local)
	if index < 0:
		return -INF
	local.y = _floor_height(index, local.x)
	return (model_to_world * local).y


func ray_hit(origin: Vector3, direction: Vector3) -> Vector3:
	var local_origin := world_to_model * origin
	var local_direction := world_to_model.basis * direction
	var distance := INF
	for index in floor_sections.size():
		var section: Vector4 = floor_sections[index]
		var slope := (float(section_end_heights[index]) - section.w) / (section.y - section.x)
		var denominator := local_direction.y - slope * local_direction.x
		if absf(denominator) < 0.00001:
			continue
		var depth := (_floor_height(index, local_origin.x) - local_origin.y) / denominator
		if depth <= 0.0 or depth >= distance:
			continue
		var point := local_origin + depth * local_direction
		if _in_section(point, section):
			distance = depth
	return origin + direction * distance if is_finite(distance) else Vector3.INF


func _floor_height(index: int, model_x: float) -> float:
	var section: Vector4 = floor_sections[index]
	return lerpf(section.w, section_end_heights[index], (model_x - section.x) / (section.y - section.x))


func _floor_index(point: Vector3) -> int:
	for index in floor_sections.size():
		if _in_section(point, floor_sections[index]):
			return index
	return -1


func _in_section(point: Vector3, section: Vector4) -> bool:
	return point.x >= section.x and point.x <= section.y and absf(point.z) <= section.z
