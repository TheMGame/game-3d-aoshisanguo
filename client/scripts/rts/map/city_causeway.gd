extends RefCounted
## A single cart-width bank against the inner wall. Each bank ends at one
## opening. The wall walk itself carries traffic through the watchtowers.
const Art := preload("res://scripts/rts/map/wall_access_art.gd")
const WallJoint := preload("res://scripts/rts/map/source_wall_joint.gd")
const CityWall := preload("res://scripts/rts/map/city_wall.gd")
const Gate := preload("res://scripts/rts/map/source_city_gate.gd")
const SETBACK := WallJoint.HALF_CROWN * Gate.MODEL_SCALE + Art.EDGE - Art.OVERLAP
const LANDING := 1.65

var root: Node3D
var hits: Array[Dictionary] = []
var heights: Dictionary[Vector2i, float] = {}
var _centers := PackedVector3Array()
var _outward := PackedVector3Array()


func build(wing, region: RtsRegion, wall: CityWall, inside: Vector3, reserved: Dictionary,
		towers: Array[Node3D], from_gate: bool, limit: float) -> bool:
	var length: float = wing.walk.get_baked_length()
	var direction := 1.0 if wing.east == from_gate else -1.0
	# Try the toe nearest the gate first. Leave room for a level turn at
	# the top and for a clear cell in line with the foot at ground level.
	for run: float in [16.0, 13.0, 10.0, 8.0]:
		var room := limit - run - 2 * LANDING
		for shift in range(0, floori(room - 1.5) + 1, 2):
			var start := 1.5 + shift if direction > 0 else length - 1.5 - shift
			wing.landing = start + direction * (run + LANDING)
			if not _align(wing, region, towers, start, direction, run):
				continue
			if _place(wing, region, wall, inside, reserved):
				return true
	return false


func build_short(wing, region: RtsRegion, wall: CityWall, inside: Vector3, reserved: Dictionary,
		towers: Array[Node3D], gate: Gate) -> bool:
	# A gate only a few paces from the last tower has no length for a
	# parallel bank. Swing the foot into the city, clear of the gate lane.
	var sign_x := 1.0 if wing.east else -1.0
	var turn := deg_to_rad(-30.0 * sign_x)
	var length: float = wing.walk.get_baked_length()
	for run: float in [10.0, 8.0, 7.0]:
		for distance: float in [3.6, 3.0, 2.6, 2.0]:
			wing.landing = distance if wing.east else length - distance
			var n: Vector3 = wing.outward(wing.landing)
			var p: Vector3 = wing.point(wing.landing) - n * SETBACK
			if absf(gate.to_local(p).x) < 8.1 or towers.any(func(t): return absf(t.to_local(p).x) < 4.55):
				continue
			var tangent := Vector3.UP.cross(n) * sign_x
			var top := p - tangent * 1.3
			var toe := top - tangent.rotated(Vector3.UP, turn) * run - n * WallJoint.BATTER * Gate.MODEL_SCALE
			if gate.to_local(toe).x * sign_x < 2.1:
				continue
			var side := n.rotated(Vector3.UP, turn)
			_centers = PackedVector3Array([region.ground_position(toe), top, p, p + tangent * 1.3])
			_outward = PackedVector3Array([side, (side + n).normalized(), n, n])
			if _place(wing, region, wall, inside, reserved):
				return true
	return false


func _place(wing, region: RtsRegion, wall: CityWall, inside: Vector3, reserved: Dictionary) -> bool:
	var down := (_centers[0] - _centers[1]).slide(Vector3.UP).normalized()
	var cell := region.world_to_cell(_centers[0] + down * 1.4)
	if not region.is_open(cell) or reserved.has(cell):
		return false
	var base := region.cell_center(cell)
	if wall.is_exterior(base) or region.route(inside, cell).is_empty():
		return false
	var cells := _footprint(region, reserved, cell)
	if cells.is_empty() or cells.has(region.world_to_cell(inside)):
		return false
	for ground in cells:
		region.occupy(Rect2i(ground, Vector2i.ONE), 1)
	# At a tight bend the retaining wall can isolate an open foot.
	if region.route(inside, cell).is_empty():
		for ground in cells:
			region.occupy(Rect2i(ground, Vector2i.ONE), -1)
		return false
	for ground in cells:
		reserved[ground] = true
		heights[ground] = cells[ground]
	reserved[cell] = true
	_install(wing, base)
	return true


func _align(wing, region: RtsRegion, towers: Array[Node3D], start: float, direction: float, run: float) -> bool:
	_centers.clear()
	_outward.clear()
	var steps := ceili(run / 2.0)
	for i in steps + 3:
		var t := minf(1.0, float(i) / steps)
		var at := start + direction * (run * t + LANDING * maxi(0, i - steps))
		var n: Vector3 = wing.outward(at)
		var deck: Vector3 = wing.point(at)
		var p := deck - n * (SETBACK + (1.0 - t) * WallJoint.BATTER * Gate.MODEL_SCALE)
		for tower in towers:
			if i >= steps:
				var opening := tower.to_local(deck)
				if absf(opening.x) < 3.75 and absf(opening.z) < 5.0:
					return false
			var local := tower.to_local(p)
			if absf(local.x) > 5.4 or absf(local.z) > 6.0:
				continue
			# A slope can skirt the rear of a tower. Its level opening
			# must meet a clear section of the curtain wall.
			if i >= steps and absf(local.x) < 3.7:
				return false
			var clearance := 3.55 + Art.EDGE / tower.global_basis.z.length()
			var weight := 1.0 - smoothstep(3.45, 5.4, absf(local.x))
			local.z = lerpf(local.z, minf(local.z, -clearance), weight)
			p = tower.to_global(local)
		p.y = lerpf(region.ground_position(p).y, p.y, t)
		if i > 0:
			# Reject a folded offset at an inside corner. Slide the bank
			# along the wall instead of squeezing or stretching its width.
			var delta := (p - _centers[-1]).slide(Vector3.UP)
			var along := Vector3.UP.cross(n + _outward[-1]).normalized() * direction
			if delta.dot(along) < 0.85 or delta.normalized().dot(along) < 0.90 or n.dot(_outward[-1]) < 0.88:
				return false
		_centers.append(p)
		_outward.append(n)
	return true


func _footprint(region: RtsRegion, reserved: Dictionary, base: Vector2i) -> Dictionary:
	var cells := {}
	for i in range(1, _centers.size()):
		var count := ceili(_centers[i - 1].distance_to(_centers[i]) * 2.5)
		for j in count + 1:
			var t := float(j) / count
			var mid := _centers[i - 1].lerp(_centers[i], t)
			var n := _outward[i - 1].lerp(_outward[i], t)
			var across := ceili(Art.WIDTH / 0.5)
			for x in across + 1:
				var offset := lerpf(-Art.EDGE, Art.EDGE, float(x) / across)
				var cell := region.world_to_cell(mid + n * offset)
				if cell == base or not region.playable_cells.has_point(cell):
					continue
				# The inner edge deliberately overlaps the battered wall base.
				if reserved.has(cell):
					continue
				if not region.is_open(cell) and offset <= Art.TRACK:
					return {}
				# The ground is solid, but an arrow can clear the sloping
				# bank and the raised coping on its city-facing edge.
				cells[cell] = maxf(cells.get(cell, 0.0), mid.y + 0.56)
	return cells


func _install(wing, base: Vector3) -> void:
	var holder: Node3D = wing.spans.front().mesh.get_parent()
	var nearest := INF
	for span in wing.spans:
		var at: Node3D = span.mesh.get_parent()
		var d := at.global_position.distance_squared_to(_centers[-2])
		if d < nearest:
			nearest = d
			holder = at
	root = Node3D.new()
	root.name = "InnerCauseway"
	holder.add_child(root)
	var local := PackedVector3Array()
	for i in _centers.size():
		local.append(root.to_local(_centers[i]))
		if i == 0:
			continue
		var diff := _centers[i] - _centers[i - 1]
		var along := diff.normalized()
		var across := Vector3.UP.cross(along).normalized()
		var frame := Transform3D(Basis(across, along.cross(across), along), _centers[i - 1])
		var box := AABB(Vector3(-Art.EDGE, -0.1, 0), Vector3(Art.WIDTH, 0.35, diff.length()))
		hits.append({"frame": frame, "box": box})
	Art.add_causeway(root, local, _outward)
	wing.foot = base
	wing.ramp.add_point(base)
	for j in _centers.size() - 1:
		wing.ramp.add_point(_centers[j] + _outward[j] * Art.TRACK)
	wing.ramp.add_point(wing.point(wing.landing))
	for span in wing.spans:
		WallJoint.open_landing(span.mesh, _centers[-2], _outward[-2], LANDING - 0.1)
