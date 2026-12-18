extends RefCounted
## The four palisade orientations span two east/west cells and one north/south.
## Endpoints below are the joins to the next fence relative to each authored
## tower anchor. Gate pairs intentionally leave the lane between them open.
const KIT := preload("res://assets/environment/props/stockade.res")
const NE := Vector3(3, 0, -1.5)
const SE := Vector3(3, 0, 1.5)
const SW := Vector3(-3, 0, 1.5)
const NW := Vector3(-2, 0, -1.5)
const LONG_SW := Vector3(-4, 0, 1.5)
const JOINS := {
	71: [NE], 72: [NW], 73: [NW], 74: [SE], 75: [SE], 76: [NE], 77: [SW],
	78: [Vector3(-1, 0, -0.5), NE], 79: [Vector3(3, 0, -2.5), SE],
	80: [Vector3(3, 0, 0.5)], 81: [NW], 83: [SE], 84: [NE],
	107: [LONG_SW], 108: [LONG_SW], 109: [Vector3(1, 0, -1.5)], 110: [SW],
	115: [NW, SW], 116: [LONG_SW, SE], 119: [NW, SW],
	120: [Vector3(-2, 0, -0.5), NE], 121: [NE, SE], 122: [LONG_SW, SE],
}


static func _piece(root: Node3D, label: String) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.name = label
	item.mesh = KIT.get_item_mesh(KIT.find_item_by_name(label))
	root.add_child(item)
	return item


static func _fence(root: Node3D, a: Vector3, b: Vector3, rails_inside: bool, rocky := false) -> void:
	var delta := b - a
	# Choose a close span before stretching so stakes keep the same diameter.
	var count := clampi(roundi(delta.length() * 6.0 / sqrt(5.0)), 2, 10)
	var fence := _piece(root, "RockFence" if rocky else "Fence%d" % count)
	fence.position = (a + b) * 0.5
	fence.rotation.y = -atan2(delta.z, delta.x)
	if rails_inside != (delta.x > 0):
		fence.rotation.y += PI
	fence.scale.x = (delta.length() + 0.024) * 6 / (count * sqrt(5.0))


static func make(id: int) -> Node3D:
	var root := Node3D.new()
	if id == 252:
		_piece(root, "Standard")
		_piece(root, "Cloth")
	elif id in [111, 112, 113, 114, 269, 270, 271, 272]:
		var half_span := Vector3(1, 0, -0.5 if id in [112, 113, 270, 271] else 0.5)
		_fence(root, -half_span, half_span, id in [113, 114, 271, 272], id >= 269)
	else:
		var large := id in [80, 81, 83, 84, 108, 109, 110]
		var tower := _piece(root, "Gate" if large else "Tower")
		tower.rotation.y = PI * 0.25
		if large:
			tower.rotation.y = atan(0.5) if id in [84, 108, 109, 110] else -atan(0.5)
		for end: Vector3 in JOINS.get(id, []):
			var start := end.normalized() * minf(end.length() - 0.62, 1.52 if large else 0.63)
			_fence(root, start, end, id in [71, 73, 75, 80, 81, 107, 108, 109, 116, 120] or
					(id in [79, 115] and end.z < 0.0) or (id in [119, 121] and end.z > 0.0))
	return root
