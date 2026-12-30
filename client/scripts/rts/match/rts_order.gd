extends RefCounted
class_name RtsOrder

enum Kind { MOVE, ATTACK_MOVE, GATHER, FARM, BUILD, TRAIN, ATTACK, CAPTURE, LOAD_FOOD, UNLOAD_FOOD, WORKSHOP, RETURN_MATERIAL, REPAIR, GARRISON, WALL, MOUNT, BOARD, HAUL, STATUE, ATTACK_TRAP, PATROL }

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
var village_scan_steps := 0
# point is the current destination. The rest of the circuit rotates on arrival.
var patrol_path: Array[Vector3] = []
# Index in [point] + patrol_path. A queued patrol starts where its predecessor ends.
var patrol_home := -1


func _init(action: Kind, destination: int, position: Vector3, entity: Node3D = null, choice := "") -> void:
	kind = action
	map_index = destination
	point = position
	target = entity
	option = choice
