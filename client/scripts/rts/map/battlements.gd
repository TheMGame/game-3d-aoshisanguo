extends RefCounted
## Wall walks use the actual masonry joints. The ground grid remains closed
## across the wall, including below a unit that is moving along its top.

const Access := preload("res://scripts/rts/map/wall_access_art.gd")
const Causeway := preload("res://scripts/rts/map/city_causeway.gd")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const CityWall := preload("res://scripts/rts/map/city_wall.gd")
const WallJoint := preload("res://scripts/rts/map/source_wall_joint.gd")
const TowerPassage := preload("res://scripts/rts/map/tower_passage.gd")
# Local measurements of wall_kit_v3, before the wall's 1.08 scale.
# The pavers crown at 5.33 and the inner coping at 5.87.
const DECK := WallJoint.DECK
const HALF_WIDTH := WallJoint.HALF_CROWN
const POST_SPACING := 1.78
# The centre row holds defenders, with room either side for a passing cart.
const PASS_OFFSET := 1.45

# Each entrance has its own ramp and nearby posts. Entrances along one
# side of the gate share a continuous walk and the same offset coordinates.
class Wing:
	var east: bool
	var walk := Curve3D.new()
	var ramp := Curve3D.new()
	var spans: Array[Dictionary] = []
	var towers: Array[Node3D] = []
	var landing := 0.0
	var slots := PackedFloat32Array()
	var foot: Vector3

	func outward(at: float) -> Vector3:
		var tangent := walk.sample_baked(minf(walk.get_baked_length(), at + 1.4)) - walk.sample_baked(maxf(0.0, at - 1.4))
		return Vector3(-tangent.z, 0, tangent.x).normalized()

	func point(offset: float) -> Vector3:
		if offset >= 0.0:
			return walk.sample_baked(offset)
		return ramp.sample_baked(maxf(0.0, ramp.get_baked_length() + offset))

	func passing_point(at: float, side: float) -> Vector3:
		var center := point(at)
		if side == 0.0:
			return center
		var lane := center + outward(at) * (side * PASS_OFFSET)
		# The socket is inside the tower. On bends guide both lanes into
		# the arch before the wall begins to turn. Two carts need 1.4 m.
		for tower in towers:
			var local := tower.to_local(lane)
			if absf(local.x) >= 6.1 or absf(local.z) >= 6.0:
				continue
			var z := (tower.to_local(center).z - TowerPassage.CENTER) * TowerPassage.DEPTH_SCALE
			var approach := lerpf(5.1, 6.1, smoothstep(0.45, 1.5, absf(z)))
			local.z = TowerPassage.CENTER + (clampf(z, -0.85, 0.85) + side * 0.8) / TowerPassage.DEPTH_SCALE
			return tower.to_global(local).lerp(lane, smoothstep(3.5, approach, absf(local.x)))
		return lane


var banners: Array[MeshInstance3D] = []
var wings: Array[Wing] = []
var towers: Array[Node3D] = []
var ramp_heights: Dictionary[Vector2i, float] = {}
var _game: RtsMatch
var _region: RtsRegion
var _gate: CityGate
var _inside: Vector3
var _wall: CityWall
var _hits: Array[Dictionary] = []
var _reserved_ground: Dictionary[Vector2i, bool] = {}
var _masonry: Dictionary[Vector2i, bool] = {}
var _traffic_time := -1.0
var _traffic: Array[RtsUnit] = []


func refresh_banners() -> void:
	var color := _game.city_color(_gate.map_index)
	for flag in banners:
		Access.set_banner_color(flag, color)


func _init(game: RtsMatch, gate: CityGate, wall: CityWall, inside: Vector3) -> void:
	_game = game
	_gate = gate
	_inside = inside
	_wall = wall
	_region = game.maps[gate.map_index]
	# Between the gatehouse and the first separate wall tile the right
	# shoulder is part of the gate model itself.
	_block_ground(gate, Rect2(7.0, -WallJoint.HALF_BASE, CityGate.RIGHT_JOIN.x - 7.0, 2 * WallJoint.HALF_BASE), true)
	var spans: Array[Dictionary] = []
	var color := game.city_color(gate.map_index)
	for root in _region.placements.get_children():
		var mesh := root.get_node_or_null("Wall") as MeshInstance3D
		if mesh != null and mesh.has_meta("deck_length"):
			var length: float = mesh.get_meta("deck_length")
			# The angled cut at the map edge can reach past the centre of the end face.
			var start := mesh.get_aabb().position.x if mesh.has_meta("beyond_tower") else 0.0
			spans.append({"mesh": mesh, "start": start, "a": mesh.to_global(Vector3(length, DECK, 0)),
					"b": mesh.to_global(Vector3(0, DECK, 0))})
			_block_ground(mesh, Rect2(start - 0.1, -WallJoint.HALF_BASE, length - start + 0.2, 2 * WallJoint.HALF_BASE), true)
		var tower := root.get_node_or_null("Tower") as Node3D
		if tower != null:
			towers.append(tower)
			banners.append(Access.add_banner(root, Vector3(0, TowerPassage.ROOF_Y, 0), color))
			_block_ground(tower, Rect2(-3.18, -3.35, 6.36, 7.9))
	spans.sort_custom(func(a, b): return a.a.x < b.a.x)
	for east in [false, true]:
		var side := spans.filter(func(s): return (s.a.x > gate.global_position.x) == east)
		if not side.is_empty():
			_build_side(side, east, color)
	for tower in towers:
		_add_hit(tower, tower.global_transform, AABB(Vector3(-3.25, 0, -3.4), Vector3(6.5, TowerPassage.HEIGHT, 7.9)), -1)


func _block_ground(mesh: Node3D, footprint: Rect2, low_wall := false) -> void:
	var transform := mesh.global_transform
	var box := transform * AABB(Vector3(footprint.position.x, 0, footprint.position.y),
			Vector3(footprint.size.x, 1, footprint.size.y))
	var first := _region.world_to_cell(box.position)
	var end := _region.world_to_cell(box.end)
	var inv := transform.affine_inverse()
	for z in range(first.y, end.y + 1):
		for x in range(first.x, end.x + 1):
			var cell := Vector2i(x, z)
			if not _region.playable_cells.has_point(cell):
				continue
			var local: Vector3 = inv * Vector3(x + 0.5, 0, z + 0.5)
			if footprint.has_point(Vector2(local.x, local.z)):
				_region.occupy(Rect2i(cell, Vector2i.ONE), 1)
				_reserved_ground[cell] = true
				if low_wall:
					_masonry[cell] = true


func clear_shot(top: Vector3, ground: Vector3) -> bool:
	# Skip only the continuous strip below this shooter. An oblique shot
	# travels farther over the deck than a perpendicular shot does.
	var end := _region.world_to_cell(ground)
	var steps := ceili(top.distance_to(ground) * 3.0)
	var above_wall := true
	for i in range(1, steps):
		var cell := _region.world_to_cell(top.lerp(ground, float(i) / steps))
		if cell == end:
			break
		if above_wall and _masonry.has(cell):
			continue
		above_wall = false
		if not _region.is_open(cell):
			return false
	return true


func _build_side(spans: Array[Dictionary], east: bool, color: Color) -> void:
	var walk := Curve3D.new()
	if east:
		# The last two metres of the right shoulder belong to gate.glb.
		walk.add_point(_gate.to_global(Vector3(CityGate.RIGHT_WALK_X, DECK, 0)))
	var extension := {}
	for span in spans:
		# Site the ramps between the original towers, before extending the walk to the edge.
		if span.mesh.has_meta("beyond_tower"):
			extension = span
			continue
		# A gap between consecutive sockets is the floor of a watchtower.
		if walk.point_count == 0 or walk.get_point_position(walk.point_count - 1).distance_to(span.a) > 0.1:
			walk.add_point(span.a)
		walk.add_point(span.b)
	var length := walk.get_baked_length()
	var entries: Array[Wing] = []
	var limit := length
	for from_gate in [true, false]:
		var wing := Wing.new()
		wing.spans = spans
		wing.towers = towers
		wing.walk = walk
		wing.east = east
		var road := Causeway.new()
		if not road.build(wing, _region, _wall, _inside, _reserved_ground, towers, from_gate, limit):
			if from_gate or not entries.is_empty() or not road.build_short(wing, _region, _wall, _inside, _reserved_ground, towers, _gate):
				continue
		ramp_heights.merge(road.heights)
		for hit in road.hits:
			_add_hit(road.root, hit.frame, hit.box, wings.size(), true)
		if entries.is_empty():
			for span in spans:
				var mesh: Node3D = span.mesh
				var size := Vector3(mesh.get_meta("deck_length") - span.start, DECK + 0.65, HALF_WIDTH * 2)
				_add_hit(mesh, mesh.global_transform, AABB(Vector3(span.start, 0, -HALF_WIDTH), size), wings.size())
			if east:
				_add_hit(spans[0].mesh, _gate.global_transform, AABB(Vector3(CityGate.RIGHT_WALK_X, 0, -HALF_WIDTH),
						Vector3(CityGate.RIGHT_JOIN.x - CityGate.RIGHT_WALK_X, DECK + 0.65, HALF_WIDTH * 2)), wings.size())
		wings.append(wing)
		entries.append(wing)
		# Keep the second bank beyond the first level landing.
		limit = (length - wing.landing if east else wing.landing) - Causeway.LANDING - 1.0
	if entries.is_empty():
		return
	if not extension.is_empty():
		walk.add_point(extension.a)
		walk.add_point(extension.b)
		length = walk.get_baked_length()
	var previous := -INF
	for i in floori(length / POST_SPACING):
		var from_gate := (i + 0.5) * POST_SPACING
		var at := from_gate if east else length - from_gate
		var point := walk.sample_baked(at)
		if not _region.playable_cells.has_point(_region.world_to_cell(point)):
			continue
		if towers.any(func(t): return absf(t.to_local(point).x) < 4.25 and absf(t.to_local(point).z) < 5.5):
			continue
		if absf(_gate.to_local(point).x) < 7.6:
			continue
		var near := entries[0]
		for entry in entries:
			if absf(entry.landing - at) < absf(near.landing - at):
				near = entry
		if absf(at - near.landing) < PASS_OFFSET or not _can_pass_post(near, at):
			continue
		near.slots.append(at)
		if from_gate - previous < 17.0 or absf(at - near.landing) < 3.0:
			continue
		point -= near.outward(at) * (2.04 + WallJoint.EXTRA_DECK * CityGate.MODEL_SCALE)
		point.y += 0.54
		if towers.any(func(t): return (t.global_position - point).slide(Vector3.UP).length() < 8.0):
			continue
		var root := _nearest_root(spans, point)
		banners.append(Access.add_banner(root, root.to_local(point), color))
		previous = from_gate


func _can_pass_post(wing: Wing, at: float) -> bool:
	# At a corner a cart starts turning before reaching the arch. Do not
	# park a defender in the part of the deck swept by that turn.
	var post := wing.point(at)
	if not wing.towers.any(func(t): return t.global_position.distance_squared_to(post) < 13.0 * 13.0):
		return true
	for side: float in [-1.0, 1.0]:
		for i in range(-10, 11):
			var offset := clampf(at + i * 0.25, 0.0, wing.walk.get_baked_length())
			if wing.passing_point(offset, side).distance_squared_to(post) < 1.405 * 1.405:
				return false
	return true


func _nearest_root(spans: Array[Dictionary], point: Vector3) -> Node3D:
	var root: Node3D
	var distance := INF
	for span in spans:
		var candidate: Node3D = span.mesh.get_parent()
		var d := candidate.global_position.distance_squared_to(point)
		if d < distance:
			distance = d
			root = candidate
	return root


func _add_hit(node: Node3D, frame: Transform3D, box: AABB, lane: int, ramp := false) -> void:
	node.set_meta("wall_walk", true)
	_hits.append({"node": node, "inverse": frame.affine_inverse(), "box": box, "lane": lane, "ramp": ramp})


func pick(origin: Vector3, direction: Vector3) -> Dictionary:
	var result := {}
	var depth := INF
	for item in _hits:
		if not item.node.is_visible_in_tree():
			continue
		var inv: Transform3D = item.inverse
		var hit: Variant = item.box.intersects_ray(inv * origin, inv.basis * direction)
		if not hit is Vector3:
			continue
		var world: Vector3 = inv.affine_inverse() * hit
		var distance := world.distance_squared_to(origin)
		if distance >= depth or not _region.is_explored(world):
			continue
		var lane: int = item.lane
		if lane == -1:
			var nearest := 8.0
			for i in wings.size():
				var d := wings[i].walk.get_closest_point(world).distance_to(world)
				if d < nearest:
					nearest = d
					lane = i
			if lane == -1:
				continue
		var point := wings[lane].walk.get_closest_point(world)
		if item.ramp:
			point = wings[lane].point(wings[lane].landing)
		# Keep the exact pointer hit for the move ring, independent of
		# the station we will reserve along the centre of the walk.
		result = {"node": item.node, "point": point, "surface": world, "lane": lane, "ramp": item.ramp}
		depth = distance
	return result


func blocks_site(area: Rect2i, blocked: Dictionary) -> bool:
	var overlap := false
	for cell in _reserved_ground:
		if area.has_point(cell):
			blocked[cell] = true
			overlap = true
	return overlap


func eligible(unit: RtsUnit) -> bool:
	return unit.map_index == _gate.map_index and unit.side == _gate.side and unit.side >= 0 \
			and unit.alive and not unit.in_training and unit.garrison_gate == null and unit.kind in RtsUnit.MILITARY


func restore_legacy(unit: RtsUnit) -> void:
	# Old lane numbers referred to pieces of wall separated by towers.
	# Recover their world position before interpreting any pending orders.
	if unit.on_wall():
		var best := INF
		for i in wings.size():
			var wing := wings[i]
			var at := wing.walk.get_closest_offset(unit.position)
			var d := wing.point(at).distance_to(unit.position) + 0.01 * absf(at - wing.landing)
			if d < best:
				best = d
				unit.wall_lane = i
				unit.wall_offset = at
	elif unit.wall_lane >= 0:
		# The old high terrace may now be empty air. Resume the order from
		# a free ground cell beside the nearest surviving entrance.
		var foot := _inside
		var best := INF
		for entry in wings:
			var d := unit.position.distance_squared_to(entry.foot)
			if d < best:
				best = d
				foot = entry.foot
		unit.wall_lane = -1
		unit.wall_offset = 0.0
		unit.position = foot
		unit.rotation.x = 0.0
		var free := _game.rally_slot(unit, foot, 0)
		if _region.is_open(free):
			unit.position = _region.cell_center(free)
		unit.reset_path()
	for order in unit.orders:
		if order.kind != RtsOrder.Kind.WALL:
			continue
		order.option = ""
		if not assign(unit, order):
			order.option = "-1"
		if order == unit.orders[0] and not order.passing_gate:
			unit.reset_path()


func assign(unit: RtsUnit, order: RtsOrder) -> bool:
	if not eligible(unit) or not order.point.is_finite():
		return false
	var lane := -1
	var best := 1.0
	for i in wings.size():
		var distance := wings[i].walk.get_closest_point(order.point).distance_to(order.point)
		if distance < best:
			lane = i
			best = distance
	if lane < 0:
		return false
	var east := wings[lane].east
	var taken: Array[Vector3] = []
	for other in _game.units:
		if other == unit or not other.alive or other.map_index != unit.map_index:
			continue
		if other.on_wall():
			taken.append(other.position)
		for pending in other.orders:
			if pending.kind == RtsOrder.Kind.WALL and pending.map_index == unit.map_index:
				taken.append(pending.point)
	var goal := Vector3.INF
	best = INF
	# Fill the clicked stretch first. Across a wide arch the Euclidean
	# nearest free slot can be on the wrong side of the tower.
	var left := -INF
	var right := INF
	for tower in wings[lane].towers:
		var x := tower.global_position.x
		if x < order.point.x:
			left = maxf(left, x)
		else:
			right = minf(right, x)
	var local := false
	for i in wings.size():
		var wing := wings[i]
		if wing.east != east:
			continue
		for offset in wing.slots:
			var slot := wing.point(offset)
			var d := slot.distance_squared_to(order.point)
			var same := slot.x > left and slot.x < right
			if (local and not same) or (local == same and d >= best):
				continue
			if taken.any(func(point): return slot.distance_squared_to(point) < 2.56):
				continue
			goal = slot
			best = d
			local = same
			lane = i
	if not goal.is_finite():
		return false
	# A direct click on a slope overrides the nearest reachable entrance.
	var requested := order.option.to_int() if order.option.is_valid_int() else -1
	if requested >= 0 and requested < wings.size() and wings[requested].east == east:
		lane = requested
	else:
		lane = _entry_for(unit, lane, goal)
	if lane < 0:
		return false
	order.point = goal
	order.option = str(lane)
	return true


func _entry_for(unit: RtsUnit, lane: int, goal: Vector3) -> int:
	var walk := wings[lane].walk
	var origin := unit.position
	if unit.wall_lane >= 0 and unit.wall_lane < wings.size():
		var current := wings[unit.wall_lane]
		if current.walk == walk:
			return unit.wall_lane
		origin = current.foot
	elif _wall.is_exterior(origin):
		# Outside troops enter the city via the gate first.
		origin = _inside
	var at := walk.get_closest_offset(goal)
	var best := INF
	var best_after := INF
	var chosen := -1
	for i in wings.size():
		var entry := wings[i]
		if entry.walk != walk:
			continue
		var route := _region.route(origin, _region.world_to_cell(entry.foot))
		if route.is_empty():
			continue
		var distance := 0.0
		var p := Vector2(origin.x, origin.z)
		for j in range(_region.first_waypoint(origin, route), route.size()):
			var next := Vector2(route[j]) + Vector2(0.5, 0.5)
			distance += p.distance_to(next)
			p = next
		# Get off the ground first. Only use the onward journey along
		# the wall to break ties between equally close entrances.
		var after := entry.ramp.get_baked_length() + absf(entry.landing - at)
		if distance < best or (is_equal_approx(distance, best) and after < best_after):
			chosen = i
			best = distance
			best_after = after
	return chosen


func advance(unit: RtsUnit, delta: float) -> bool:
	var order := unit.orders.front() as RtsOrder if not unit.orders.is_empty() else null
	var deploy := order != null and order.kind == RtsOrder.Kind.WALL and order.map_index == unit.map_index
	if unit.wall_lane < 0 and not deploy:
		return false
	unit.cooldown = maxf(0.0, unit.cooldown - delta)
	var destination := order.option.to_int() if deploy else -1
	if deploy and (not eligible(unit) or destination < 0 or destination >= wings.size()):
		unit.finish_order()
		return true
	if unit.wall_lane < 0:
		var entry := wings[destination]
		unit.intent = "前往登城马道"
		if unit.position.distance_squared_to(entry.foot) < 9.0 and not _ready_to_climb(unit, entry, delta):
			return true
		# Two adjacent bodies can straddle the centre of the entrance
		# cell. Merge onto the first tread from either half of the sill.
		var at_foot := unit.position.distance_squared_to(entry.foot) < 0.55 * 0.55
		if not at_foot and unit.position.distance_squared_to(entry.foot) <= 4.0:
			# The first in the queue may have an intermediate waypoint
			# behind the next cart. Take the clear last stride directly.
			var next := unit.position.move_toward(entry.foot, unit.travel_speed() * delta)
			if _region.clear_shot(unit.position, entry.foot, Rect2i()) and _region.crowd.is_free(unit, next) \
					and _region.crowd._clear_step(_region, Vector2(unit.position.x, unit.position.z), Vector2(next.x, next.z)):
				unit.face(entry.foot)
				unit.position = _region.surface_position(next)
				unit.play("walk")
				return true
		var outcome := RtsUnit.Walk.ARRIVED if at_foot else unit.walk(_region, _region.world_to_cell(entry.foot), delta)
		match outcome:
			RtsUnit.Walk.BLOCKED:
				_game.blocked(unit)
			RtsUnit.Walk.ARRIVED:
				unit.reset_path()
				unit.wall_lane = destination
				unit.wall_offset = -entry.ramp.get_baked_length()
		return true
	if unit.wall_lane >= wings.size():
		# A map revision may remove a former access ramp.
		unit.wall_lane = -1
		unit.rotation.x = 0.0
		unit.position = _region.cell_center(_region.nearest_open(unit.position, _gate.global_position))
		unit.reset_path()
		return true
	var wing := wings[unit.wall_lane]
	if unit.on_wall() and (order == null or (order.kind == RtsOrder.Kind.ATTACK and order.target is RtsUnit)):
		_game.combat.defend_wall(unit, delta)
		return true
	if deploy and wings[destination].walk == wing.walk:
		unit.intent = "沿城墙列阵" if unit.on_wall() else "登城"
		if not unit.on_wall():
			_follow_ramp(unit, wing, true, delta)
		elif _move(unit, wing, wing.walk.get_closest_offset(order.point), delta):
			# From a distant post, the nearest exit may be the other slope.
			for i in wings.size():
				if wings[i].walk == wing.walk and absf(wings[i].landing - unit.wall_offset) < absf(wings[unit.wall_lane].landing - unit.wall_offset):
					unit.wall_lane = i
			unit.face(unit.position + wing.outward(unit.wall_offset))
			unit.finish_order()
			unit.intent = "城墙驻防"
		return true
	# Orders on the ground (including a transfer to the opposite wing)
	# resume only after the wheels or feet have reached the ramp's base.
	unit.intent = "下城"
	if unit.on_wall():
		var distance := absf(unit.wall_offset - wing.landing)
		for other in _walkers():
			if other == unit or other.wall_lane < 0 or wings[other.wall_lane].foot != wing.foot:
				continue
			# Let the nearest outgoing guard turn onto the ramp first. No
			# column changes direction until all inbound carts reach the deck.
			if not other.on_wall() and (_climbing(other) or other.wall_offset > -2.7):
				unit.play("idle")
				return true
			if other.wall_lane == unit.wall_lane and other.on_wall() and _leaving(other) \
					and absf(other.wall_offset - wing.landing) < distance:
				unit.play("idle")
				return true
		if not _move(unit, wing, wing.landing, delta):
			return true
	_follow_ramp(unit, wing, false, delta)
	return true


# Build this list only when a wall move needs it. It is independent of the
# ground grid and includes guards restored mid-ascent from an existing save.
func _walkers() -> Array[RtsUnit]:
	if _traffic_time != _game.elapsed:
		_traffic_time = _game.elapsed
		_traffic.clear()
		for other in _game.units:
			if other.map_index != _gate.map_index or not other.alive:
				continue
			if (other.wall_lane >= 0 and other.wall_lane < wings.size()) or \
					(other.wall_lane < 0 and not other.orders.is_empty() and other.orders[0].kind == RtsOrder.Kind.WALL):
				_traffic.append(other)
	return _traffic


func _climbing(unit: RtsUnit) -> bool:
	if unit.orders.is_empty() or unit.orders[0].kind != RtsOrder.Kind.WALL:
		return false
	var lane := unit.orders[0].option.to_int()
	return lane >= 0 and lane < wings.size() and wings[lane].walk == wings[unit.wall_lane].walk


func _leaving(unit: RtsUnit) -> bool:
	return not unit.orders.is_empty() and not _climbing(unit) \
			and not (unit.orders[0].kind == RtsOrder.Kind.ATTACK and unit.orders[0].target is RtsUnit)


func _ready_to_climb(unit: RtsUnit, wing: Wing, delta: float) -> bool:
	var distance := unit.position.distance_squared_to(wing.foot)
	for other in _walkers():
		if other == unit:
			continue
		if other.wall_lane < 0:
			# A shorter straight-line distance can put the apparent leader
			# behind a corner. Let a clear approach reach the toe first.
			if distance > 4.0 or other.orders.is_empty() or other.orders[0].option != unit.orders[0].option:
				continue
			var waiting := other.position.distance_squared_to(wing.foot)
			if (waiting < distance or (waiting == distance and other.get_index() < unit.get_index())) \
					and _region.crowd._clear_step(_region, Vector2(other.position.x, other.position.z),
							Vector2(wing.foot.x, wing.foot.z)) and _region.clear_shot(other.position, wing.foot, Rect2i()):
				unit.play("idle")
				return false
			continue
		if wings[other.wall_lane].foot != wing.foot or (other.on_wall() and not _leaving(other)):
			continue
		if not _climbing(other):
			# Clear the common exit first, using ground slots for the queue.
			if not _region.is_open(unit.approach_goal) or unit.approach_goal == _region.world_to_cell(wing.foot):
				unit.approach_goal = _game.rally_slot(unit, wing.foot, 2)
			if _region.is_open(unit.approach_goal) and unit.walk(_region, unit.approach_goal, delta) == RtsUnit.Walk.MOVING:
				return false
			unit.play("idle")
			return false
		if other.position.distance_squared_to(wing.foot) < 4.0:
			unit.play("idle")
			return false
	return true


func _follow_ramp(unit: RtsUnit, wing: Wing, up: bool, delta: float) -> void:
	var length := wing.ramp.get_baked_length()
	# If a column reverses mid-climb, back out those below it first. Their
	# original deployment orders remain queued and will resume on the ground.
	for other in _walkers():
		if other == unit or other.wall_lane != unit.wall_lane:
			continue
		if other.on_wall():
			# The leader can turn onto the inner lane at the top. Keep
			# the turn clear until its wheels leave the opening.
			if up and absf(other.wall_offset - wing.landing) < PASS_OFFSET and unit.wall_offset > -3.3:
				unit.play("idle")
				return
			continue
		var lead := other.wall_offset - unit.wall_offset
		if up and lead > 0.0 and not _climbing(other):
			up = false
		var spacing := 1.15
		if unit.kind == "ballista":
			spacing += 0.78
		if other.kind == "ballista":
			spacing += 0.78
		if up and other.wall_offset > -3.0:
			spacing = maxf(spacing, 3.1)
		if (lead > 0.0) == up and absf(lead) < spacing:
			unit.play("idle")
			return
	# A unit on the ramp is not part of the ground index yet. Check the
	# actual next step and ask an idle ally at the exit to move aside.
	if not up and length + unit.wall_offset <= 2.0:
		var next := move_toward(unit.wall_offset, -length, unit.travel_speed() * delta)
		if not _region.crowd.is_free(unit, wing.point(next)):
			_region.crowd.make_room(unit, _region, wing.foot)
			unit.play("idle")
			return
	if _move(unit, wing, 0.0 if up else -length, delta):
		unit.rotation.x = 0.0
		unit.wall_offset = wing.landing if up else 0.0
		if not up:
			unit.wall_lane = -1
			unit.reset_path()


func _move(unit: RtsUnit, wing: Wing, goal: float, delta: float) -> bool:
	# Zero on the ramp joins the landing, not the start of the parapet.
	var stride_length := unit.travel_speed() * delta
	var start := 0.0 if unit.on_wall() and goal < 0 else unit.wall_offset
	var at := move_toward(start, goal, stride_length)
	var point := wing.point(at) if at != 0.0 else wing.point(wing.landing)
	if start < 0.0 and goal == 0.0 and unit.position.distance_squared_to(wing.foot) < 4.0 \
			and point.distance_to(unit.position) > stride_length * 1.05:
		# Approach from the current position without snapping to the centre.
		var path := wing.ramp
		var toe := path.get_point_position(1)
		point = unit.position.move_toward(toe, stride_length)
		at = path.get_closest_offset(point) - path.get_baked_length()
	if unit.on_wall() and goal >= 0.0:
		# Keep opposite streams on separate sides through the entire arch.
		var lane := signf(goal - start)
		var side := wing.passing_point(start, lane)
		if unit.position.distance_to(side) > stride_length:
			point = unit.position.move_toward(side, stride_length)
			at = start
		else:
			point = wing.passing_point(at, lane)
	for other in _walkers():
		if other == unit or other.wall_lane < 0 or wings[other.wall_lane].walk != wing.walk:
			continue
		var gap := unit.collision_radius() + other.collision_radius()
		# A faster follower must leave the leading cart room to swing
		# around the corner, even before their circles touch.
		if unit.on_wall() and goal > 0 and other.on_wall() and _climbing(other):
			var direction := signf(goal - start)
			var ahead := (other.wall_offset - start) * direction
			if ahead > 0.0 and ahead < gap + 1.5 \
					and direction * (wing.walk.get_closest_offset(other.orders[0].point) - other.wall_offset) > 0:
				unit.play("idle")
				return false
		var separation := point.distance_squared_to(other.position)
		if separation < gap * gap and separation < unit.position.distance_squared_to(other.position):
			unit.play("idle")
			return false
	var stride := point - unit.position
	if not stride.is_zero_approx():
		unit.face(point)
		unit.play("walk")
		if unit.kind == "ballista":
			unit.rotation.x = -asin(clampf(stride.normalized().y, -1.0, 1.0))
	unit.wall_offset = at
	unit.position = point
	return at == goal and (goal <= 0.0 or point.is_equal_approx(wing.point(goal)))
