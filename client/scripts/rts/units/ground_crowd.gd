extends RefCounted
## One index per map. A bucket covers two tiles, so even two siege engines
## moving in opposite directions can only touch within the nine neighbours.
## Buckets store indices, never physics bodies or changes to the shared A* grid.

const NONE := Vector2i(-1, -1)
const EPS := 0.00001
const TURN_TICKS := 3
const RETRY_TICKS := 18
const BUCKET_SIZE := 2.0
const MAX_RADIUS := 0.70
const FORMATION_TOLERANCE := 3.5

var _stride := 0
var _rows := 0
var _offsets := PackedInt32Array()
var _heads := PackedInt32Array()
var _next := PackedInt32Array()
var _starts := PackedVector2Array()
var _members: Array[RtsUnit] = []
var _slots: Dictionary[Vector2i, RtsUnit] = {}
var _near: Array[RtsUnit] = []
var _settle: Array[RtsUnit] = []
var _tick := 0
var _detours := 0


func begin_step(bounds: Rect2i) -> void:
	_tick += 1
	if _stride == 0:
		# Empty padding removes the nine bounds checks at the map edges.
		_stride = (bounds.end.x + 1) / 2 + 2
		_rows = (bounds.end.y + 1) / 2 + 2
		_heads.resize(_stride * _rows)
		_offsets = PackedInt32Array([-_stride - 1, -_stride, -_stride + 1, -1, 0, 1, _stride - 1, _stride, _stride + 1])
	_heads.fill(-1)
	_members.clear()
	_slots.clear()
	_settle.clear()
	_detours = 0


func _key(x: float, z: float) -> int:
	return clampi(floori(x / BUCKET_SIZE) + 1, 1, _stride - 2) + _stride * clampi(floori(z / BUCKET_SIZE) + 1, 1, _rows - 2)


func add(unit: RtsUnit) -> void:
	if _stride == 0:
		return
	var at := unit.position
	var key := _key(at.x, at.z)
	var i := _members.size()
	if i == _next.size():
		_next.resize(maxi(32, i * 2))
		_starts.resize(_next.size())
	_starts[i] = Vector2(at.x, at.z)
	_next[i] = _heads[key]
	_heads[key] = i
	_members.append(unit)
	if unit.crowd_phase < 0:
		unit.crowd_phase = i % TURN_TICKS
	var radius := unit.collision_radius()
	if unit.crowd_radius != radius:
		unit.crowd_radius = radius
		unit.crowd_comfort = unit.comfort_radius()
		unit.crowd_last = Vector2.INF
	if unit.crowd_clock != _tick - 1:
		unit.crowd_motion = Vector2.ZERO
	if unit.move_slot != NONE:
		_slots[unit.move_slot] = unit
	# Spawn, return from an interior, legacy save or an external teleport.
	# Ordinary route steps already checked their endpoints.
	if not unit.crowd_last.is_equal_approx(_starts[i]):
		_settle.append(unit)


func _collect(unit: RtsUnit, at: Vector2, radius := BUCKET_SIZE, marching := Vector2.ZERO, contact := INF) -> void:
	_near.clear()
	var key := _key(at.x, at.y)
	var limit := radius * radius
	for offset: int in _offsets:
		var i := _heads[key + offset]
		while i >= 0:
			var dist := at.distance_squared_to(_starts[i])
			if dist < limit:
				var other := _members[i]
				# Identical strides cannot close the gap. Always retain the
				# hard-contact band even when a neighbour is marching in sync.
				if other != unit and (dist <= contact or other.crowd_motion != marching) \
						and other.map_index == unit.map_index and other.on_ground():
					_near.append(other)
			i = _next[i]


func is_free(unit: RtsUnit, point: Vector3, ignore: RtsUnit = null) -> bool:
	if _members.is_empty():
		return true
	var key := _key(point.x, point.z)
	var here := Vector2(point.x, point.z)
	var radius := unit.collision_radius()
	for offset: int in _offsets:
		var i := _heads[key + offset]
		while i >= 0:
			var other := _members[i]
			i = _next[i]
			if other == unit or other == ignore or other.map_index != unit.map_index:
				continue
			var p := other.position
			var gap := radius + other.crowd_radius
			if here.distance_squared_to(Vector2(p.x, p.z)) < gap * gap - EPS and other.on_ground():
				return false
	return true


# The formation or rally supplies a preferred cell. Only resolve conflicts once,
# without changing the original queued command or a gate/work contact.
func destination(unit: RtsUnit, region: RtsRegion, preferred: Vector2i) -> Vector2i:
	if unit.move_slot != NONE and region.is_open(unit.move_slot) and _slots.get(unit.move_slot) == unit:
		return unit.move_slot
	var chosen := preferred if _available(unit, preferred) else _rally_slot(unit, region, preferred)
	unit.move_slot = chosen
	_slots[chosen] = unit
	return chosen


func _rally_slot(unit: RtsUnit, region: RtsRegion, preferred: Vector2i) -> Vector2i:
	var origin := Vector2(unit.position.x - 0.5, unit.position.z - 0.5)
	var candidates: Array[Vector2i] = []
	for ring in range(1, 12):
		for y in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring:
					continue
				var cell := preferred + Vector2i(x, y)
				if region.is_open(cell) and _available(unit, cell):
					candidates.append(cell)
		# Try A* only for the nearest free cell. Keep y/x order on ties,
		# including when a sealed pocket forces us to try the next cell.
		while not candidates.is_empty():
			var best := INF
			var nearest := 0
			for i in candidates.size():
				var distance := Vector2(candidates[i]).distance_squared_to(origin)
				if distance < best:
					best = distance
					nearest = i
			var goal: Vector2i = candidates.pop_at(nearest)
			if not region.route(unit.position, goal).is_empty():
				return goal
	return preferred


func _available(unit: RtsUnit, cell: Vector2i) -> bool:
	if _slots.has(cell) and _slots[cell] != unit:
		return false
	var at := Vector2(cell) + Vector2.ONE * 0.5
	_collect(unit, at)
	for other in _near:
		if other.orders.is_empty() or other.approach_goal == cell or other.transient_target != null:
			var p := other.position
			var gap := unit.crowd_radius + other.crowd_radius
			if at.distance_squared_to(Vector2(p.x, p.z)) < gap * gap:
				return false
	for y in range(-1, 2):
		for x in range(-1, 2):
			var other: RtsUnit = _slots.get(cell + Vector2i(x, y))
			if other != null and other != unit:
				var gap := unit.crowd_radius + other.crowd_radius
				if x*x + y*y < gap * gap:
					return false
	return true


func settle(region: RtsRegion) -> void:
	for unit in _settle:
		var at := Vector2(unit.position.x, unit.position.z)
		unit.crowd_last = at
		if unit.clearing_site != null:
			continue
		_collect(unit, at)
		for other in _near:
			var away := at - Vector2(other.position.x, other.position.z)
			var gap := unit.crowd_radius + other.crowd_radius
			if away.length_squared() >= gap * gap - EPS:
				continue
			unit.crowd_last = Vector2.INF
			if not unit.orders.is_empty() and other.orders.is_empty():
				other.crowd_last = Vector2.INF
				continue
			# Coincident legacy positions have no normal. Stable insertion
			# order makes the second mover take the opposite direction.
			var normal := Vector2.RIGHT if away.is_zero_approx() else away.normalized()
			var amount := minf(0.08, gap - away.length() + EPS)
			for angle in [0.0, PI/3, -PI/3, PI/2, -PI/2, PI]:
				var to := at + normal.rotated(angle) * amount
				if not _clear_step(region, at, to):
					continue
				if _opens_gap(at, to, unit):
					unit.position = region.surface_position(Vector3(to.x, 0, to.y))
					break
			break


func _opens_gap(at: Vector2, to: Vector2, unit: RtsUnit) -> bool:
	for other in _near:
		var center := Vector2(other.position.x, other.position.z)
		var gap := unit.crowd_radius + other.crowd_radius
		if to.distance_squared_to(center) < minf(gap * gap, at.distance_squared_to(center) + EPS):
			return false
	return true


func pass_waypoint(unit: RtsUnit, region: RtsRegion) -> void:
	var at := Vector2(unit.position.x, unit.position.z)
	var via := Vector2(unit._route[unit._index]) + Vector2.ONE * 0.5
	var next := Vector2(unit._route[unit._index + 1]) + Vector2.ONE * 0.5
	if at.distance_squared_to(via) > 1.5 or at.distance_squared_to(next) > 3.24:
		return
	var mid := at.lerp(next, 0.5)
	if _clear_step(region, at, mid) and _clear_step(region, mid, next):
		unit._index += 1
		unit.crowd_ticks = 0


# A group move may stop on the near side of a packed friendly formation.
# Never accept a work contact, a transit waypoint or a target across a wall.
func at_formation(unit: RtsUnit, region: RtsRegion) -> bool:
	if unit.move_slot == NONE or unit.move_slot != unit._goal or unit.orders.size() != 1 \
			or unit.orders[0].kind != RtsOrder.Kind.MOVE or unit.orders[0].passing_gate:
		return false
	var goal := unit._goal
	var at := Vector2(unit.position.x, unit.position.z)
	# Another member may already have occupied this unit's approach to a
	# far-side slot. Also consider the near edge of the clicked tile.
	if at.distance_to(Vector2(goal) + Vector2.ONE * 0.5) > FORMATION_TOLERANCE:
		goal = region.world_to_cell(unit.orders[0].point)
		var edge := at.clamp(Vector2(goal), Vector2(goal + Vector2i.ONE))
		if not region.is_open(goal) or at.distance_to(edge) > FORMATION_TOLERANCE:
			return false
	if not region.clear_shot(unit.position, region.cell_center(goal), Rect2i(goal, Vector2i.ONE)):
		return false
	_collect(unit, at)
	var allies := 0
	for other in _near:
		if other.side == unit.side and (other.move_slot != NONE or other.orders.is_empty()):
			allies += 1
	return allies >= 3 and is_free(unit, unit.position)


# Find a short connection back to the existing route. Dynamic obstacles never
# modify the shared path grid. Bound the work per map even in a large jam.
func detour(unit: RtsUnit, region: RtsRegion) -> void:
	if _detours >= 2:
		return
	_detours += 1
	unit.crowd_stuck = 0
	unit.crowd_ticks = 0
	var start := region.world_to_cell(unit.position)
	var at := Vector2(unit.position.x, unit.position.z)
	var center := Vector2(start) + Vector2.ONE * 0.5
	var tail: Dictionary[Vector2i, int] = {}
	for i in range(unit._index, mini(unit._index + 6, unit._route.size())):
		tail[unit._route[i]] = i
	var frontier: Array[Vector2i] = [start]
	var parent: Dictionary[Vector2i, Vector2i] = {start: start}
	var cursor := 0
	while cursor < frontier.size() and cursor < 48:
		var cell := frontier[cursor]
		cursor += 1
		for direction: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var next := cell + direction
			var p := Vector2(next) + Vector2.ONE * 0.5
			if parent.has(next) or not region.is_open(next) or not is_free(unit, Vector3(p.x, 0, p.y)):
				continue
			if not _clear_step(region, Vector2(cell) + Vector2.ONE * 0.5, p):
				continue
			parent[next] = cell
			if tail.has(next):
				var path: Array[Vector2i] = unit._route.slice(tail[next])
				while parent[next] != start:
					next = parent[next]
					path.push_front(next)
				# After a sidestep the direct diagonal to the next cell can
				# cut through a wall. Recover the current centre first.
				if not _clear_step(region, at, Vector2(next) + Vector2.ONE * 0.5) and _clear_step(region, at, center):
					path.push_front(start)
				unit._route = path
				unit._index = 0
				unit.crowd_side = 0.0
				return
			frontier.append(next)


func make_room(unit: RtsUnit, region: RtsRegion, point: Vector3) -> void:
	var at := Vector2(unit.position.x, unit.position.z)
	var forward := at.direction_to(Vector2(point.x, point.z))
	_collect(unit, at)
	if unit.crowd_radius == 0.0:
		unit.crowd_radius = unit.collision_radius()
		unit.crowd_comfort = unit.comfort_radius()
	_make_room(unit, region, at, Vector2.DOWN if forward.is_zero_approx() else forward)


func _make_room(unit: RtsUnit, region: RtsRegion, at: Vector2, forward: Vector2) -> void:
	for other in _near:
		if other.side != unit.side or (not other.orders.is_empty() and other.work_retry_at <= 0.0) or other.assigned != null \
				or other.transient_target != null or other.clearing_site != null or other.crowd_clock == _tick:
			continue
		var offset := Vector2(other.position.x, other.position.z) - at
		if offset.dot(forward) < 0.0 or offset.length() > unit.crowd_radius + other.crowd_radius + 0.3:
			continue
		var across := Vector2(-forward.y, forward.x)
		if across.dot(offset) < 0.0:
			across = -across
		var here := at + offset
		for dir: Vector2 in [across, -across, forward, Vector2(signf(forward.x), 0), Vector2(0, signf(forward.y))]:
			# A descending cart isn't in the ground index yet. A blocked
			# sidestep mustn't send the bystander back under its wheels.
			if unit.wall_lane >= 0 and dir.dot(offset) < -EPS:
				continue
			if dir.is_zero_approx() or not _clear_step(region, here, here + dir * 0.55):
				continue
			var to := here + dir * minf(0.06, other.travel_speed() * 0.024)
			var point := Vector3(to.x, 0, to.y)
			if _clear_step(region, here, to) and is_free(other, point):
				other.position = region.surface_position(point)
				other.crowd_last = to
				other.crowd_motion = to - here
				other.crowd_clock = _tick
				break


# Only deviations from an approved route need these extra tests. Check both
# corners of diagonal steps and the actual rotated walls on the arch floor.
static func _clear_step(region: RtsRegion, a: Vector2, b: Vector2) -> bool:
	var start := Vector2i(a.floor())
	var end := Vector2i(b.floor())
	if not region.is_open(end):
		return false
	if start.x != end.x and start.y != end.y and (not region.is_open(Vector2i(start.x, end.y)) \
			or not region.is_open(Vector2i(end.x, start.y))):
		return false
	for entrance in region.building_entrances:
		var bounds: Rect2i = region._preview_profiles.get(entrance, region.playable_cells)
		if (bounds.has_point(start) or bounds.has_point(end)) and entrance.blocks_segment(Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y)):
			return false
	return true


func _steer(unit: RtsUnit, at: Vector2, forward: Vector2, stride: float) -> float:
	if unit._index == unit._route.size() - 1 and at.distance_squared_to(Vector2(unit._goal) + Vector2.ONE * 0.5) < 0.5:
		return 0.0
	var right := Vector2(-forward.y, forward.x)
	var nearest := INF
	var turn := 0.0
	for other in _near:
		if other == unit.contact_target:
			continue
		var offset := Vector2(other.position.x, other.position.z) - at
		var ahead := offset.dot(forward)
		if ahead < 0.01 or ahead >= nearest:
			continue
		var speed := stride - other.crowd_motion.dot(forward)
		var space := unit.crowd_comfort + other.crowd_comfort
		if speed <= 0.001 or ahead > space + speed * 6.0:
			continue
		var across := offset.dot(right)
		if absf(across) >= space:
			continue
		nearest = ahead
		var side := -signf(across) if absf(across) > 0.09 else 1.0
		if unit.crowd_side != 0.0 and absf(across) < 0.20:
			side = unit.crowd_side
		turn = side * clampf((space - absf(across)) / maxf(0.25, ahead), 0.0, 0.85)
	return turn


# Restrict the step to the nearest contact along its segment. Even when an
# old save starts overlapped, moving apart is always permitted.
func _clip(unit: RtsUnit, at: Vector2, motion: Vector2) -> Vector2:
	var length2 := motion.length_squared()
	var fraction := 1.0
	for other in _near:
		var offset := Vector2(other.position.x, other.position.z) - at
		var dot := offset.dot(motion)
		if dot <= 0.0:
			continue
		var gap := unit.crowd_radius + other.crowd_radius
		var c := offset.length_squared() - gap * gap
		if c >= 2.0 * dot:
			continue
		var disc := dot * dot - length2 * c
		if disc > 0.0:
			var t := maxf(0.0, c) / (dot + sqrt(disc))
			if t < fraction:
				fraction = t
	return motion * fraction


func motion(unit: RtsUnit, region: RtsRegion, at: Vector2, requested: Vector2) -> Vector2:
	unit.crowd_clock = _tick
	unit.crowd_motion = requested
	unit.crowd_last = at + requested
	if _members.size() <= 1 or requested.is_zero_approx():
		return requested
	# Between steering updates only collect potential hard contacts. Leave
	# room for the other body's movement since the start of this fixed step.
	var stride := requested.length()
	var scan := unit.crowd_ticks <= 1
	var contact := unit.crowd_radius + MAX_RADIUS + stride + 0.25
	if scan:
		# Steer immediately on a new segment, then spread simultaneous
		# orders across the next three steps. Never stagger hard contacts.
		unit.crowd_ticks = TURN_TICKS - (_tick + unit.crowd_phase) % TURN_TICKS
		unit.crowd_turn = 0.0
		_collect(unit, at, BUCKET_SIZE, requested, contact * contact)
	else:
		unit.crowd_ticks -= 1
		_collect(unit, at, contact)
	if _near.is_empty() and unit.crowd_side == 0.0:
		unit.crowd_stuck = 0
		return requested
	var forward := requested / stride
	var right := Vector2(-forward.y, forward.x)
	if scan:
		unit.crowd_turn = _steer(unit, at, forward, stride)
	var step := requested
	if not is_zero_approx(unit.crowd_turn):
		var turn := unit.crowd_turn
		step = (forward * sqrt(1.0 - turn * turn) + right * turn) * stride
		if not _clear_step(region, at, at + step):
			step = requested
		else:
			unit.crowd_side = signf(turn)
	step = _clip(unit, at, step)
	if unit.crowd_side != 0.0 and not _clear_step(region, at, at + step):
		# A detour can meet the inside corner of a narrow lane. Slide along
		# the free axis until the centre line of the route is reachable.
		step = Vector2.ZERO
		for axis: Vector2 in [Vector2(requested.x, 0), Vector2(0, requested.y)]:
			if _clear_step(region, at, at + axis) and axis.length_squared() > step.length_squared():
				step = _clip(unit, at, axis)
	if step.length_squared() < stride * stride * 0.16:
		_make_room(unit, region, at, forward)
		# A neighbour yielded to the requested direction, which can cross
		# the previously clipped, angled step. Check against its new centre.
		step = _clip(unit, at, step)
		# Slide along contact instead of pushing through a stationary worker
		# or displacing an enemy. Prefer passing on the right, then try left.
		var side := unit.crowd_side if unit.crowd_side != 0.0 else 1.0
		for sign_value in [side, -side]:
			var slide := _clip(unit, at, right * stride * sign_value)
			if slide.length_squared() >= stride * stride * 0.36 and _clear_step(region, at, at + slide):
				step = slide
				unit.crowd_side = sign_value
				break
	unit.crowd_motion = step
	unit.crowd_last = at + step
	if step.dot(forward) < stride * 0.35:
		unit.crowd_stuck += 1
	else:
		unit.crowd_stuck = maxi(0, unit.crowd_stuck - 1)
	return step
