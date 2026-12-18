class_name WoodSource
extends Node3D

const IronMine := preload("res://scripts/rts/map/iron_mine.gd")

signal depleted(source: WoodSource)

@export_range(1, 10000, 1, "or_greater") var capacity := 100

@export_enum("wood", "iron") var resource_kind := "wood"

@onready var remaining := capacity
var felling_hits := 5
var _cutters: Dictionary[Node3D, Vector3] = {}
var mine: IronMine


func show_cutter(worker: Node3D, working: bool) -> void:
	if working:
		_cutters[worker] = worker.global_position
	else:
		_cutters.erase(worker)
	if not $Canopy.visible or not $Canopy.get_child_count():
		return
	var visual := $Canopy.get_child(0) as MeshInstance3D
	if visual == null or not visual.name.begins_with("Tree_"):
		return
	var site := Vector4.ZERO
	if not _cutters.is_empty():
		var center := Vector3.ZERO
		for point in _cutters.values():
			center += point
		center = global_position.lerp(center / _cutters.size(), 0.7) + Vector3.UP * 0.93
		site = Vector4(center.x, center.y, center.z, 1.22 if _cutters.size() == 1 else 1.8)
	visual.set_instance_shader_parameter("work_site", site)


func work_area(region: RtsRegion) -> Rect2i:
	return region.footprint(position, Vector2i.ONE)


func work_point() -> Vector3:
	return position if mine == null else mine.to_global(Vector3.FORWARD * 1.55)


func mine_hit(origin: Vector3, direction: Vector3) -> bool:
	return mine != null and remaining > 0 and mine.hit(origin, direction)


func harvest(amount: int) -> int:
	var taken := clampi(amount, 0, remaining)
	if taken == 0:
		return 0
	remaining -= taken
	if remaining == 0:
		if mine != null:
			mine.exhaust()
			depleted.emit(self)
			return taken
		$Canopy.hide()
		var stump := get_node_or_null("Stump") as Node3D
		if stump != null:
			stump.show()
		else:
			hide()
		depleted.emit(self)
	return taken
