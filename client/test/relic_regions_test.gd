extends SceneTree
## Godot --headless --path client --script res://test/relic_regions_test.gd

const Regions := preload("res://scripts/rts/map/relic_regions.gd")
var checks := 0
var failures := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1


func _grid(rect: Rect2i) -> RtsRegion:
	var region := RtsRegion.new()
	region.playable_cells = rect
	region.path_grid.region = rect
	region.path_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	region.path_grid.update()
	return region


func _initialize() -> void:
	var region := _grid(Rect2i(0, 0, 39, 9))
	check(Regions.centers(region) == [Vector2i(15, 4), Vector2i(35, 4)], "32-cell blocks and partial last column")
	region.path_grid.fill_solid_region(Rect2i(0, 4, 32, 1))
	check(Regions.centers(region) == [Vector2i(15, 1), Vector2i(15, 6), Vector2i(35, 4)],
			"Two components of one block can rejoin in another")
	region.free()
	region = _grid(Rect2i(10, 10, 11, 12))
	region.path_grid.fill_solid_region(Rect2i(14, 14, 3, 2))
	check(Regions.centers(region) == [Vector2i(15, 18)], "The middle column's longest segment avoids a lake")
	region.path_grid.fill_solid_region(Rect2i(10, 13, 11, 1))
	check(Regions.centers(region) == [Vector2i(15, 18)], "Disconnected strip excluded")
	region.path_grid.fill_solid_region(region.playable_cells)
	check(Regions.centers(region).is_empty(), "No placement on a closed map")
	region.free()
	var count := 0
	for file in DirAccess.get_files_at("res://data/skirmish"):
		if not file.begins_with("multi") or not file.ends_with(".json"):
			continue
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/skirmish/" + file))
		var rows: Array = data.ground
		region = _grid(Rect2i(0, 0, rows[0].length(), rows.size()))
		for y in rows.size():
			var row: String = rows[y]
			for x in row.length():
				if row[x] != ".":
					region.path_grid.set_point_solid(Vector2i(x, y))
		var points := Regions.centers(region)
		check(not points.is_empty() and points.size() <= 256 and points.all(region.is_open), file + " passable regions")
		check(points.all(func(cell): return not region.path_grid.get_id_path(points[0], cell).is_empty()),
				file + " all candidates connected")
		count += 1
		region.free()
	check(count == 15, "All 15 skirmish maps covered")
	print("Relic regions: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
