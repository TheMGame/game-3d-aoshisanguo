extends SceneTree
## Godot --headless --path client --script res://test/save_roundtrip_test.gd [-- --terrain-3d]

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
var store := Store.new()
var game: Opening
var ui: Control
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
	return ok


func _site(kind: String, complete := true) -> RtsStructure:
	var map := game.maps[0]
	for z in range(22, 66, 2):
		for x in range(21, 88, 2):
			var point := map.cell_center(Vector2i(x, z))
			if game._site_conflicts(0, game.build_areas(kind, 0, point), {}, {}).is_empty():
				return game.spawn_structure(kind, 0, 0, point, complete)
	return null


func _finish() -> void:
	for row in store.entries():
		store.remove(row.id)
	DirAccess.remove_absolute(store.directory)
	print("Save round trip: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _run() -> void:
	store.directory = "user://test_snapshot_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	ui = (load(Store.MATCH) as PackedScene).instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.terrain_3d = "--terrain-3d" in OS.get_cmdline_user_args()
	game.player_name = "赵云"
	game.team_color = Color.html("996ace")
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	var town := game.maps[0]
	var gate := game.city_gate(0)
	var post := game._gate_posts[0]
	var general := game.units[5]
	var soldier := game.units[6]
	general.position = post.inside
	check(game.command(general, RtsOrder.new(RtsOrder.Kind.GARRISON, 0, gate.global_position, gate)), "Send officer to gate")
	game.toggle_city_gate(0)
	game.damage_gate(0, 103)
	soldier.position = post.inside + Vector3.LEFT
	game.command(soldier, RtsOrder.new(RtsOrder.Kind.MOVE, 1, post.outside + Vector3.BACK * 2))
	game.command(soldier, RtsOrder.new(RtsOrder.Kind.MOVE, 0, game.home.position), true)
	game.advance(1.8)
	check(gate.garrison.size() == 1 and soldier.intent == "等待开门", "Prepare defenders and a waiting traveler")
	game.treasury = 8000
	game.stocks[0].add("wood", 8000)
	var farm := _site("farm")
	var academy := _site("academy")
	var construction := _site("house", false)
	var barracks := _site("barracks")
	check(farm != null and academy != null and construction != null and barracks != null, "Prepare town")
	var farmer := game.units[0]
	game.command(farmer, RtsOrder.new(RtsOrder.Kind.FARM, 0, farm.position, farm))
	game.economy.assign_job(farm, farmer, "grain")
	farmer.plot_index = game.economy._reserve_plot(farm, farmer, "grain")
	game.economy._reserve_plot(farm, game.units[1], "meat")
	check(farm.plots.size() == 2, "Place both crop and pig plots")
	farm.plots[0].growth_points = 22
	farm.plots[1].ready = true
	farm.plots[1].remaining = 63
	construction.health = 110
	construction.progress = construction.health / float(construction.data.hp)
	game.command(game.units[1], RtsOrder.new(RtsOrder.Kind.BUILD, 0, construction.position, construction))
	var arch := game.first_building("arch", 0, 0)
	game.toggle_recruit_loop(arch)
	for i in 42:
		game.step_recruit(arch)
	game.units[2].in_training = true
	barracks.queue.append({"unit": game.units[2], "kind": "swordsman", "remaining": 12.5, "cost": {"wood": 20}})
	check(game.research.start(academy, 0), "Research with an up-front payment")
	game.research.advance(2.4)
	var trunk := game.economy._nearest_source(game.units[3], "wood")
	var wood_index := trunk.get_index()
	trunk.felling_hits = 0
	RtsEconomy.FelledTree.new().fell(game, trunk, game.units[3].position)
	trunk.harvest(2)
	game.command(game.units[3], RtsOrder.new(RtsOrder.Kind.GATHER, 0, trunk.position, trunk, "wood"))
	game.units[3].cargo_material = 8
	var deposit := game.economy._nearest_source(game.units[4], "iron")
	var mine_index := deposit.get_index()
	deposit.harvest(19)
	arch.rally_target = deposit
	arch.rally = deposit.position
	var tree := game.economy._nearest_source(game.units[4], "wood")
	if tree == trunk:
		tree = town.wood_sources.get_children().filter(func(node): return node != trunk and node.resource_kind == "wood")[0]
	var stump := tree.get_index()
	tree.harvest(tree.remaining)
	game.maps[1].reveal(Vector3(40, 0, 62), 6)
	ui._switch(1)
	game.center_camera(Vector3(53, 0, 61))
	game.camera().size = 31.5
	ui.groups[4] = [game.units[1], game.units[3]]
	game.tax_rate = 23
	var village := game.first_building("village", 1, -1)
	game.set_village_owner(village, 0)
	village.health = 4760
	village.villagers = 529
	village.village_hits = 9
	game.commit_tax(41, village)
	game.speed = 1.5
	game.paused = true
	var before := Snapshot.new().capture(ui)
	var saved := store.write(ui, "潼关之战")
	if not check(not saved.is_empty(), "Write match: " + store.error):
		_finish()
		return
	check(store.entries().size() == 1 and store.entries()[0].player == "赵云", "Independent file index")
	game.treasury = 1
	game.toggle_city_gate(0)
	game.stocks[0].add("wood", 172)
	if not check(await store.load_game(ui, saved.id), "Load into a new scene: " + store.error):
		_finish()
		return
	ui = current_scene
	game = ui.get_node("Match")
	game.set_physics_process(false)
	var restored := Snapshot.new().capture(ui)
	check(game.treasury == before.running.treasury and game.stocks[0].amounts == before.regions[0].stock,
			"Payments and material stocks restored exactly once")
	check(game.player_name == "赵云" and game.tax_rate == 23 and game.speed == 1.5 and not game.paused, "Resume gameplay")
	village = game.first_building("village", 1, 0)
	check(village != null and village.health == 4760 and village.villagers == 529 and village.tax_rate == 41 and village.village_hits == 9,
			"Village ownership, health, residents and independent tax survive without another repair")
	if village != null:
		var village_mesh: MeshInstance3D = village._model.find_children("*", "MeshInstance3D", true, false)[0]
		var trim := village_mesh.get_active_material(0).next_pass as ShaderMaterial
		check(trim != null and trim.get_shader_parameter("faction") == game.team_color and not ui.sounds._last.has(76),
				"Loading restores village colors without a new takeover report")
	check(game.active_map == 1 and game.camera().size == 31.5 and game.camera_rig().position == before.regions[1].camera,
			"Active map, focus and zoom")
	check(game.maps[1].is_explored(Vector3(40, 0, 62)), "Explored areas")
	check(ui.groups[4] == [game.units[1], game.units[3]], "Rebuilt control group")
	gate = game.city_gate(0)
	check(gate.locked and gate.health == 9949 and gate.portcullis.visible and gate.garrison == [game.units[5]]
			and game.units[5].garrison_gate == gate, "Gate and occupants")
	check(game.units[6].orders.size() == 2 and game.units[6].orders[0].travel_link.to == 1, "Cross-map queue")
	town = game.maps[0]
	var new_trunk := town.wood_sources.get_child(wood_index) as WoodSource
	check(game.units[3].orders[0].target == new_trunk and new_trunk.has_node("FelledTree")
			and new_trunk.remaining == new_trunk.capacity - 2 and game.units[3].cargo_material == 8, "Logging and cargo")
	check(town.wood_sources.get_child(stump).remaining == 0, "Depleted tree stays gone")
	arch = game.first_building("arch", 0, 0)
	check(arch.rally_target == town.wood_sources.get_child(mine_index)
			and arch.rally_target.remaining == arch.rally_target.capacity - 19, "Mine reserves and rally target")
	check(arch.repeat_recruit and arch.queue.size() == 10 and arch.queue[0].started and arch.queue[0].progress == 41,
			"Repeat recruitment resumes at paid head")
	check(game.first_building("barracks", 0, 0).queue[0].unit == game.units[2] and game.units[2].in_training,
			"Training references")
	farm = game.first_building("farm", 0, 0)
	check(farm.reserved_jobs.get(game.units[0]) == "grain" and game.units[0].assigned == farm, "Job reservations")
	check(farm.plots.size() == 2 and farm.plots[0].growth_points == 22 and farm.plots[1].remaining == 63
			and not town.is_free(farm.plots[0].cells), "Plots, crops, animals and occupied cells")
	check(game.units[1].orders.front().target.health == 110 and not game.units[1].orders.front().target.is_complete(),
			"Worksite and builder")
	academy = game.first_building("academy", 0, 0)
	check(game.research.current(academy).elapsed_ticks == 100, "Research clock")
	check(academy._academy_lights.visible, "A project restored mid-research lights the windows")
	check(before.running == restored.running and before.research == restored.research, "Simulation clocks")
	check(before.structures == restored.structures and before.gates == restored.gates, "Building and gate snapshot identity")
	check(before.field_rng == restored.field_rng and before.build_phase == restored.build_phase, "Random and construction phases")
	for i in before.units.size():
		var old: Dictionary = before.units[i]
		var new: Dictionary = restored.units[i]
		var changed := []
		for field in old:
			if old[field] != new.get(field):
				changed.append(field)
		check(changed.is_empty(), "Actor %d restored with its task: %s" % [i, changed])
	game.toggle_city_gate(0)
	game.advance(game.STEP_SECONDS)
	check(game.research.current(academy).elapsed_ticks > 100, "Research continues after load")
	# The queued traveler must now clear the gate and walk to the map edge.
	for i in 2400:
		game.advance(game.STEP_SECONDS)
		if game.units[6].map_index == 1:
			break
	check(game.units[6].map_index == 1, "Existing orders work after unlock")
	game.advance(1.8)
	check(game.units[6].map_index == 0 and game.units[6].orders.size() == 1, "Second queued order brings the traveler back")
	var again := store.write(ui, "继续", saved.id)
	check(again.get("id") == saved.id and store.entries().size() == 1, "Overwrite the same slot")
	var file := FileAccess.open(store._path(saved.id), FileAccess.READ_WRITE)
	file.seek_end(-1)
	var last := file.get_8()
	file.seek_end(-1)
	file.store_8(last ^ 1)
	file.close()
	check(not store.entries()[0].valid, "A damaged file is flagged in the list")
	check(not await store.load_game(ui, saved.id) and current_scene == ui and game.is_inside_tree(), "Reject a damaged body without losing the running match")
	file = FileAccess.open(store._path(saved.id), FileAccess.READ_WRITE)
	file.seek_end(-1)
	file.store_8(last)
	file.seek(Store.TAG.length())
	file.store_32(Store.VERSION + 1)
	file.close()
	check(not store.entries()[0].valid and not await store.load_game(ui, saved.id) and current_scene == ui,
			"Refuse an unknown major version without replacing the current scene")
	check(not store.remove("../bad"), "Invalid slot IDs rejected")
	_check_legacy_foundation(farm)
	_finish()


func _check_legacy_foundation(farm: RtsStructure) -> void:
	var map := game.maps[0]
	var blocked := map.cell_center(farm.areas[0].position)
	var a := game.spawn_unit("worker", 0, 0, blocked)
	var b := game.spawn_unit("worker", 0, 0, blocked)
	a.position = blocked
	b.position = blocked
	a.cargo_material = 7
	a.material_kind = "wood"
	var order := RtsOrder.new(RtsOrder.Kind.MOVE, 0, game._gate_posts[0].inside)
	a.orders.append(order)
	# An authorised exit from a freshly placed site must survive unchanged.
	b.clearing_site = farm
	Snapshot.new()._recover_blocked_units(game)
	check(map.is_open(map.world_to_cell(a.position)) and b.position == blocked, "Only a stranded actor leaves a foundation")
	b.clearing_site = null
	Snapshot.new()._recover_blocked_units(game)
	check(map.is_open(map.world_to_cell(b.position)) and a.position != b.position, "Legacy occupants receive distinct open cells")
	check(a.orders.front() == order and a.cargo_material == 7, "Recovering a blocked cell preserves the order and cargo")
