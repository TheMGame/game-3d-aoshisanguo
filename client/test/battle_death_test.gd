extends SceneTree
## Godot --headless --path client --script res://test/battle_death_test.gd [-- --terrain-3d]
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const STEP := Opening.STEP_SECONDS
var game: Opening
var ui: Control
var heard: Array[StringName] = []
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"fog": false, "terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui.sounds.set_level(0.8)
	ui.sounds.combat_audio.played.connect(func(cue): heard.append(cue))
	await process_frame
	_on_wall()
	_on_field()
	ui.queue_free()
	await process_frame
	print("Battle death: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _on_wall() -> void:
	var wing := game._gate_posts[0].battlements.wings[0]
	var at := wing.point(wing.landing)
	var guard := game.spawn_unit("archer", 0, 0, wing.foot)
	guard.wall_lane = 0
	guard.wall_offset = wing.landing
	guard.position = at
	guard.commander = game.units[5]
	game.center_camera(at)
	var attack := game.spawn_unit("spearman", 1, 0, wing.foot)
	attack.position = at + Vector3.RIGHT
	ui._choose([guard] as Array[RtsUnit], false)
	ui.groups[1] = [guard]
	guard.ready_bow(attack, attack.position + Vector3.UP)
	guard.health = 1.0
	var count := game.unit_count(0)
	game.combat._attack(attack, guard, at + Vector3.UP, STEP)
	ui._prune_selection()
	check(not guard.alive and guard.health == 0 and game.unit_count(0) == count - 1, "Lethal blow removes one soldier")
	check(guard.visible and guard.position == at and guard._model.current_action == "death", "Defender stays on the deck")
	check(guard.bow_target == null and guard.orders.is_empty() and guard.commander == null, "Cancel the shot and detach from command")
	check(ui.selected_units.is_empty() and ui.groups.is_empty() and not guard._ring.visible, "No ring, group or selection")
	check(not game.can_target_unit(attack, guard) and not game.command(guard, RtsOrder.new(RtsOrder.Kind.MOVE, 0, at)),
			"Remains cannot be targeted or commanded")
	check(heard == [&"clash", &"soldier_die"], "One contact and one cry on the damage step")
	game.combat._hit(guard, 100.0)
	check(heard.size() == 2, "No second voice for repeated damage")
	if not check(guard.remains != null and guard.remains.stage == 0, "Initial pose"):
		return
	var index := game.units.find(guard)
	game.paused = true
	game.advance(50.0)
	check(guard.remains.stage == 0, "Pause freezes the remains")
	game.paused = false
	game.advance(5 * STEP)
	check(guard.remains.stage == 0, "Initial pose lasts six ticks")
	game.advance(STEP)
	check(guard.remains.stage == 1 and not guard._model.anim.is_playing(), "Hold the last pose")
	var saved := Snapshot.new().capture(ui)
	heard.clear()
	if not check(Snapshot.valid(saved) and Snapshot.new().restore(ui, saved), "Reload after a kill"):
		return
	guard = game.units[index]
	check(heard.is_empty() and not guard.alive and guard.position == at and guard.remains.stage == 1,
			"Loading keeps the wall pose and never replays the cry")
	var mesh: MeshInstance3D
	for node: MeshInstance3D in guard._model.find_children("*", "MeshInstance3D", true, false):
		if node.skin != null:
			mesh = node
			break
	for tick in [1505, 1506, 3005, 3006, 4505]:
		guard.advance_remains(tick * STEP)
		var expected := 1 if tick < 1506 else (2 if tick < 3006 else 3)
		check(guard.visible and guard.remains.stage == expected, "Original pose at tick %d" % tick)
	check(not mesh.visible and guard.remains.has_node("Bones") and guard._model.props.NativeBow.visible,
			"The skeleton replaces the body, the dropped bow remains")
	guard.advance_remains(4506 * STEP)
	check(not guard.visible and guard.remains == null, "Remove the last pose without reviving the soldier")


func _on_field() -> void:
	ui._switch(1)
	var region := game.maps[1]
	var at := region.cell_center(region.nearest_open(Vector3(65, 0, 60), Vector3.ZERO))
	game.center_camera(at)
	var shooter := game.spawn_unit("archer", 0, 1, at)
	for kind in RtsUnit.SOLDIERS:
		var unit := game.spawn_unit(kind, 1, 1, at + Vector3.RIGHT * 4)
		unit.health = 1.0
		game.combat._shoot(shooter, unit, shooter.position, unit.position)
		check(unit.alive and unit.remains == null, kind + " survives until arrow impact")
		game.combat.tick_arrows(1.0)
		check(not unit.alive and unit.remains != null and not unit.on_ground(), kind + " leaves the collision grid")
		unit.advance_remains(game.elapsed + 3006 * STEP)
		check(unit.remains.has_node("Bones"), kind + " reaches its skeletal pose")
	check(RtsUnit.Fallen.choose(99, false) == 0 and RtsUnit.Fallen.choose(10001, false) == 0
			and RtsUnit.Fallen.choose(500, true) == 0, "Heavy-hit branch is limited to eligible unmounted casualties")
	for style in [1, 2]:
		var unit := game.spawn_unit("swordsman", 1, 1, at + Vector3.BACK * 2)
		unit.alive = false
		unit.show_remains(game.elapsed, style, game.elapsed)
		var end := game.elapsed + int(RtsUnit.Fallen.LIFETIMES[style]) * STEP
		unit.advance_remains(end - STEP)
		check(unit.remains != null and not unit._model.visible, "Heavy hit has its own ground effect")
		unit.advance_remains(end)
		check(unit.remains == null and not unit.visible, "Heavy-hit effect expires")
