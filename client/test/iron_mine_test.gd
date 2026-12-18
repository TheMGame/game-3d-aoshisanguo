extends SceneTree
## Check every recorded shaft against its own terrain, including portals
## whose anchor is several blocked cells up a cliff.

const Maps := preload("res://scripts/rts/map/skirmish_maps.gd")
const SkirmishRegion := preload("res://scripts/rts/map/skirmish_region.gd")
const Region := preload("res://scenes/maps/skirmish_region.tscn")
const Reserves := preload("res://scripts/rts/map/mine_reserves.gd")
var failures := 0
var shafts := 0
var deep := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1


func _check_passage(region: SkirmishRegion, source: WoodSource, contact: Vector2i) -> void:
	var worker := RtsUnit.new()
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json")).units.worker
	stats.speed = 4.0
	worker.configure("worker", 0, 0, stats)
	worker.position = region.cell_center(contact)
	region.add_child(worker)
	var start := worker.position
	_check(not worker.enter_mine(source, 0.05) and not worker.inside_mine()
			and is_equal_approx(start.distance_to(worker.mine_position()), 0.2), "Walk onto the planks at worker speed")
	_check(worker.enter_mine(source, 2.0) and worker.inside_mine() and worker.position == start,
			"Walk into the mountain while keeping the path reservation")
	worker.cargo_material = 24
	worker.material_kind = "iron"
	var end := worker.mine_position()
	_check(not worker.leave_mine(0.05) and worker._model.current_action == "carry_walk"
			and is_equal_approx(end.distance_to(worker.mine_position()), 0.2), "Carry the ore out at worker speed")
	_check(worker.leave_mine(2.0) and not worker.inside_mine() and worker.mine_position() == start,
			"Resume the return path from the reserved cell")
	worker.enter_mine(source, 2.0)
	worker.clear_orders()
	_check(not worker.inside_mine() and worker.mine_position() == start, "An interrupted miner has no stale offset")
	worker.free()


func _run() -> void:
	var rolls := Reserves.new(1)
	for expected in [10000, 10000, 9000, 9000, 10000, 9000, 8000]:
		_check(rolls.draw() == expected, "MSVC reserve draw")
	_check(rolls.state == 0x2cd60a1e, "Exactly one CRT step per randomized record")
	var fixed := Reserves.new(267, true)
	_check(fixed.draw() == 10000 and fixed.state == 267, "Fixed reserves skip the RNG")
	var control := Reserves.new(123)
	var live := Reserves.new(123)
	var sites := {}
	for mission: Dictionary in Maps.missions():
		sites[mission.field] = []
		for city: Dictionary in mission.cities:
			sites[city.scene] = city.arch
	var models: Dictionary = Maps._read("models")
	for stem: String in sites:
		var layout := Maps._region(stem, models, {}, true)
		var anchors := {}
		layout.mine_reserves = live
		for row: Dictionary in layout.source_objects.objects:
			if int(row.class_index) == 9:
				var at := Vector2i(row.at[0], row.at[1])
				anchors[at] = int(anchors.get(at, 0)) + control.draw()
		if anchors.is_empty():
			continue
		var region := Region.instantiate() as SkirmishRegion
		region.layout = layout
		region.playable_cells = Rect2i(Vector2i.ZERO, Vector2i.ONE * layout.ground.size())
		region.get_node("Terrain").data_directory = ""
		root.add_child(region)
		var anchor: Array = sites[stem]
		var start := region.playable_cells.get_center() if anchor.is_empty() else Vector2i(anchor[0], anchor[1])
		var origin := region.cell_center(start)
		for source: WoodSource in region.wood_sources.get_children():
			if source.resource_kind != "iron":
				continue
			shafts += 1
			var cells := source.work_area(region)
			var label := "%s %s" % [stem, cells.position]
			_check(source.capacity == anchors.get(cells.position, 0) and source.remaining == source.capacity,
					label + " initial reserve includes co-located records")
			_check(anchors.erase(cells.position), label + " one portal per anchor")
			var contact := region.reachable_contact(cells, origin)
			_check(contact != Vector2i(-1, -1), label + " reachable platform")
			if contact == Vector2i(-1, -1):
				continue
			if not cells.grow(1).has_point(contact):
				deep += 1
			if shafts == 1:
				_check_passage(region, source, contact)
			_check(source.mine.platform_cells.has(contact - cells.position), label + " worker on a plank")
			_check(not region.is_free(Rect2i(contact, Vector2i.ONE)), label + " cannot build over a plank")
			var ray := source.mine.to_global(Vector3(0, 5, 2))
			_check(source.mine_hit(ray, Vector3.DOWN), label + " click on deck")
			_check(not source.mine_hit(source.mine.to_global(Vector3(1.8, 5, -0.4)), Vector3.DOWN),
					label + " adjoining cliff is outside the smaller portal hitbox")
			_check(source.harvest(1) == 1 and source.remaining == source.capacity - 1, label + " ore removed")
			source.harvest(source.capacity)
			_check(not source.mine_hit(ray, Vector3.DOWN) and not source.mine.get_node("Ore").visible
					and source.mine.has_node("Barricade") and not region.is_open(cells.position), label + " exhausted")
		_check(anchors.is_empty() and control.state == live.state, stem + " all mine records and reserves represented")
		region.free()
	_check(deep > 0 and shafts > 0, "Expected at least one mine embedded more than a cell in rock")
	print("Iron mines: %d entrances, %d deep, %d failures" % [shafts, deep, failures])
	quit(1 if failures else 0)
