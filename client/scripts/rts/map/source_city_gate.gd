extends Node3D
## The imported gatehouse stays fixed. Both door meshes have hinge-local origins.

const MODEL := preload("res://assets/buildings/gate/gate.glb")
const MODEL_SCALE := 1.08
const LEFT_JOIN := Vector3(-7.08, 0, 0.0)
const RIGHT_JOIN := Vector3(9.48, 0, 0.0)
const PICK_BOUNDS := AABB(Vector3(-7.5, 0.0, -3.68), Vector3(14.3, 13.36, 7.18))

var is_open := true
var left_door: MeshInstance3D
var right_door: MeshInstance3D


func configure() -> void:
	var model := MODEL.instantiate()
	model.name = "Gatehouse"
	add_child(model)
	left_door = model.get_node("LeftDoor")
	right_door = model.get_node("RightDoor")
	for part in model.get_children():
		if part is MeshInstance3D:
			part.lod_bias = 10.0
	set_open(true)


func set_open(value: bool) -> void:
	is_open = value
	left_door.rotation.y = PI / 2.0 if value else 0.0
	right_door.rotation.y = -PI / 2.0 if value else 0.0


func hit_test(origin: Vector3, direction: Vector3) -> bool:
	var local := global_transform.affine_inverse()
	return PICK_BOUNDS.intersects_ray(local * origin, local.basis * direction) != null
