extends SceneTree
## Compare incremental updates against the union of the current sight circles.
const World := preload("res://scripts/rts/save/world_state.gd")

class Field extends "res://scripts/rts/map/skirmish_region.gd":
	var writes := 0

	func _set_explored_cell(cell: Vector2i, visible_now: bool) -> void:
		writes += 1
		super._set_explored_cell(cell, visible_now)


var field := Field.new()
var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func update_sight(circles: Array[Vector3i]) -> void:
	# Each entry holds the cell coordinates and the radius.
	var before := field.fog_mask.duplicate() as Image
	for circle in circles:
		field.observe(Vector3(circle.x + 0.5, 0, circle.y + 0.5), circle.z)
	field.writes = 0
	field.refresh_overview()
	var changed := 0
	for y in 16:
		for x in 16:
			var cell := Vector2i(x, y)
			var visible := false
			for circle in circles:
				if field.playable_cells.has_point(cell) and cell.distance_squared_to(Vector2i(circle.x, circle.y)) <= circle.z * circle.z:
					visible = true
					break
			var old := before.get_pixelv(cell)
			var expected := Color(1, 1, 0) if visible else Color(old.r, 0, 0)
			if old != expected:
				changed += 1
			check(field.fog_mask.get_pixelv(cell) == expected, "Fog mismatch at %s" % cell)
	check(field.writes == changed, "Only cells entering or leaving sight should be written")


func _initialize() -> void:
	field.playable_cells = Rect2i(1, 2, 14, 13)
	field.landscape = Field.Landscape.new({})
	field.landscape.colors.fill(Color.WHITE)
	field.scouting = true
	field.reset_exploration()
	field.overview = ImageTexture.create_from_image(field.surveyed)
	field.fog_texture = ImageTexture.create_from_image(field.fog_mask)
	var tree := Node3D.new()
	tree.hide()
	field.add_child(tree)
	field.hidden_props[Vector2i(5, 5)] = [tree]
	var point := Vector3(5, 0, 5)
	var a := Vector3i(5, 5, 5)
	var b := Vector3i(8, 6, 5)
	var small := Vector3i(5, 5, 2)
	update_sight([a, b, small])
	check(tree.visible and field.hidden_props.is_empty(), "First contact reveals the tree")
	check(field.surveyed.get_pixel(5, 5) == Color.WHITE, "Minimap shows visible terrain")
	field.reveal(point, 1)
	check(field.can_see(point), "A permanent reveal does not dim current sight")
	update_sight([b, a])
	update_sight([small, b])
	update_sight([small, Vector3i(9, 6, 5)])
	update_sight([Vector3i(15, 15, 4), Vector3i(2, 4, 0)])
	update_sight([])
	check(tree.visible and field.is_explored(point), "Leaving sight keeps explored terrain and props")
	check(absf(field.surveyed.get_pixel(5, 5).r - 0.54) < 0.005, "Explored terrain dims on the minimap")
	field.reveal(Vector3(2, 0, 14), 1)
	update_sight([a])
	# Restore over active and pending vision. Only exploration is serialized.
	field.layout = {"source_objects": {"map_id": "fog_test"}}
	field.wood_sources = Node3D.new()
	field.add_child(field.wood_sources)
	var rig := RtsCameraRig.new()
	rig.name = "CameraRig"
	rig.follow_terrain = false
	rig.camera = Camera3D.new()
	rig.add_child(rig.camera)
	field.add_child(rig)
	var stock := RtsStock.new()
	var data := World.capture_region(field, stock)
	field.observe(Vector3(14, 0, 3), 2)
	check(World.restore_region(null, field, stock, data), "Restore a region from memory")
	check(not field.can_see(point) and field.is_explored(Vector3(2, 0, 14)), "Only exploration persists")
	update_sight([a])
	update_sight([])
	field.scouting = false
	field.fog_mask.fill(Color.WHITE)
	field.observe(point, 1)
	field.refresh_overview()
	check(field.can_see(Vector3(14, 0, 3)), "Without fog, all playable terrain stays visible")
	field.free()
	print("Fog of war: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
