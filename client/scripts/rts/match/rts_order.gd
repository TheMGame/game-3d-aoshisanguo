extends RefCounted
class_name RtsOrder

enum Kind { MOVE, ATTACK_MOVE, GATHER, FARM, BUILD, TRAIN, ATTACK, CAPTURE, LOAD_FOOD, UNLOAD_FOOD, WORKSHOP, RETURN_MATERIAL, REPAIR, GARRISON, WALL, MOUNT, BOARD, HAUL, STATUE, ATTACK_TRAP }

var kind: Kind
var map_index: int
var point: Vector3
var target: Node3D
var option: String
var gate_key := ""
var travel_link: Dictionary
var passing_gate := false
var pickup: RtsStructure
var recipient: Node3D
var manifest: Array
var remaining: Array


func _init(action: Kind, destination: int, position: Vector3, entity: Node3D = null, choice := "") -> void:
	kind = action
	map_index = destination
	point = position
	target = entity
	option = choice
