extends SceneTree
## Godot --headless --path client --script res://test/village_capture_test.gd
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Bank := preload("res://assets/audio/rts/bank.gd")
const FIELD := RtsMatch.CityConnections.FIELD
var game: Opening
var ui: Control
var checks := 0
var failures := 0
var reports: Array[int] = []
var notices: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1
	return ok


func _capture(unit: RtsUnit, village: RtsStructure) -> bool:
	return game.command(unit, RtsOrder.new(RtsOrder.Kind.CAPTURE, FIELD, village.position, village), false, unit.side)


func _press(index: int) -> void:
	if not check(index < ui._command_row.get_child_count(), "Tax action %d exists" % index):
		return
	var action: BaseButton = ui._command_row.get_child(index)
	action.pressed.emit()


func _run() -> void:
	root.size = Vector2i(1200, 900)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "fog": false, "terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.team_color = Color(Lobby.Maps.COLORS[0])
	game.auto_economy = false
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui.sounds.set_level(0.8)
	game.village_captured.connect(func(site): reports.append(site.side))
	game.notice.connect(func(message): notices.append(message))
	ui._switch(FIELD)
	await process_frame
	var region := game.maps[FIELD]
	var site := game.first_building("village", FIELD, -1)
	var anchor := region.world_to_cell(site.position)
	var door := anchor + Vector2i(2, 1)
	var outside := region.cell_center(anchor + Vector2i(4, 4))
	var mesh: MeshInstance3D = site._model.find_children("*", "MeshInstance3D", true, false)[0]
	var soldier := game.spawn_unit("spearman", 0, FIELD, outside)
	var worker := game.spawn_unit("worker", 0, FIELD, outside + Vector3.RIGHT * 6)
	site.villagers = 530
	game._tick_city(7.2, 300)
	check(site.villagers == 530, "The city tick does not advance village population")
	game._tick_city(game.STEP_SECONDS, 312)
	check(site.villagers in [529, 531] and game.tax_ledger().size() == 1, "Neutral population changes without paying local tax")
	check(region.is_open(door) and not region.is_open(anchor + Vector2i(2, 0)), "Street opens beside the solid houses")
	check(not _capture(worker, site), "A worker cannot claim a village")
	game.advance(6.0)
	check(site.side == -1 and mesh.get_active_material(0).next_pass == null, "A passing soldier does not claim the village")
	_capture(soldier, site)
	game.advance(0.1)
	soldier.clear_orders()
	game.advance(6.0)
	check(site.side == -1 and reports.is_empty(), "Cancelling the order cancels the takeover")
	game.center_camera(site.position)
	var screen := game.camera().unproject_position(site.position + Vector3.UP)
	ui._choose([soldier] as Array[RtsUnit], false)
	ui._context(screen, game.ground_point(screen), FIELD, false)
	ui._click_select(screen, false)
	ui._refresh_text()
	check(ui.selected_building == site and ui._command_row.get_child_count() == 0, "Neutral village has no tax action")
	check(ui.sounds._location.stream in Bank.EVENTS[16], "Village selection sound")
	var population := site.villagers
	for tick in 200:
		game.advance(game.STEP_SECONDS)
		if site.side == 0:
			break
	check(site.side == 0 and region.world_to_cell(soldier.position) == door, "Ownership changes at the right entrance")
	check(reports == [0] and notices.count("你成功的占领了一个村县！") == 1, "One success report per village")
	check(site.health == 8000 and site.villagers == population, "Neutral transfer keeps residents and caps health")
	var trim := mesh.get_active_material(0).next_pass as ShaderMaterial
	check(trim != null and trim.get_shader_parameter("faction") == game.team_color, "Trim has the local faction color")
	check(ui.sounds._occupation.stream in Bank.EVENTS[76], "Takeover plays the report")
	check(not soldier.orders.is_empty() and soldier.orders[0].point.is_equal_approx(outside), "Leave by model point 2")
	ui._refresh_text()
	var city_tax := game.tax_rate
	_press(0)
	var slider: HSlider = ui.worker_hud.opening._tax
	check(ui.editing_tax and slider.visible and slider.value == 30, "Selected village exposes its own rate immediately")
	slider.value = 43
	_press(1)
	check(site.tax_rate == 30 and not ui.editing_tax, "Discard village tax draft")
	_press(0)
	slider.value = 37
	_press(0)
	check(site.tax_rate == 37 and game.tax_rate == city_tax and game.tax_ledger()[-1].rate == 37, "Only the village rate changes")
	_press(0)
	slider.value = 99
	game.advance(3.0)
	check(reports == [0], "Remaining nearby does not repeat the transfer")
	ui.sounds._occupation.stop()
	site.health = 2666
	check(RtsCombat.village_requires_attack(site), "Exactly floor(max HP / 3) still requires an attack")
	game.combat._hit(site, 1)
	check(not RtsCombat.village_requires_attack(site), "One point lower allows entry")
	var opponent := game.spawn_unit("swordsman", 1, FIELD, region.cell_center(door))
	check(_capture(opponent, site), "Enemy can enter a weakened village")
	game.advance(0.2)
	ui._refresh_text()
	ui._finish_tax(true)
	check(reports == [0, 1] and site.health == 6665, "Transfer is immediate and repairs half of base HP")
	check(not ui.sounds._occupation.playing and notices.count("你成功的占领了一个村县！") == 1, "No friendly report for enemy captures")
	check(not ui.editing_tax and not slider.visible and ui._command_row.get_child_count() == 0 and site.tax_rate == 37, "Losing the village discards the tax draft")
	trim = mesh.get_active_material(0).next_pass as ShaderMaterial
	check(trim != null and trim.get_shader_parameter("faction") == game.faction_color(1), "Trim changes on recapture")
	game.combat._hit(site, 10000)
	check(site.health == 20 and not site.destroyed, "Village damage has a floor of 20")
	opponent.clear_orders()
	opponent.position = region.cell_center(region.nearest_open(site.position + Vector3.RIGHT * 25, outside))
	soldier.clear_orders()
	soldier.position = outside
	site.health = 2666
	var follow := RtsOrder.new(RtsOrder.Kind.MOVE, FIELD, outside + Vector3.BACK * 3)
	check(_capture(soldier, site) and game.command(soldier, follow, true), "Queue a move after assaulting a hostile village")
	for tick in 320:
		game.advance(game.STEP_SECONDS)
		if site.side == 0:
			break
	check(site.side == 0 and site.health < 6666 and site.health >= 4020 and reports == [0, 1, 0],
			"One order attacks then switches to occupation")
	check(not soldier.orders.is_empty() and soldier.orders.front() == follow, "Capture leaves queued orders intact")
	check(site.village_hits == 3, "Recapture preserves this period's hit count")
	site.villagers = 1000
	game.economy.advance_village_population(site)
	check(site.villagers in [1017, 1023, 1029] and site.village_hits == 0, "Tax and assault losses apply once at the next population update")
	ui.queue_free()
	await process_frame
	print("Village capture: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
