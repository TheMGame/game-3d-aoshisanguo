extends RefCounted
## The gatehouse and the stone towers draw on the same garrison. A port
## supplies a firing angle, never an extra weapon or an extra attack.

const Passage := preload("res://scripts/rts/map/tower_passage.gd")
const Gate := preload("res://scripts/rts/map/source_city_gate.gd")
const MARKSMEN := ["archer", "crossbowman"]
const SCAN_PERIOD := 0.2

class Port:
	var origin: Vector3
	var facing: Vector3
	var shooter: RtsUnit

	func _init(building: Node3D, mouth: Vector3, exterior: bool) -> void:
		facing = building.global_basis.z.normalized() * (1.0 if exterior else -1.0)
		origin = building.to_global(mouth) + facing * 0.04

var _ports: Array[Port] = []
var _lookouts := PackedVector3Array()
var _ramp_heights: Dictionary[Vector2i, float]
var _next_scan := 0.0


func _init(gate: Gate, towers: Array[Node3D], ramp_heights: Dictionary[Vector2i, float]) -> void:
	_ramp_heights = ramp_heights
	# The wooden gallery above the doors covers the approach between
	# the two flanking towers. It has no rear-facing firing platform.
	for x: float in [-1.4, 1.4]:
		_ports.append(Port.new(gate, Vector3(x, 7.45, 3.55), true))
	for tower in towers:
		for exterior in [true, false]:
			for index in 2:
				_ports.append(Port.new(tower, Passage.port(index, exterior), exterior))
	for east in [false, true]:
		var near: Node3D
		for tower in towers:
			if (tower.global_position.x > gate.global_position.x) != east:
				continue
			if near == null or tower.global_position.distance_squared_to(gate.global_position) \
					< near.global_position.distance_squared_to(gate.global_position):
				near = tower
		if near != null:
			for exterior in [true, false]:
				var center := Passage.port(0, exterior).lerp(Passage.port(1, exterior), 0.5)
				_lookouts.append(near.to_global(center))


func observe(region: RtsRegion, sight: int) -> void:
	for point in _lookouts:
		region.observe(point, sight)


func reset() -> void:
	_next_scan = 0.0
	for port in _ports:
		port.shooter = null


func _clear(region: RtsRegion, origin: Vector3, aim: Vector3) -> bool:
	var first := region.world_to_cell(origin)
	var rise := RtsCombat.wall_arc(origin, aim)
	var steps := ceili(origin.distance_to(aim) * 3.0)
	for i in range(1, steps):
		var t := float(i) / steps
		var p := origin.lerp(aim, t)
		var cell := region.world_to_cell(p)
		if cell == first or region.is_open(cell):
			continue
		if p.y + 4.0 * rise * t * (1.0 - t) <= _ramp_heights.get(cell, INF):
			return false
	return true


func advance(game: RtsMatch, gate: Gate, delta: float) -> void:
	if gate.broken or gate.garrison.is_empty() or game.paused or game.finished:
		return
	var ready: Array[RtsUnit] = []
	for unit in gate.garrison:
		if unit.kind not in MARKSMEN or not unit.alive or unit.side != gate.side or unit.garrison_gate != gate:
			continue
		if not game.combat.action_step(unit):
			continue
		unit.cooldown = maxf(0.0, unit.cooldown - delta)
		if unit.cooldown == 0.0:
			ready.append(unit)
	if ready.is_empty() or game.elapsed < _next_scan:
		return
	_next_scan = game.elapsed + SCAN_PERIOD
	var region := game.maps[gate.map_index]
	var enemies: Array[RtsUnit] = []
	for target in game.units:
		if target.map_index != gate.map_index or target.magic.effects.has(37) or not game.hostile(gate.side, target.side) or not target.on_ground():
			continue
		if gate.side == 0 and (not target.visible or not region.can_see(target.position)):
			continue
		enemies.append(target)
	if enemies.is_empty():
		return
	for port in _ports:
		if not is_instance_valid(port.shooter) or port.shooter.garrison_gate != gate or port.shooter.cooldown <= 0.0:
			port.shooter = null
	for unit in ready:
		var best := float(unit.data.range) ** 2
		var selected: Port
		var enemy: RtsUnit
		for port in _ports:
			if port.shooter != null:
				continue
			for target in enemies:
				var offset := (target.position - port.origin).slide(Vector3.UP)
				var distance := offset.length_squared()
				# Restrict shots to the forward cone of this particular hole.
				if distance > best or offset.dot(port.facing) < sqrt(distance) * 0.65:
					continue
				if not _clear(region, port.origin, target.position + Vector3.UP):
					continue
				best = distance
				selected = port
				enemy = target
		if enemy != null:
			selected.shooter = unit
			unit.cooldown = float(unit.data.period)
			game.combat._shoot(unit, enemy, selected.origin, enemy.position + Vector3.UP)
