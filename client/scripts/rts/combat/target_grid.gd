extends RefCounted
## Broad phase for automatic attacks, including ships and troops on walls.
## Keep the live positions. A gate crossing, dismount or push can change
## which targets the next fighter sees within the same simulation step.

const CELL_SIZE := 12.0
var _cells: Dictionary[Vector3i, Dictionary] = {}
var _locations: Dictionary[int, Vector4i] = {}


func track(unit: RtsUnit, slot: int) -> void:
	# Match slots are append-only until a reload detaches all the old units.
	var update := _update.bind(unit, slot)
	unit.target_location_changed.connect(update)
	unit.tree_entered.connect(update)
	unit.tree_exiting.connect(_remove.bind(slot))
	unit.set_notify_local_transform(true)
	if unit.is_inside_tree():
		_update(unit, slot)


func _update(unit: RtsUnit, slot: int) -> void:
	if not unit.is_inside_tree():
		return
	var p := unit.position
	var key := Vector4i(floori(p.x / CELL_SIZE), floori(p.z / CELL_SIZE), unit.map_index, unit.side)
	if _locations.has(slot):
		if _locations[slot] == key:
			return
		_remove(slot)
	_locations[slot] = key
	var cell := Vector3i(key.x, key.y, key.z)
	if not _cells.has(cell):
		_cells[cell] = {}
	var groups := _cells[cell]
	if not groups.has(unit.side):
		groups[unit.side] = []
	groups[unit.side].append(slot)


func _remove(slot: int) -> void:
	if not _locations.has(slot):
		return
	var key := _locations[slot]
	_locations.erase(slot)
	var cell := Vector3i(key.x, key.y, key.z)
	var groups := _cells[cell]
	var members: Array = groups[key.w]
	members.erase(slot)
	if members.is_empty():
		groups.erase(key.w)
	if groups.is_empty():
		_cells.erase(cell)


func candidates(units: Array[RtsUnit], unit: RtsUnit, radius: float) -> Array[RtsUnit]:
	# Standalone simulations can supply units without adding them to a scene.
	if _locations.size() != units.size():
		return units
	var p := unit.position
	var slots: Array[int] = []
	for z in range(floori((p.z - radius) / CELL_SIZE), floori((p.z + radius) / CELL_SIZE) + 1):
		for x in range(floori((p.x - radius) / CELL_SIZE), floori((p.x + radius) / CELL_SIZE) + 1):
			var groups: Dictionary = _cells.get(Vector3i(x, z, unit.map_index), {})
			for side: int in groups:
				if side != unit.side:
					slots.append_array(groups[side])
	# Preserve the original match order for equal distances, even after moves.
	slots.sort()
	var result: Array[RtsUnit] = []
	for slot in slots:
		result.append(units[slot])
	return result
