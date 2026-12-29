extends RefCounted
## Temporary troops share movement and physical combat with the regular army.
## Only this registry owns their clocks and templates. A template never enters
## the general pool, the civil service, the military title list or a temple.

const Cells := preload("res://scripts/rts/map/opening_workers.gd")
const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const PUPPET_TIME := [40, 50, 60, 75, 80, 95, 105, 110, 120]
const COLORS := {4: Color("69f4c7"), 13: Color("80c5ff"), 35: Color("ffbe65")}
var _active := {}


static func count(id: int, rank: int) -> int:
	if rank < 0 or rank > 8:
		return 0
	match id:
		4: return 1
		13: return 1 if rank < 4 else 2
		35: return rank + 1
	return 0


static func duration(id: int, rank: int) -> int:
	if rank < 0 or rank > 8:
		return 0
	# 469200 uses a per-step timer. 5E5544 / 5E55D1 set the timed actor's
	# +14 byte instead, decremented at phase 17 by 4B9B3D / 4BA9A3.
	match id:
		4: return (30 + 10 * rank) * 30
		13: return (60 + 10 * rank) * 26
		35: return PUPPET_TIME[rank] * 26
	return 0


static func _corpse(game: RtsMatch, region: RtsRegion, index: int, cell: Vector2i) -> RtsUnit:
	for body in game.units:
		if not body.alive and body.map_index == index and body.summon_id == -1 and body.remains != null \
				and body.kind in RtsUnit.SOLDIERS + ["general", "commander", "worker"] \
				and region.world_to_cell(body.position) == cell:
			return body
	return null


static func can_copy(game: RtsMatch, caster: RtsUnit, target: RtsUnit) -> bool:
	if not is_instance_valid(target) or target not in game.units or target.summon_id >= 0 \
			or not target.on_ground() or target.aboard != null or target.map_index != caster.map_index \
			or game.diplomacy.relation(caster.side, target.side) != "ally":
		return false
	return target.kind in RtsUnit.SOLDIERS or (target.kind == "general" \
			and game.config.generals.has(target.get_meta("person_id", -1)))


static func _landing(game: RtsMatch, index: int, center: Vector2i, ghost: bool) -> Vector2i:
	var region := game.maps[index]
	var post = game._gate_posts.get(index)
	var outside: bool = post != null and post.wall.is_exterior(region.cell_center(center))
	var blockers: Array[RtsUnit] = []
	for other in game.units:
		if other.map_index == index and other.on_ground():
			blockers.append(other)
	var eligible := func(cell: Vector2i) -> bool:
		if not region.is_open(cell):
			return false
		var point := region.cell_center(cell)
		if post != null and post.wall.is_exterior(point) != outside:
			return false
		for other in blockers:
			var gap := 0.38 + other.collision_radius()
			var delta := Vector2(point.x - other.position.x, point.z - other.position.z)
			if region.world_to_cell(other.position) == cell or delta.length_squared() < gap * gap:
				return false
		return true
	if ghost and eligible.call(center):
		return center
	return Cells.find_cell(region.playable_cells.size, center, eligible)


func launch(game: RtsMatch, caster: RtsUnit, id: int, rank: int, cell: Vector2i, target: RtsUnit = null) -> bool:
	if game.finished or game.paused or not game.config.has("skirmish") or count(id, rank) == 0 \
			or not is_instance_valid(caster) or caster not in game.units or caster.kind != "general" \
			or not caster.alive or caster.indoors or caster.in_training or caster.magic.locked():
		return false
	var index := caster.map_index
	var region := game.maps[index]
	if not region.playable_cells.has_point(cell) or not Rules.in_range(region.world_to_cell(caster.position), cell, caster.combat_level):
		return false
	var body: RtsUnit
	var person := -1
	var level := 1
	var kind := "swordsman"
	var left := duration(id, rank)
	if id == 4:
		body = _corpse(game, region, index, cell)
		if body == null:
			return false
	else:
		if not can_copy(game, caster, target) or region.world_to_cell(target.position) != cell:
			return false
		if target.kind == "general":
			person = target.get_meta("person_id", -1)
		else:
			kind = target.kind
		level = target.combat_level
		var step := roundi(game.elapsed / RtsUnit.Motion.STEP)
		left -= 25 - posmod(16 - step, 26)
	var made := 0
	for i in count(id, rank):
		var landing := _landing(game, index, cell, id == 4)
		if landing == Cells.MISSING:
			break
		var unit := game.spawn_unit(kind, caster.side, index, region.cell_center(landing))
		unit.summon_id = id
		unit.rotation.y = caster.rotation.y if id == 4 else target.rotation.y
		if person < 0 and level > 1:
			unit.restore_combat(level, 0)
		var entry := {"id": id, "rank": rank, "left": left, "person": person, "level": level}
		_equip(game, unit, entry)
		_active[unit] = entry
		made += 1
	if made > 0 and body != null:
		body.remains.queue_free()
		body.remains = null
		body.hide()
	return made > 0


static func _equip(game: RtsMatch, unit: RtsUnit, row: Dictionary) -> void:
	var stats: Dictionary = game.config.units[unit.kind].duplicate()
	if row.id == 4:
		# CLASS-116. Keep a local sword rig for the phantom's melee animation.
		stats.merge({"hp": 180, "damage": 30, "min_damage": 30, "max_damage": 30, "label": "幽魂"}, true)
	elif row.person >= 0:
		stats = game.config.generals[row.person].duplicate()
		RtsUnit.Progress.apply(stats, true, row.level)
	if row.id != 4:
		stats.label = ("化身·" if row.id == 13 else "兵偶·") + str(stats.label)
	if row.person >= 0:
		unit.change_role(unit.kind, stats)
		if unit.side > 0:
			unit.set_team_color(game.faction_color(unit.side))
	else:
		unit._base_stats = stats
		if row.id == 4:
			# 4695F6 reads the phantom attack byte directly. A reused sword
			# rig must not inherit the army's combat research.
			unit.research = null
		else:
			unit.refresh_research()
	unit.health = unit.data.hp
	_mark(unit, COLORS[row.id])


static func _mark(unit: RtsUnit, tint: Color) -> void:
	# The dummy renderer has no overlay material storage.
	if DisplayServer.get_name() != "headless":
		var veil := StandardMaterial3D.new()
		veil.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		veil.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		veil.albedo_color = Color(tint, 0.40 if unit.summon_id == 4 else 0.23)
		for mesh in unit._model.find_children("*", "MeshInstance3D", true, false):
			mesh.material_overlay = veil
	# A narrow floating seal keeps identities visible even when zoomed out.
	var ring := MeshInstance3D.new()
	ring.name = "SummonSeal"
	var circle := TorusMesh.new()
	circle.inner_radius = 0.25
	circle.outer_radius = 0.30
	circle.rings = 6 if unit.summon_id == 35 else 24
	circle.ring_segments = 6
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position.y = 2.3 * unit.display_scale
	var rim := StandardMaterial3D.new()
	rim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim.albedo_color = tint
	circle.material = rim
	ring.mesh = circle
	unit.add_child(ring)


func advance(game: RtsMatch) -> void:
	if game.paused or game.finished:
		return
	for unit: RtsUnit in _active.keys():
		if unit.alive:
			_active[unit].left -= 1
			if _active[unit].left > 0:
				continue
			unit.fall(game.maps[unit.map_index], game.elapsed, 0.0)
		# Retain the regular dead unit slot for references from arrows and
		# orders. No corpse, revival entry, summon timer or seal survives.
		_active.erase(unit)
		var seal := unit.get_node_or_null("SummonSeal")
		if seal != null:
			seal.queue_free()


func status(unit: RtsUnit) -> Dictionary:
	if not unit.alive or not _active.has(unit):
		return {}
	var row: Dictionary = _active[unit]
	return {"level": row.level, "hero": row.person >= 0, "seconds": ceili(row.left * RtsUnit.Motion.STEP),
			"color": COLORS[row.id]}


func capture(game: RtsMatch) -> Array:
	var rows := []
	for i in game.units.size():
		var unit := game.units[i]
		if unit.alive and _active.has(unit):
			var row: Dictionary = _active[unit].duplicate()
			row.unit = i
			rows.append(row)
	return rows


static func _valid_row(row: Variant, size: int) -> bool:
	if not row is Dictionary:
		return false
	for key in ["unit", "id", "rank", "left", "person", "level"]:
		if not row.get(key) is int:
			return false
	return row.unit >= 0 and row.unit < size and row.left > 0 and row.left <= duration(row.id, row.rank) \
			and row.person >= -1 and row.level >= 1 and row.level <= RtsUnit.Progress.max_level(row.person >= 0) \
			and (row.id != 4 or (row.level == 1 and row.person == -1))


static func valid(rows: Variant, units: Array) -> bool:
	if not rows is Array or rows.size() > units.size():
		return false
	var found := {}
	for row in rows:
		if not _valid_row(row, units.size()) or found.has(row.unit):
			return false
		var slot = units[row.unit]
		if not slot is Dictionary or slot.get("summon_id") != row.id or not slot.get("alive", false) \
				or slot.get("kind") not in RtsUnit.SOLDIERS or slot.has("person_id") or slot.has("mount") \
				or slot.get("combat_level") != (1 if row.person >= 0 else row.level) \
				or ((row.person >= 0 or row.id == 4) and slot.kind != "swordsman"):
			return false
		found[row.unit] = true
	for i in units.size():
		if not units[i] is Dictionary or units[i].has("summon_id") != found.has(i):
			return false
	return true


func restore(game: RtsMatch, rows: Array) -> bool:
	# Called after Units.spawn, before Units.restore rebuilds motion and links.
	var active := {}
	for row in rows:
		if not _valid_row(row, game.units.size()) or (row.person >= 0 and not game.config.generals.has(row.person)):
			return false
		var unit := game.units[row.unit]
		if active.has(unit) or unit.summon_id != row.id or not unit.alive or unit.kind not in RtsUnit.SOLDIERS:
			return false
		var entry: Dictionary = row.duplicate()
		entry.erase("unit")
		active[unit] = entry
	for unit in game.units:
		if (unit.alive and unit.summon_id >= 0) != active.has(unit):
			return false
	_active = active
	for unit: RtsUnit in active:
		var saved_hp := unit.health
		var training := unit.training
		_equip(game, unit, active[unit])
		unit.health = saved_hp
		unit.training = training
		if not unit.health > 0.0 or unit.health > unit.data.hp:
			return false
	return true
