extends SceneTree
## A worker dispatch and an animation frame are different counters.
const Clock := preload("res://scripts/rts/map/worker_clock.gd")
const Motion := preload("res://scripts/rts/units/worker_motion.gd")
var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	for profile in [Clock.Profile.SLOW, Clock.Profile.NORMAL, Clock.Profile.FAST]:
		var gate := Clock.new()
		gate.profile = profile
		var ms: int = [0, 41, 25, 20][profile]
		check(not gate.take_frame((ms - 1) / 1000.0), "Wait until clock threshold")
		check(gate.take_frame(0.001), "Release at exactly %d ms" % ms)
		check(gate.take_frame(0.2) and not gate.take_frame(0.001), "No backlog after a delayed display frame")
	for fps in [24, 30, 60, 120, 144]:
		var clock := Clock.new()
		var ticks := 0
		for i in fps * 6:
			ticks += clock.steps(1.0 / fps)
		check(ticks == 250, "Same calibrated updates at %d fps" % fps)
	var worker := RtsUnit.new()
	root.add_child(worker)
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json")).units.worker
	stats.worker_hud = true
	stats.speed = 3
	worker.configure("worker", 0, 0, stats)
	for loaded in [false, true]:
		worker.cargo_material = 24 if loaded else 0
		check(worker.pace() == (2 if loaded else 3), "Laden movement penalty")
		for diagonal in [false, true]:
			var n := 0
			var moving := true
			for tile in 8:
				var remaining := 32.0
				while remaining > 0 and n < 512:
					var step := worker.walk_pixels(diagonal, remaining)
					moving = moving and step > 0 and step <= remaining
					remaining -= step
					n += 1
				if tile == 0:
					var first := (46 if loaded else 31) if diagonal else (32 if loaded else 22)
					check(n == first, "First cell keeps the original travel time")
			var ticks := (365 if loaded else 244) if diagonal else (256 if loaded else 176)
			check(n == ticks, "Carry fractional progress between eight consecutive cells")
			check(moving, "Worker advances every tick, including loaded diagonals")
	var anim := worker._model.anim
	for pair in [["walk", 24], ["carry_walk", 32], ["chop_tree_2", 32], ["kneel_hammer", 27]]:
		worker.play(pair[0])
		for i in int(pair[1]) - 1:
			worker.advance_worker_motion(Clock.STEP)
		var at := anim.current_animation_position
		check(at / anim.current_animation_length > 0.95, "%s approaches the final frame" % pair[0])
		await process_frame
		await process_frame
		check(anim.current_animation_position == at, "Rendering alone cannot advance " + pair[0])
		worker.advance_worker_motion(Clock.STEP)
		worker.advance_worker_motion(Clock.STEP)
		check(anim.current_animation_position / anim.current_animation_length < 0.05, "Loop length in game ticks for " + pair[0])
	check(Motion.AXE_TIMES == [0, 3, 6, 9, 15, 18, 26, 29, 32], "Eight source axe frames")
	worker.free()
	print("Worker clock: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
