extends RefCounted
## Simulation steps only. Visual nodes never own damage, collision or timers.
const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const Art := preload("res://scripts/rts/combat/spell_field_art.gd")
const SimMath := preload("res://scripts/sim/sim_math.gd")
const STEP_SECONDS := preload("res://scripts/rts/map/harvest_step.gd").STEP_SECONDS
const WEEK := 26 * 12 * 7
const BASE := ["id", "map", "side", "rank", "cell", "age"]
const TRAP_STATE := ["revealed", "sprung", "closing", "stamp"]
const TRAP_CLOSING := 500 + 600 # MODEL-172, group 3. Counts animation updates.
const EXTRA := {
	6: ["wear", "delay"], 18: ["origin", "goal", "hits"], 19: ["origin"],
	30: ["drift"], 42: ["origin", "goal", "size", "remaining", "next"],
}
var _active: Array[Dictionary] = []


func launch(game: RtsMatch, caster: RtsUnit, id: int, rank: int, cell: Vector2i, target: RtsUnit = null) -> bool:
	if id not in Rules.FIELDS or rank < 0 or rank > Rules.MAX_RANK or not is_instance_valid(caster) \
			or caster.kind != "general" or not caster.alive or caster.map_index < 0 or caster.map_index >= game.maps.size():
		return false
	var region := game.maps[caster.map_index]
	var start := region.world_to_cell(caster.position)
	if id in [18, 19]:
		if not is_instance_valid(target) or not _present(target, caster.map_index) \
				or target.magic.effects.has(37) or not game.can_target_unit(caster, target):
			return false
		cell = region.world_to_cell(target.position)
	if not region.playable_cells.has_point(start) or not region.playable_cells.has_point(cell) \
			or not Rules.in_range(start, cell, caster.combat_level):
		return false
	if id in [5, 6]:
		# 605B9A / 605C71. A fire may also be placed under a unit.
		if not region.is_open(cell) and (id == 6 or not _occupied(game, caster.map_index, cell)):
			return false
		for other in _active:
			if other.map == caster.map_index and other.cell == cell and other.id in [5, 6]:
				if other.id == 6 and other.closing > 0:
					continue
				return false
	var row := {"id": id, "rank": rank, "map": caster.map_index, "side": caster.side, "cell": cell, "age": 0}
	match id:
		6:
			row.wear = 0
			row.delay = 0
			row.revealed = false
			row.sprung = false
			row.closing = 0
			row.stamp = roundi(game.elapsed / STEP_SECONDS) + 1
		18, 19:
			row.origin = _flat(caster.position)
			if id == 18:
				row.goal = _anchor(row)
				row.hits = []
			if row.origin == _anchor(row):
				return false
		30:
			row.drift = Vector2i.ZERO
		42:
			_rock(game, row, _anchor(row), 5)
	_add(game, row)
	return true


func advance(game: RtsMatch) -> void:
	if _active.is_empty():
		return
	# New rocks enter the next update. Never visit a child twice on its birth step.
	var pending := _active
	_active = []
	for row in pending:
		row.age += 1
		if _tick(game, row):
			_active.append(row)
			_draw(game, row)
		else:
			_remove(game, row)


func clear(game: RtsMatch) -> void:
	for row in _active:
		_remove(game, row)
	_active.clear()


static func _flat(point: Vector3) -> Vector3:
	return Vector3(point.x, 0.0, point.z)


static func _anchor(row: Dictionary) -> Vector3:
	# 609FC0 / 60AB60 / 60C080 / 60C990 use the cell origin. For the
	# slash, barrier and falling stones the launch routines add 16 pixels.
	var offset := 0.0 if row.id in [18, 23, 27, 30] else 0.5
	if row.id == 30:
		return Vector3(row.cell.x, 0, row.cell.y) + Vector3(row.drift.x, 0, row.drift.y) / Rules.CELL
	return Vector3(row.cell.x + offset, 0, row.cell.y + offset)


static func _roll(game: RtsMatch, modulus: int) -> int:
	# Plain test matches have no random stream. Skirmish saves its generator.
	return int(game.call("_draw_sample")) % modulus if game.has_method("_draw_sample") else 0


static func _wind(seed_state: int, step: int) -> Vector2i:
	# 471E50. First eligible day-one event after the 2500-step threshold.
	# Reconstruct the weather draws from the opening seed, independently of
	# other simulation systems, until a shared weather stream is available.
	var wind := Vector2i.ZERO
	for event in range(2 * WEEK + 4 * 26 + 10, step + 1, WEEK):
		var roll := SimMath.rng_step(seed_state)
		seed_state = roll.seed_state
		if wind != Vector2i.ZERO:
			if roll.value % 3 == 0:
				wind = Vector2i.ZERO
		elif roll.value % 4 == 0:
			roll = SimMath.rng_step(seed_state)
			seed_state = roll.seed_state
			# Direction codes 7, 1, 5, 3.
			wind = [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)][roll.value % 4]
	return wind


static func _present(unit: RtsUnit, index: int) -> bool:
	return unit.alive and unit.map_index == index and not unit.indoors and not unit.in_training \
			and unit.garrison_gate == null and unit.aboard == null and not unit.inside_mine()


static func _occupied(game: RtsMatch, index: int, cell: Vector2i) -> bool:
	for unit in game.units:
		if _present(unit, index) and game.maps[index].world_to_cell(unit.position) == cell:
			return true
	return false


static func _scan(game: RtsMatch, row: Dictionary, point: Vector3, radius: int, enemies := false) -> Array[RtsUnit]:
	# 4B3C30 and 4AFF00 scan in map row order. Fire and traps then apply a
	# strict Manhattan distance test in pixels. The other fields use circles.
	var found: Array[RtsUnit] = []
	var region := game.maps[row.map]
	for unit in game.units:
		if not _present(unit, row.map) or (enemies and (unit.magic.effects.has(37) or not game.hostile(row.side, unit.side))):
			continue
		if row.id in [5, 6]:
			var delta := ((unit.position * Rules.CELL).floor() - (point * Rules.CELL).floor()).abs()
			if delta.x + delta.z >= radius:
				continue
		elif Rules.pixel_distance(point, unit.position) > radius:
			continue
		found.append(unit)
	found.sort_custom(func(a: RtsUnit, b: RtsUnit) -> bool:
		var first := region.world_to_cell(a.position)
		var second := region.world_to_cell(b.position)
		return first.y < second.y if first.y != second.y else first.x < second.x)
	if found.size() > 100:
		found.resize(100)
	return found


static func _nearest(game: RtsMatch, row: Dictionary, point: Vector3, radius: int) -> RtsUnit:
	var nearest: RtsUnit
	var best := radius + 1
	for unit in _scan(game, row, point, radius, true):
		var distance := Rules.pixel_distance(point, unit.position)
		if distance < best:
			nearest = unit
			best = distance
	return nearest


static func _damage(game: RtsMatch, unit: RtsUnit, id: int, amount: int) -> void:
	# 5ED639. A triggered trap damages a rider's mount instead of the rider.
	if id == 6 and unit.mount != null and unit.kind != "worker":
		unit.mount.health -= amount
		if unit.mount.health <= 0.0:
			unit.set_mount(null)
		return
	# 60F059 / 617ACD pass a null attacker. Other objects have their own
	# source and use the melee defence path in 5EC750 before horse and shield.
	if id not in [18, 19] and (unit.kind == "general" or unit.kind in RtsUnit.SOLDIERS):
		@warning_ignore("integer_division")
		amount = maxi(1, amount * (100 - mini(100, unit.defense(false))) / 100)
	game.combat._hit(unit, amount)


func _tick(game: RtsMatch, row: Dictionary) -> bool:
	var info: Dictionary = row.info
	match row.id:
		6: return _trap(game, row)
		18: return _arrow(game, row)
		19: return _slash(game, row)
		42: return _fall(game, row)
	var left: int = info.field_steps - row.age
	var interval := 8 if row.id == 5 else (10 if row.id == 23 else 15)
	if row.id != 25 and left % interval == 0:
		var point := _anchor(row)
		for unit in _scan(game, row, point, info.count * 16):
			if row.id == 27:
				# 5E1540. Do not refresh a poison already in progress.
				if (unit.kind == "general" or unit.kind in RtsUnit.SOLDIERS) and not unit.magic.effects.has(27):
					unit.magic.grant(info)
			else:
				_damage(game, unit, row.id, info.amount)
	if row.id == 30:
		# 5E28B0. A moving vortex drifts after the damage check.
		var wind := _wind(game.opening_seed, roundi(game.elapsed / STEP_SECONDS))
		if wind != Vector2i.ZERO:
			row.drift += wind * Vector2i(1 + _roll(game, 2), 1 + _roll(game, 2))
	return left > 0


static func _can_see_trap(game: RtsMatch, row: Dictionary, side: int) -> bool:
	# 4AF47D / 5764C1. A low HP value by itself never grants detection.
	if not row.revealed and game.hostile(row.side, side):
		return false
	var region := game.maps[row.map]
	return side != 0 or not region.scouting or region.can_see(_anchor(row))


func _trap_row(index: int, cell: Vector2i) -> Dictionary:
	for row in _active:
		if row.id == 6 and row.map == index and row.cell == cell and row.closing == 0:
			return row
	return {}


func trap_at(game: RtsMatch, index: int, cell: Vector2i, side := 0) -> Dictionary:
	var row := _trap_row(index, cell)
	if row.is_empty() or row.info.durability - row.wear < 10:
		return {}
	return {"hp": row.info.durability - row.wear, "side": row.side, "stamp": row.stamp,
			"art": row.art, "visible": _can_see_trap(game, row, side)}


func detected_traps(game: RtsMatch, index: int, side: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for row in _active:
		if row.id == 6 and row.map == index and row.closing == 0 and row.info.durability - row.wear >= 10 \
				and game.hostile(side, row.side) and _can_see_trap(game, row, side):
			cells.append(row.cell)
	return cells


func hit_trap(game: RtsMatch, index: int, cell: Vector2i, damage: int, side := 0) -> bool:
	var row := _trap_row(index, cell)
	if row.is_empty() or damage <= 0 or row.info.durability - row.wear < 10 \
			or not game.hostile(side, row.side) or not _can_see_trap(game, row, side):
		return false
	# 4E6E10 / 4BA9F0. Leave one point. Deactivation runs on the next tick.
	row.wear += mini(damage, row.info.durability - row.wear - 1)
	return true


static func _clearing(game: RtsMatch, unit: RtsUnit, row: Dictionary) -> bool:
	if unit.side == 0 or unit.orders.is_empty() or (unit.kind != "general" and unit.kind not in RtsUnit.SOLDIERS):
		return false
	var order := unit.orders[0]
	return order.kind == RtsOrder.Kind.ATTACK_TRAP and order.map_index == row.map \
			and order.option == str(row.stamp) and game.maps[row.map].world_to_cell(order.point) == row.cell


static func _trap(game: RtsMatch, row: Dictionary) -> bool:
	# 4E6818 / 4E69A0 / 5EA8C2. A spent trap is no longer an attack
	# target or a trigger while its two closing frames are in progress.
	if row.info.durability - row.wear < 10:
		row.closing += 1
		row.sprung = false
		return row.closing < TRAP_CLOSING
	# 4E684C / 4E65B0. Wear and rearm apply even on friendly footsteps.
	if row.delay > 0:
		row.delay -= 1
		return true
	row.sprung = false
	for unit in _scan(game, row, _anchor(row), 20):
		row.wear = mini(row.info.durability - 1, row.wear + 20)
		row.delay = 20
		if game.hostile(row.side, unit.side) and (unit.kind in RtsUnit.SOLDIERS or unit.kind in ["general", "worker", "horse"]):
			# 4E664D / 4E6673. Detection persists even if an AI disarmer avoids damage.
			if row.wear * 2 >= row.info.durability:
				row.revealed = true
			if _clearing(game, unit, row) and _roll(game, 3) != 0:
				break
			_damage(game, unit, 6, row.info.amount + _roll(game, 10))
			row.sprung = true
		break
	return true


static func _flight(origin: Vector3, goal: Vector3, speed: int) -> int:
	@warning_ignore("integer_division")
	return maxi(1, Rules.pixel_distance(origin, goal) / speed)


static func _arrow(game: RtsMatch, row: Dictionary) -> bool:
	# 60EFF0. The landing query can miss a moving target. The next leg
	# chooses the first as-yet unhit enemy in a four-cell circle.
	var steps := _flight(row.origin, row.goal, 20 - 3 * row.hits.size())
	if row.age <= steps:
		return true
	var target := _nearest(game, row, row.goal, 32)
	if target == null:
		return false
	_damage(game, target, 18, row.info.amount)
	row.hits.append(target)
	if row.hits.size() == 4:
		return false
	for unit in _scan(game, row, row.goal, 128, true):
		var point := _flat(unit.position)
		if unit not in row.hits and point != row.goal:
			row.origin = row.goal
			row.goal = point
			row.age = 1
			return true
	return false


static func _slash(game: RtsMatch, row: Dictionary) -> bool:
	# 616E30 / 6170E0 / 617A30. A blade is released every five steps.
	# Resolve the blade's frame-four contact four steps after release.
	var length := _flight(row.origin, _anchor(row), 28)
	var last := maxi(11, length) * 5 + 4
	if row.age >= 9 and (row.age - 4) % 5 == 0:
		var point: Vector3 = row.origin.lerp(_anchor(row), (row.age - 4) / (5.0 * length))
		var target := _nearest(game, row, point, 48)
		if target != null:
			_damage(game, target, 19, row.info.amount)
	return row.age < last


static func _rock(game: RtsMatch, row: Dictionary, origin: Vector3, size: int) -> void:
	# 5E3260. Each child scatters around the parent's impact point.
	row.origin = origin
	var x := _roll(game, 32) - _roll(game, 32)
	var z := _roll(game, 32) - _roll(game, 32)
	row.goal = origin + Vector3(x, 0, z) / Rules.CELL
	row.size = size
	row.remaining = size
	row.next = 6 + _roll(game, 5)


static func _fall_time(row: Dictionary) -> int:
	return _flight(row.origin + Vector3(4, 0, -20), row.goal, 30)


func _fall(game: RtsMatch, row: Dictionary) -> bool:
	if row.age > _fall_time(row):
		for unit in _scan(game, row, row.goal, row.size * 16):
			_damage(game, unit, 42, row.info.amount)
		return false
	# 5E36C1 / 5E36D0. The parent's impact radius is fixed. Its separate
	# spawn counter shrinks before passing a new radius to the child.
	if row.age == row.next and row.remaining > 0:
		row.remaining -= 1
		row.next += 6 + _roll(game, 5)
		var child := {"id": 42, "rank": row.rank, "side": row.side, "map": row.map, "cell": row.cell, "age": 0}
		_rock(game, child, row.goal, row.remaining)
		_add(game, child)
	return true


static func _wall(region: RtsRegion, cell: Vector2i, radius: float) -> Array[Vector2i]:
	# 60B0F1. Rasterise the rim, including the intermediate cells where
	# simultaneous x/y changes would leave diagonal gaps.
	var cells: Array[Vector2i] = []
	var edge := ceili(radius)
	var inner := radius * radius
	for z in range(-edge, edge + 1):
		for x in range(-edge, edge + 1):
			var at := cell + Vector2i(x, z)
			if not region.playable_cells.has_point(at):
				continue
			var nearest := (Vector2(abs(x), abs(z)) - Vector2.ONE * 0.5).max(Vector2.ZERO)
			var farthest := Vector2(abs(x), abs(z)) + Vector2.ONE * 0.5
			if nearest.length_squared() <= inner and farthest.length_squared() >= inner:
				cells.append(at)
	return cells


func _add(game: RtsMatch, row: Dictionary) -> void:
	var map := game.maps[row.map]
	row.info = Rules.describe(row.id, row.rank)
	var art := Art.new()
	map.add_child(art)
	var walls: Array[Vector3] = []
	if row.id == 25:
		for cell in _wall(map, row.cell, row.info.radius):
			map.occupy(Rect2i(cell, Vector2i.ONE), 1)
			walls.append(map.cell_center(cell) - map.cell_center(row.cell))
	art.build(row.id, row.info.radius, walls)
	if row.id == 6:
		art.set_meta("trap_stamp", row.stamp)
	row.art = art
	_active.append(row)
	_draw(game, row)


static func _remove(game: RtsMatch, row: Dictionary) -> void:
	if row.id == 25:
		var map := game.maps[row.map]
		for cell in _wall(map, row.cell, row.info.radius):
			map.occupy(Rect2i(cell, Vector2i.ONE), -1)
	if is_instance_valid(row.art):
		row.art.free()


static func _draw(game: RtsMatch, row: Dictionary) -> void:
	var art: Node3D = row.art
	var map := game.maps[row.map]
	var point := _anchor(row)
	var height := 0.09
	match row.id:
		6:
			if row.closing > 0:
				var scale := 0.68 if row.closing < 500 else 0.36
				art.scale = Vector3(scale, 0.15, scale)
				height = 0.02
		18:
			var duration := _flight(row.origin, row.goal, 20 - 3 * row.hits.size())
			point = row.origin.lerp(row.goal, float(row.age) / duration)
			height = 1.05
			art.rotation.y = atan2(row.goal.x - row.origin.x, row.goal.z - row.origin.z)
		19:
			var length := _flight(row.origin, point, 28)
			art.rotation.y = atan2(point.x - row.origin.x, point.z - row.origin.z)
			point = row.origin.lerp(point, maxf(0, row.age - 4) / (length * 5.0))
		42:
			var fraction := float(row.age) / _fall_time(row)
			point = row.origin.lerp(row.goal, fraction) + Vector3(4, 0, -3) * (1.0 - fraction)
			height += 12.0 * (1.0 - fraction * fraction)
	var inside := map.playable_cells.has_point(map.world_to_cell(point))
	art.visible = inside and (not map.scouting or map.can_see(point))
	if row.id == 6:
		art.visible = inside and _can_see_trap(game, row, 0)
	if art.visible or row.id == 6:
		# The combat layer also needs an aim point for non-player archers.
		art.position = map.ground_position(point) + Vector3.UP * height
		row.art.animate(row.id, row.age, row.delay if row.id == 6 and row.sprung else 0)


func capture(game: RtsMatch) -> Array:
	var saved := []
	for row in _active:
		var copy := row.duplicate()
		copy.erase("art")
		copy.erase("info")
		if row.id == 18:
			copy.hits = []
			for unit in row.hits:
				copy.hits.append(game.units.find(unit))
		saved.append(copy)
	return saved


static func _position(point: Variant) -> bool:
	return point is Vector3 and point.is_finite() and point.y == 0.0


func valid(game: RtsMatch, rows: Variant, unit_count := -1) -> bool:
	if not rows is Array:
		return false
	if unit_count < 0:
		unit_count = game.units.size()
	var occupied := {}
	for row in rows:
		if not row is Dictionary or not row.has_all(BASE) or not row.id is int or row.id not in Rules.FIELDS \
				or not row.map is int or row.map < 0 or row.map >= game.maps.size() or not row.rank is int \
				or row.rank < 0 or row.rank > Rules.MAX_RANK or not row.side is int or row.side < 0 \
				or row.side > game.config.get("skirmish", {}).get("ai", 0) or not row.age is int or row.age < 0 \
				or not row.cell is Vector2i or not game.maps[row.map].playable_cells.has_point(row.cell):
			return false
		var keys: Array = EXTRA.get(row.id, [])
		if row.id == 6 and row.has("stamp"):
			keys = keys + TRAP_STATE
		if row.size() != BASE.size() + keys.size() or not row.has_all(keys):
			return false
		if row.id in [5, 6] and row.get("closing", 0) == 0:
			var tile := Vector3i(row.cell.x, row.map, row.cell.y)
			if occupied.has(tile):
				return false
			occupied[tile] = true
		if (row.has("origin") and not _position(row.origin)) or (row.has("goal") and not _position(row.goal)):
			return false
		if row.id == 30 and (not row.drift is Vector2i or row.age >= 100 \
				or absi(row.drift.x) > row.age * 2 or absi(row.drift.y) > row.age * 2):
			return false
		var point := _anchor(row)
		match row.id:
			6:
				if not row.wear is int or row.wear < 0 or row.wear >= 200 \
						or not row.delay is int or row.delay < 0 or row.delay > 20:
					return false
				if row.has("stamp"):
					if not row.stamp is int or row.stamp < 1 or not row.revealed is bool \
							or (row.revealed and row.wear < 100) or not row.sprung is bool \
							or not row.closing is int or row.closing < 0 or row.closing >= TRAP_CLOSING \
							or (row.closing > 0 and (row.wear <= 190 or row.sprung)):
						return false
				elif row.wear % 20 != 0:
					return false
			18:
				if not row.hits is Array or row.hits.size() > 3 or row.origin == row.goal:
					return false
				for ref in row.hits:
					if not ref is int or ref < 0 or ref >= unit_count:
						return false
				if row.goal.distance_to(point) > row.hits.size() * 4.1 or row.origin.distance_to(row.goal) > (16 if row.hits.is_empty() else 4.1):
					return false
				if row.age > _flight(row.origin, row.goal, 20 - 3 * row.hits.size()):
					return false
			19:
				if row.origin == point or row.origin.distance_to(point) > 16 \
						or row.age >= maxi(11, _flight(row.origin, point, 28)) * 5 + 4:
					return false
			42:
				if not row.size is int or row.size < 0 or row.size > 5 or not row.next is int \
						or not row.remaining is int or row.remaining < 0 or row.remaining > row.size \
						or row.next < 6 or row.next > row.age + 10 or (row.remaining > 0 and row.next <= row.age) \
						or row.origin.distance_to(point) > (5 - row.size) * 1.42 or row.origin.distance_to(row.goal) > 1.42 \
						or row.age > _fall_time(row):
					return false
			_:
				if row.age >= Rules.describe(row.id, row.rank).field_steps:
					return false
	return true


func restore(game: RtsMatch, rows: Variant) -> bool:
	if not valid(game, rows):
		return false
	clear(game)
	for row: Dictionary in rows.duplicate(true):
		if row.id == 6 and not row.has("stamp"):
			# Old saves did not distinguish friendly and hostile footsteps.
			row.stamp = maxi(1, roundi(game.elapsed / STEP_SECONDS) - row.age + 1)
			row.revealed = false
			row.sprung = false
			row.closing = 0
		if row.id == 18:
			var targets: Array[RtsUnit] = []
			for index in row.hits:
				targets.append(game.units[index])
			row.hits = targets
		_add(game, row)
	return true
