extends SceneTree
## Godot --headless --path client --script res://test/skirmish_city_slots_test.gd
const Setup := preload("res://ui/rts/game_setup.gd")
const Maps := Setup.Lobby.Maps
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func _fields() -> void:
	check(Maps.city_slots({"cities": 8, "city_seed": 794}, 8) == [7, 2, 6, 4, 3, 5, 0, 1], "Repeated draws skipped")
	check(Maps.city_slots({"cities": 3, "city_seed": 0}, 8) == [6, 7, 5], "Zero is a valid seed")
	check(Maps.city_slots({"cities": 3, "city_seed": 0xFFFFFFFF}, 8) == [3, 6, 5], "Unsigned seed")
	check(Maps.city_slots({"cities": 4}, 8) == [1, 0, 2, 3], "Legacy order")
	var missions := Maps.missions()
	for i in missions.size():
		var mission: Dictionary = missions[i]
		var options := Setup.Lobby.DEFAULTS.duplicate()
		options.map = i
		options.city_seed = 794
		var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json"))
		var layouts := Maps.configure(config, options)
		var expected := [3, 2] if mission.cities.size() == 4 else [7, 2]
		check(config.skirmish.city_slots == expected and not options.has("city_slots"), "Full map draw %d" % i)
		check(layouts[1].cities.size() == 2 and layouts.size() == 3, "Only selected cities %d" % i)
		var field: Dictionary = Maps._read(mission.field)
		for side in 2:
			var index := 2 * side
			var site: Dictionary = mission.cities[expected[side]]
			check(config.maps[index].label == site.label and layouts[index].source_objects.map_id == site.scene
					and layouts[index].gates.size() == 1 and layouts[index].allows_shipyard == site.allows_shipyard,
					"Scene, gate and shipyard %d/%d" % [i, side])
			var rows: Array = field.objects.filter(func(row): return row[1] == 48 and row[7] == expected[side])
			check(rows.size() == 1 and [rows[0][4], rows[0][5], index] in layouts[1].cities, "Marker %d/%d" % [i, side])
			var office := {"kind": "office", "side": side, "map": index, "at": [site.office[0] + 0.5, site.office[1] + 0.5]}
			check(office in config.setup, "Office %d/%d" % [i, side])


func _run() -> void:
	_fields()
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate() as Setup
	setup.preferences = "user://skirmish_city_slots_%d.cfg" % Time.get_ticks_usec()
	root.add_child(setup)
	await process_frame
	setup.lobby.options.map = 14
	var ui := setup.configured_match(794)
	var game := ui.get_node("Match") as Opening
	check(game.skirmish.city_seed == 794 and not setup.lobby.options.has("city_seed"), "Seed belongs to one match")
	setup.hide()
	game.opening_seed = 17
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	check(game.skirmish.city_slots == [7, 2] and game.config.maps[0].label == "合肥" and game.config.maps[2].label == "皖城",
			"Two-city game can choose both starting locations beyond the first two sites")
	check(game.passages.links.size() == 4 and game.home.map_index == 0 and game.worker_count(1) == 5, "Live gates and workers")
	var saved: Dictionary = bytes_to_var(var_to_bytes(Snapshot.new().capture(ui)))
	check(Snapshot.valid(saved), "Serialized slot order accepted")
	for bad in [[7], [7, 7], [2, 7], [-1, 2], [8, 2], [7.0, 2], [7, "2"], [7, 2, 3], null]:
		var broken := saved.duplicate(true)
		broken.initial.skirmish.city_slots = bad
		check(not Snapshot.valid(broken), "Reject invalid or swapped slots %s" % str(bad))
	for bad in [-1, 0x100000000, "794", 794.0]:
		var broken := saved.duplicate(true)
		broken.initial.skirmish.city_seed = bad
		check(not Snapshot.valid(broken), "Reject invalid seed %s" % str(bad))
	ui.queue_free()
	await process_frame
	saved.initial.skirmish.city_seed = 0
	check(Snapshot.valid(saved), "Explicit slots override a different seed")
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	var loader := Snapshot.new()
	loader.prepare(game, saved)
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	check(loader.restore(ui, saved) and game.skirmish.city_slots == [7, 2] and game.config.maps[0].label == "合肥",
			"Reconstruct the exact map before restoring units and structures")
	ui.queue_free()
	await process_frame
	ui = setup.configured_match()
	game = ui.get_node("Match")
	setup.queue_free()
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	var legacy := Snapshot.new().capture(ui)
	check(not game.skirmish.has("city_seed") and not game.skirmish.has("city_slots") and game.config.maps[0].label == "偃城",
			"Direct scripts retain old start")
	check(Snapshot.valid(legacy) and Snapshot.new().restore(ui, legacy), "Save with neither field can be replayed")
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish city slots: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
