extends RefCounted

const FIELD := 1
const CITY_RADIUS := 9
const GATE_DISTANCE := 13
const DIRECTIONS := {
	"north": Vector3.FORWARD, "east": Vector3.RIGHT,
	"south": Vector3.BACK, "west": Vector3.LEFT,
}
const DIRECTION_NAMES := {"north": "北", "east": "东", "south": "南", "west": "西"}
const TERRAIN_NAMES := {"road": "门", "river": "河道", "mountain": "山地"}
const INNER_POINTS := {
	"north": Vector3(63, 0, 10), "east": Vector3(117, 0, 70),
	"south": Vector3(64, 0, 115), "west": Vector3(10, 0, 63),
}

var cities: Array[Dictionary] = []
var links: Array[Dictionary] = []
var edges: Dictionary[int, Array] = {}


func _init(config: Dictionary) -> void:
	for index in config.maps.size():
		edges[index] = []
	for definition: Dictionary in config.cities:
		var index := int(definition.map)
		var center := Vector3(definition.center[0], 0, definition.center[1])
		var label: String = config.maps[index].label
		var main_road := "south"
		if definition.south != "road":
			for direction: String in DIRECTIONS:
				if definition[direction] == "road":
					main_road = direction
					break
		var facing: Vector3 = DIRECTIONS[main_road]
		cities.append({"map": index, "center": center, "label": label, "yaw": atan2(facing.x, facing.z)})
		for direction: String in DIRECTIONS:
			var axis: Vector3 = DIRECTIONS[direction]
			var inner: Vector3 = INNER_POINTS[direction]
			var outer := center + axis * GATE_DISTANCE
			var terrain: String = definition[direction]
			var gate: String = DIRECTION_NAMES[direction] + TERRAIN_NAMES[terrain]
			edges[index].append({"point": inner, "axis": axis, "terrain": terrain, "field": false, "label": gate})
			edges[FIELD].append({"point": outer, "axis": axis, "terrain": terrain, "field": true,
				"label": "%s·%s" % [label, gate]})
			if terrain == "road":
				var key := "%d/%s" % [index, direction]
				_add_link(index, FIELD, inner, outer, key, gate)
				_add_link(FIELD, index, outer, inner, key, "%s·%s" % [label, gate])


func _add_link(from: int, to: int, entry: Vector3, exit: Vector3, key: String, label: String) -> void:
	links.append({"from": from, "to": to, "entry": entry, "exit": exit, "key": key, "label": label})
