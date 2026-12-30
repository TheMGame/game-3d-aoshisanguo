extends SceneTree
## godot --path client --disable-vsync --audio-driver Dummy --script res://test/skirmish_bench.gd
## Use the real 3D view and HUD. Keep the same simulation work per sample
## across machines by advancing one tick every three rendered frames.

const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const WARMUP := 60
const TROOPS := 300
var game: Opening


func _initialize() -> void:
	_run.call_deferred()


func _report(label: String, times: PackedFloat64Array) -> void:
	times.sort()
	var total := 0.0
	var late := 0
	for ms in times:
		total += ms
		late += int(ms > 1000.0 / 60.0)
	var n := times.size()
	print("%s ms n=%d mean=%.3f p50=%.3f p95=%.3f p99=%.3f max=%.3f over16.67=%d" % [
			label, n, total / n, times[n / 2], times[n * 95 / 100], times[n * 99 / 100], times[n - 1], late])


func _sample(label: String, frames: int) -> void:
	var frame_times := PackedFloat64Array()
	var steps := PackedFloat64Array()
	for i in frames + WARMUP:
		var start := Time.get_ticks_usec()
		if i % 3 == 0:
			game.advance(game.STEP_SECONDS)
			if i >= WARMUP:
				steps.append((Time.get_ticks_usec() - start) * 0.001)
		await process_frame
		if i >= WARMUP:
			frame_times.append((Time.get_ticks_usec() - start) * 0.001)
	print(label, " map=", game.active_map, " units=", game.units.size(),
			" draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			" rng=", game.random_state)
	_report(label + " frame", frame_times)
	_report(label + " step", steps)


func _deploy() -> bool:
	var region := game.maps[1]
	var army: Array[RtsUnit] = []
	for y in range(8, 120, 2):
		for x in range(8, 120, 2):
			var cell := Vector2i(x, y)
			if region.is_open(cell):
				army.append(game.spawn_unit("swordsman", 0, 1, region.cell_center(cell)))
			if army.size() == TROOPS:
				game.center_camera(army[TROOPS / 2].position)
				return true
	return false


func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.terrain_3d = true
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	print("Display=", DisplayServer.get_name(), " size=", root.size, " city=", game.config.maps[0].label)
	await _sample("opening", 360)
	ui._switch(1)
	await _sample("field", 360)
	var ready := _deploy()
	if ready:
		await _sample("army", 300)
		ui._switch(0)
		await _sample("away", 300)
	else:
		push_error("Insufficient open field cells for the benchmark")
	ui.queue_free()
	await process_frame
	await process_frame
	quit(int(not ready))
