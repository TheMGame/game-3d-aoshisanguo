extends SceneTree
## All changes and queries happen within one step, with no physics or render flush.
const Grid := preload("res://scripts/rts/combat/target_grid.gd")
var grid := Grid.new()
var units: Array[RtsUnit] = []
var city := Node3D.new()
var field := Node3D.new()
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _add(kind: String, side: int, point: Vector3) -> RtsUnit:
	var unit := RtsUnit.new()
	unit.kind = kind
	unit.side = side
	unit.position = point
	city.add_child(unit)
	grid.track(unit, units.size())
	units.append(unit)
	return unit


func _expect(expected: Array, label: String) -> void:
	if grid.candidates(units, units[0], 12.0) != expected:
		failures += 1
		push_error(label)


func _run() -> void:
	root.add_child(city)
	root.add_child(field)
	var scout := _add("archer", 0, Vector3(12, 0, 12))
	# Equal horizontal distance at opposite bounds, in reverse bucket order.
	var guard := _add("spearman", 1, Vector3(24, 8, 12))
	guard.wall_lane = 0
	var ship := _add("reed_ship", 2, Vector3(0, 0, 12))
	_expect([guard, ship], "Wall and ship ties retain match order")
	guard.position.z += 60
	_expect([ship], "Movement out of sight")
	guard.position.z -= 60
	_expect([guard, ship], "Return preserves original tie order")
	ship.side = scout.side
	_expect([guard], "New ally excluded")
	ship.side = 1
	_expect([guard, ship], "Transferred enemy included")
	guard.map_index = 1
	guard.reparent(field, false)
	_expect([ship], "Gate crossing removes old target")
	scout.map_index = 1
	scout.reparent(field, false)
	_expect([guard], "Target visible on destination map")
	city.remove_child(ship)
	units.pop_back()
	_expect([guard], "Detaching removes the old slot")
	var replacement := _add("worker", 1, Vector3(10, 0, 12))
	ship.free()
	_expect([guard], "Reused slot stays on its own map")
	replacement.map_index = 1
	replacement.reparent(field, false)
	_expect([guard, replacement], "Reused slot follows its new owner")
	city.free()
	field.free()
	print("Target grid failures: ", failures)
	quit(int(failures > 0))
