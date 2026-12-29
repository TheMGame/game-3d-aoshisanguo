extends RefCounted
## Ground-targeted ice. The shot keeps the firing side, map and rank independently
## of the caster, and queries the occupants of the circle at impact.
signal fired(map_index: int, origin: Vector3, goal: Vector3, steps: int)
signal impacted(map_index: int, goal: Vector3)

const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const SPEED := 24
var _shots: Array = []


## 618324..6183C1. Convert horizontal map distance to whole flight updates.
static func flight_steps(origin: Vector3, cell: Vector2i) -> int:
	var goal := Vector3(cell.x + 0.5, 0, cell.y + 0.5)
	@warning_ignore("integer_division")
	return maxi(1, Rules.pixel_distance(origin, goal) / SPEED)


func launch(game: RtsMatch, caster: RtsUnit, cell: Vector2i, rank: int) -> bool:
	if not is_instance_valid(caster) or not caster.alive or caster.kind != "general" \
			or caster.map_index < 0 or caster.map_index >= game.maps.size() \
			or rank < 0 or rank > Rules.MAX_RANK:
		return false
	var region := game.maps[caster.map_index]
	var origin := caster.position
	var from := region.world_to_cell(origin)
	if not origin.is_finite() or not region.playable_cells.has_point(from) \
			or not region.playable_cells.has_point(cell) or from == cell \
			or not Rules.in_range(from, cell, caster.combat_level):
		return false
	var steps := flight_steps(origin, cell)
	_shots.append({"map": caster.map_index, "side": caster.side, "rank": rank,
			"origin": origin, "cell": cell, "left": steps})
	fired.emit(caster.map_index, origin, region.cell_center(cell), steps)
	return true


func advance(game: RtsMatch) -> void:
	if _shots.is_empty():
		return
	var pending := _shots
	_shots = []
	for shot: Dictionary in pending:
		shot.left -= 1
		if shot.left > 0:
			_shots.append(shot)
		else:
			_impact(game, shot)


## 618648..6187A5. Hostile soldiers and generals only. An occupied or empty
## cell at launch does not change the circle or the number of recipients.
func _impact(game: RtsMatch, shot: Dictionary) -> void:
	var goal := game.maps[shot.map].cell_center(shot.cell)
	var info := Rules.describe(40, shot.rank)
	for unit in game.units:
		if not is_instance_valid(unit) or not unit.alive or unit.map_index != shot.map \
				or (unit.kind != "general" and unit.kind not in RtsUnit.SOLDIERS) \
				or unit.in_training or unit.indoors or unit.aboard != null or unit.garrison_gate != null \
				or not game.hostile(shot.side, unit.side):
			continue
		if Rules.affects(goal, unit.position, info.count) and unit.magic.grant(info):
			unit.clear_orders()
	impacted.emit(shot.map, goal)


func capture() -> Array:
	return _shots.duplicate(true)


func valid(game: RtsMatch, rows: Variant) -> bool:
	if not rows is Array:
		return false
	for row in rows:
		if not row is Dictionary or row.size() != 6 or not row.get("map") is int \
				or row.map < 0 or row.map >= game.maps.size() or not row.get("side") is int \
				or row.side < 0 or row.side > game.config.get("skirmish", {}).get("ai", 0) \
				or not row.get("rank") is int or row.rank < 0 or row.rank > Rules.MAX_RANK \
				or not row.get("origin") is Vector3 or not row.origin.is_finite() \
				or not row.get("cell") is Vector2i or not row.get("left") is int or row.left < 1:
			return false
		var region := game.maps[row.map]
		var from := region.world_to_cell(row.origin)
		if not region.playable_cells.has_point(from) or not region.playable_cells.has_point(row.cell) \
				or from == row.cell or not Rules.in_range(from, row.cell, 9) \
				or row.left > flight_steps(row.origin, row.cell):
			return false
	return true


func restore(game: RtsMatch, rows: Variant) -> bool:
	if not valid(game, rows):
		return false
	_shots = rows.duplicate(true)
	for shot: Dictionary in _shots:
		var goal := game.maps[shot.map].cell_center(shot.cell)
		var progress := 1.0 - float(shot.left) / flight_steps(shot.origin, shot.cell)
		var current: Vector3 = shot.origin.lerp(goal, progress)
		fired.emit(shot.map, current, goal, shot.left)
	return true
