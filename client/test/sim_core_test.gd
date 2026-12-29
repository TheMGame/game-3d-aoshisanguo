extends SceneTree
## Standalone headless test for the pure-logic SimWorld (no Node3D / UI / rendering).

const SimWorld := preload("res://scripts/sim/sim_world.gd")

var passed := 0
var failed := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		push_error("FAIL: " + msg)


func _initialize() -> void:
	var directory := "res://data/original"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--data-dir="):
			directory = arg.trim_prefix("--data-dir=")
	for name in ["catalog.json", "handoff/persons.json", "handoff/skills.json", "handoff/technology.json"]:
		var path := directory.path_join(name)
		if not FileAccess.file_exists(path):
			print("sim_core_test: SKIP — missing %s (run tools/original/import_all.py <install>)" % path)
			quit(0)
			return
	var world := SimWorld.new()
	check(world.init_catalog(directory), "init_catalog loads original catalog + handoff tables")

	# Load Multi03(4) mission purely in logic (4 cities + 1 battlefield, zero scene nodes).
	world.reset(12345)
	check(world.load_original_mission("Multi03(4)", 0, 1), "load Multi03(4) in pure logic")
	check(world.maps.size() == 5, "Multi03(4) loaded 5 maps, got %d" % world.maps.size())
	check(world.cities.size() == 4, "Multi03(4) initialized 4 cities, got %d" % world.cities.size())
	check(world.factions.size() == 4, "Multi03(4) initialized 4 factions, got %d" % world.factions.size())
	check(world.entities.size() > 1000, "Multi03(4) spawned > 1000 entities, got %d" % world.entities.size())

	# Check Langzhong grid pathfinding works purely on SimGrid.
	var lz = world.maps.get("small17_langzhong_128")
	check(lz != null and lz.width == 128 and lz.height == 128, "Langzhong SimGrid is 128x128")
	var path: PackedVector2Array = lz.find_path(Vector2i(65, 45), Vector2i(74, 65))
	check(path.size() > 5, "Langzhong pure-logic A* path found (%d steps)" % path.size())

	# Test unified command submission (tax + pop update + recruit queue).
	var res_tax := world.submit_command({"type": "ECON-R001", "city_id": 1, "requested": 25})
	check(bool(res_tax.get("ok", false)) and int(world.cities[1].rate) == 25, "ECON-R001 set rate=25")
	var before_pop: int = world.cities[1].population
	var res_pop := world.submit_command({"type": "POP-R004", "city_id": 1})
	check(bool(res_pop.get("ok", false)) and world.cities[1].population > before_pop,
		"POP-R004 grew population at morale 85 (%d -> %d)" % [before_pop, world.cities[1].population])
	var res_rec := world.submit_command({"type": "PROD-R001", "city_id": 1})
	check(bool(res_rec.get("ok", false)) and world.cities[1].recruit_count == 1, "PROD-R001 queued 1 worker")

	# Test fixed-step advance & event draining.
	var steps := world.advance(0.25)
	check(steps == 5 and world.tick == 5, "advance(0.25) ran 5 fixed ticks")
	var evs := world.drain_events()
	check(evs.size() > 1000 and world.drain_events().is_empty(), "drain_events returns and clears queue")

	print("sim_core_test: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
