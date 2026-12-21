extends SceneTree

const Scene := preload("res://scenes/mvp/multi03_opening.tscn")
const Match := preload("res://scripts/rts/map/multi03_opening.gd")
const Bank := preload("res://assets/audio/rts/bank.gd")
const Effects := preload("res://ui/rts/match_audio.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func impact(audio: Effects, unit: RtsUnit, event: int) -> void:
	var anim := unit._model.anim
	var player := audio._impacts[event]
	anim.seek(anim.current_animation_length * 0.3, true)
	audio._process(0.0)
	check(not player.playing, "No sound before contact %d" % event)
	anim.seek(anim.current_animation_length * 0.75, true)
	audio._process(0.0)
	check(player.playing and player.stream in Bank.EVENTS[event], "Sound at contact %d" % event)
	player.stop()
	audio._process(0.0)
	check(not player.playing, "One impact per swing %d" % event)


func inn_audio(game: Match, audio: Effects) -> void:
	check(Bank.INN_RESPONSES.size() == 6, "All inn responses imported")
	for response: AudioStreamMP3 in Bank.INN_RESPONSES:
		check(response.get_length() > 0.0 and not response.loop, "Spoken line %s" % response.resource_path)
	game.inns.visitors_arrived.emit(0)
	check(not audio._last.has(23), "No notification for an empty inn")
	game.inns.visitors_arrived.emit(3)
	check(audio._report.stream in Bank.EVENTS[23], "Visitors trigger the inn chime")
	var general := game.units[5]
	var greetings: Array[AudioStreamMP3] = []
	audio.general_greeting.connect(func(unit: RtsUnit, index: int, duration: float):
		var line: AudioStreamMP3 = Bank.INN_RESPONSES[index]
		check(unit == general and is_equal_approx(duration, line.get_length()), "Dialogue matches recruit and duration")
		greetings.append(line))
	var simulation_state := game.random_state
	game.unit_ready.emit(general)
	check(audio._last.has(88) and audio._report.stream in Bank.EVENTS[88], "General ready cue")
	check(audio._join_voice.playing and greetings.size() == 1 and audio._join_voice.stream == greetings[0],
			"Recruitment plays the displayed response")
	check(game.random_state == simulation_state, "Dialogue leaves the match random stream alone")
	var speech := audio._join_voice.stream
	audio.select_unit(general, true)
	check(audio._join_voice.stream == speech and audio._join_voice.playing, "Orders do not cut off the response")
	game.paused = true
	audio._process(0.0)
	check(audio._join_voice.stream_paused and audio._report.stream_paused, "Pause holds the two recruitment sounds")
	var gain := audio._join_voice.volume_db
	audio.set_level(0.4)
	check(is_equal_approx(audio._join_voice.volume_db, gain + linear_to_db(0.5)), "Volume changes during dialogue")
	game.paused = false
	audio._process(0.0)
	check(not audio._join_voice.stream_paused, "Resume continues the response")
	audio.set_level(0.0)
	game.unit_ready.emit(general)
	check(not audio._join_voice.playing and not audio._report.playing, "Muted recruitment stays silent")
	check(greetings.size() == 2, "Muted recruitment still displays dialogue")
	audio.set_level(0.8)


func _run() -> void:
	root.size = Vector2i(1280, 960)
	var ui := Scene.instantiate()
	root.add_child(ui)
	current_scene = ui
	var game: Match = ui.source
	var audio: Effects = ui.sounds
	game.set_physics_process(false)
	await process_frame
	audio.set_process(false)
	audio.set_level(0.8)
	for event: int in Bank.EVENTS:
		for stream: AudioStreamWAV in Bank.EVENTS[event]:
			check(stream.get_length() > 0.0 and stream.loop_mode == AudioStreamWAV.LOOP_DISABLED,
					"Imported non-looping clip %s" % stream.resource_path)

	var workers: Array[RtsUnit] = game.units.slice(0, 5)
	var worker := workers[0]
	ui._choose(workers, false)
	check(audio._voice.stream == Bank.EVENTS[44][0], "Farmer selection")
	var tree := game.economy._nearest_source(worker, "wood")
	game.center_camera(tree.position + Vector3.BACK * 3)
	var screen := game.camera().unproject_position(tree.position + Vector3.UP)
	ui._context(screen, tree.position, 0, false)
	check(audio._voice.stream == Bank.EVENTS[45][0] and audio._variant[45] == 1,
			"Five workers share one acknowledgement")
	check(not audio._impacts[60].playing, "No chop while approaching the tree")
	for i in 400:
		game.advance(0.05)
		if worker.swing_steps > 0:
			break
	check(worker._model.current_action == "chop_tree_2", "Reached tree")
	impact(audio, worker, 60)
	ui._stop()
	ui._open_build_menu()
	check(audio._interface.stream == Bank.EVENTS[90][0], "Build panel feedback")
	var rejected := game.build("house", 0, game.home.position, workers)
	check(rejected == null and audio._interface.stream == Bank.EVENTS[91][0], "Blocked placement feedback")
	var site := game.build("house", 0, Vector3(97.5, 0, 44.5), workers)
	check(site != null, "Test house placed")
	if site == null:
		quit(1)
		return
	for i in 400:
		game.advance(0.05)
		if worker._model.current_action == "kneel_hammer":
			break
	game.center_camera(worker.position)
	check(worker._model.current_action == "kneel_hammer", "Reached construction site")
	impact(audio, worker, 61)
	for i in 300:
		game.advance(0.1)
		if site.is_complete():
			break
	check(site.is_complete() and audio._report.stream == Bank.EVENTS[93][0], "Completion notification")
	audio.select_structure(site)
	check(audio._location.stream == Bank.EVENTS[17][0], "House selection")
	game.toggle_city_gate(0)
	check(audio._location.stream == Bank.EVENTS[75][0], "Gate movement")
	var arch := game.first_building("arch", 0, 0)
	check(game.recruit(arch), "Recruit accepted")
	for i in 260:
		game.step_recruit(arch)
	check(audio._report.stream == Bank.EVENTS[87][0], "New worker notification")
	var mine := game.economy._nearest_source(worker, "iron")
	game.command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, 0, mine.position, mine, "iron"))
	for i in 700:
		game.advance(0.05)
		if worker.inside_mine() and worker._model.current_action == "shovel_swing":
			break
	check(worker._model.current_action == "shovel_swing", "Reached mine")
	game.center_camera(worker.position)
	check(not audio._impacts.has(9), "Mine selection audio does not repeat on every strike")
	audio.select_resource(mine)
	check(audio._location.stream in Bank.EVENTS[9], "Selecting a mine plays its location sound")
	ui._switch(1)
	check(not audio._location.playing, "No location sound leaks across maps")
	audio.select_resource(tree)
	check(audio._location.playing and audio._location.stream == Bank.EVENTS[20][0], "Tree selection uses bird call")
	ui._toggle_pause()
	check(not audio._location.playing and ui._pause_overlay.find_children("*", "HSlider", true, false).size() == 1,
			"Pause silences world and exposes volume control")
	ui._toggle_pause()
	await process_frame
	inn_audio(game, audio)
	audio.set_level(0.0)
	audio.select_unit(game.units[5])
	audio.click()
	check(audio.get_children().all(func(p): return not p.playing), "Muted audio stays silent")
	print("Multi03 audio: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
