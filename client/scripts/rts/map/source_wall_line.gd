extends RefCounted
## Align the masonry to sockets inside the gate piers and tower body.

const KIT := preload("res://assets/buildings/wall_segment/wall_kit_v3.glb")
const WallJoint := preload("res://scripts/rts/map/source_wall_joint.gd")
const TowerPassage := preload("res://scripts/rts/map/tower_passage.gd")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const GATE_APPROACH := 2.8
const TOWER_SOCKET := TowerPassage.SOCKET
static var _wall_mesh: ArrayMesh
static var _cap_mesh: ArrayMesh


static func build(data: Dictionary, ground: Array) -> Dictionary:
	var rows: Array = data.objects.filter(func(row): return int(row.class_index) in [37, 38])
	rows.sort_custom(func(a, b): return a.at[0] < b.at[0])
	var result := {}
	if rows.is_empty():
		return result

	var kit := KIT.instantiate()
	if _wall_mesh == null:
		_wall_mesh = WallJoint.widen(kit.get_node("Wall").mesh)
		_cap_mesh = WallJoint.widen(kit.get_node("JoinCap").mesh)
	var joints := _wall_joints(rows, data.models)
	var segments: Array[Dictionary] = []
	for i in rows.size():
		var row: Dictionary = rows[i]
		var anchor := _point(row)
		var root := Node3D.new()
		var piece := ""
		match row.model_id:
			"MODEL-051": piece = "Gate"
			"MODEL-052", "MODEL-130", "MODEL-131": piece = "Tower"
		var segment := {"root": root, "anchor": anchor, "piece": piece,
			"left": joints[i], "right": joints[i + 1]}
		if not piece.is_empty():
			var aim := (_point(rows[mini(i + 1, rows.size() - 1)])
				- _point(rows[maxi(i - 1, 0)])).normalized()
			if aim.is_zero_approx():
				aim = Vector3.RIGHT
			var frame := Basis(aim, Vector3.UP, Vector3(-aim.z, 0, aim.x))
			var left: Vector3
			var right: Vector3
			if piece == "Gate":
				var gate := CityGate.new()
				gate.name = "Gate"
				gate.configure()
				gate.basis = frame.scaled(Vector3.ONE * CityGate.MODEL_SCALE)
				root.add_child(gate)
				left = CityGate.LEFT_JOIN * CityGate.MODEL_SCALE
				right = CityGate.RIGHT_JOIN * CityGate.MODEL_SCALE
			else:
				var last := i == rows.size() - 1
				var terrain: String = ground[floori(anchor.z)]
				var extend := last and aim.x > 0 and _open_to_east_edge(terrain, anchor.x)
				var visual := TowerPassage.create(kit.get_node("Tower").mesh, i == 0, last and not extend)
				visual.name = piece
				visual.basis = frame.scaled_local(Vector3(1, 1, TowerPassage.DEPTH_SCALE))
				visual.position = frame.z * TowerPassage.PROJECTION
				root.add_child(visual)
				left = Vector3(-TOWER_SOCKET.x, 0, TOWER_SOCKET.z)
				right = TOWER_SOCKET
				if extend:
					# Follow the tower's axis, cutting the far end flush with the edge.
					var socket := anchor + frame * right
					var edge := socket + aim * ((terrain.length() - socket.x) / aim.x)
					_add_wall(_wall_mesh, _cap_mesh, segment, socket, edge, aim, Vector3.RIGHT, false, true)
			segment.left = anchor + frame * left
			segment.right = anchor + frame * right
			segment.axis = aim
		segments.append(segment)
		result[int(row.source_index)] = root
	kit.free()

	for i in segments.size():
		var segment := segments[i]
		if not segment.piece.is_empty():
			continue
		if i > 0 and not segments[i - 1].piece.is_empty():
			var before := segments[i - 1]
			segment.left = before.right
		if i < segments.size() - 1 and not segments[i + 1].piece.is_empty():
			var after := segments[i + 1]
			segment.right = after.left
	_smooth_approaches(segments)
	for segment in segments:
		if not segment.piece.is_empty():
			continue
		segment.axis = (segment.right - segment.left).normalized()

	for i in segments.size():
		var segment := segments[i]
		var before := segments[maxi(0, i - 1)]
		var after := segments[mini(i + 1, segments.size() - 1)]
		if segment.piece.is_empty():
			var left_normal: Vector3 = before.axis if not before.piece.is_empty() \
				else (before.axis + segment.axis).normalized()
			var right_normal: Vector3 = after.axis if not after.piece.is_empty() \
				else (segment.axis + after.axis).normalized()
			_add_wall(_wall_mesh, _cap_mesh, segment, segment.left, segment.right,
				left_normal, right_normal, i == 0, i == segments.size() - 1)
		elif i > 0 and not before.piece.is_empty():
			_add_wall(_wall_mesh, _cap_mesh, segment, before.right,
				segment.left, before.axis, segment.axis, false, false)
	return result


static func _open_to_east_edge(row: String, tower_x: float) -> bool:
	# Leave towers backed by water or impassable terrain closed.
	if row.length() - tower_x <= TowerPassage.FACE:
		return false
	for x in range(ceili(tower_x), row.length()):
		if row[x] != ".":
			return false
	return true


static func _add_wall(source: Mesh, cap: Mesh, owner: Dictionary, left: Vector3, right: Vector3,
		left_normal: Vector3, right_normal: Vector3, close_left: bool, close_right: bool) -> void:
	var delta := right - left
	if delta.x <= 0.02:
		return
	var axis := delta.normalized()
	# wall_kit_v3 has its high crenellations on local -Z. Turn the
	# complete tile outward, swapping its end planes at the same time.
	var frame := Basis(-axis, Vector3.UP, Vector3(axis.z, 0, -axis.x))
	var to_local := frame.transposed()
	if axis.dot(left_normal) < 0.65:
		left_normal = axis
	if axis.dot(right_normal) < 0.65:
		right_normal = axis
	var visual := MeshInstance3D.new()
	visual.name = "Wall"
	if close_right and owner.piece == "Tower":
		visual.set_meta("beyond_tower", true)
	visual.set_meta("deck_length", delta.length() / CityGate.MODEL_SCALE)
	visual.mesh = WallJoint.fit_tiles(source, cap, delta.length() / CityGate.MODEL_SCALE,
		to_local * -right_normal, to_local * -left_normal, close_right, close_left)
	visual.transform = Transform3D(frame.scaled(Vector3.ONE * CityGate.MODEL_SCALE), right - owner.anchor)
	owner.root.add_child(visual)


static func _smooth_approaches(segments: Array[Dictionary]) -> void:
	# Source anchors near a tower describe its original sprite footprint.
	# Space out the points immediately around the new rigid masonry ends,
	# while leaving the long wall runs and their turns on the recorded line.
	var i := 0
	while i < segments.size():
		if not segments[i].piece.is_empty():
			i += 1
			continue
		var first := i
		while i < segments.size() and segments[i].piece.is_empty():
			i += 1
		var last := i - 1
		var has_left := first > 0
		var has_right := i < segments.size()
		# Begin on the gate's axis. Put the miter between two identical tiles,
		# where both sides have the same cross section even on a sharp turn.
		if first < last and has_left and segments[first - 1].piece == "Gate":
			var joint: Vector3 = segments[first].left + segments[first - 1].axis * GATE_APPROACH
			segments[first].right = joint
			first += 1
			segments[first].left = joint
		if first < last and has_right and segments[i].piece == "Gate":
			var joint: Vector3 = segments[last].right - segments[i].axis * GATE_APPROACH
			segments[last].left = joint
			last -= 1
			segments[last].right = joint
		if has_left and has_right and i - first <= 4:
			_line_up(segments, first, last)
		else:
			if has_left:
				_line_up(segments, first, mini(first + 1, last))
			if has_right:
				_line_up(segments, maxi(first, last - 1), last)


static func _line_up(segments: Array[Dictionary], first: int, last: int) -> void:
	var left: Vector3 = segments[first].left
	var right: Vector3 = segments[last].right
	for i in range(first, last):
		var point := left.lerp(right, float(i - first + 1) / (last - first + 1))
		segments[i].right = point
		segments[i + 1].left = point


static func _point(row: Dictionary) -> Vector3:
	return Vector3(row.at[0], 0, row.at[1])


static func _wall_joints(rows: Array, models: Dictionary) -> Array[Vector3]:
	var joints: Array[Vector3] = []
	for i in rows.size() + 1:
		var a: Dictionary = rows[maxi(0, i - 1)]
		var b: Dictionary = rows[mini(i, rows.size() - 1)]
		var at := _point(a)
		var bt := _point(b)
		var wa := float(String(models[a.model_id].mask_rows[0]).length())
		var wb := float(String(models[b.model_id].mask_rows[0]).length())
		var joint := at.lerp(bt, wa / (wa + wb))
		var slope := -0.5 if a.model_id == "MODEL-050" else 0.5
		if i == 0 or i == rows.size():
			joint += Vector3(1, 0, slope) * wa * (-0.5 if i == 0 else 0.5)
		elif a.model_id in ["MODEL-049", "MODEL-050"] and b.model_id in ["MODEL-049", "MODEL-050"] \
				and a.model_id != b.model_id:
			var x := (at.x + bt.x) * 0.5 + (bt.z - at.z) / (2.0 * slope)
			if x > at.x + 0.2 and x < bt.x - 0.2:
				joint = Vector3(x, 0, at.z + (x - at.x) * slope)
		joints.append(joint)
	return joints
