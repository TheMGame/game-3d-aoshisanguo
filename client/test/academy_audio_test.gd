extends SceneTree
## Exercise research and notifications without loading maps or unit models.
const Effects := preload("res://ui/rts/match_audio.gd")
const Research := preload("res://scripts/rts/economy/academy_research.gd")

class Harness extends Control:
	var source := preload("res://scripts/rts/map/multi03_opening.gd").new()
	var match_game := source

var failures := 0
var checks := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ui := Harness.new()
	var game := ui.source
	game.combat = RtsCombat.new(game)
	game.treasury = 2000
	game.stocks[0] = RtsStock.new({"wood": 2000, "iron": 2000})
	var lab := Research.new(game)
	game.research = lab
	var events: Array[bool] = []
	lab.project_completed.connect(func(upgrade: bool): events.append(upgrade))
	var site := RtsStructure.new()
	site.kind = "academy"
	site.progress = 1.0
	var audio := Effects.new()
	root.add_child(audio)
	audio.configure(ui)
	audio.set_level(0.8)
	for event in [1, 96]:
		var sample: AudioStreamWAV = Effects.Bank.EVENTS[event][0]
		check(sample.mix_rate == 44100 and sample.format == AudioStreamWAV.FORMAT_16_BITS
				and sample.loop_mode == AudioStreamWAV.LOOP_DISABLED, "Non-looping PCM clip %d" % event)
	audio.select_structure(site)
	check(audio._location.playing and audio._location.stream == Effects.Bank.EVENTS[1][0]
			and not audio._interface.playing, "Select the academy without the generic click")
	audio.stop_world()
	check(not audio._location.playing, "Map changes stop the building selection sound")
	check(lab.start(site, 0), "Begin research")
	lab.advance(299 * Research.STEP)
	check(lab.cancel(site) and events.is_empty() and not audio._report.playing, "Cancellation stays silent")
	check(lab.start(site, 0), "Resume with a fresh project")
	lab.advance(300 * Research.STEP)
	check(events == [false] and audio._report.playing and audio._report.stream == Effects.Bank.EVENTS[94][0],
			"One completion chime for one completed project")
	audio.set_level(0.0)
	for family in [1, 2, 3]:
		check(lab.start(site, family), "Start project %d while muted" % family)
		lab.advance(lab.current(site).ticks * Research.STEP)
	check(events == [false, false, false, false] and not audio._report.playing, "Muted projects still complete")
	audio.set_level(0.8)
	audio._last.clear()
	check(lab.start(site, Research.UPGRADE), "Start technology upgrade")
	lab.advance(1999 * Research.STEP)
	check(not audio._upgrade.playing and not audio._last.has(96) and lab.cancel(site),
			"An unfinished upgrade and its cancellation do not play the notification")
	check(lab.start(site, Research.UPGRADE), "Restart the upgrade")
	lab.advance(1999 * Research.STEP)
	check(not audio._upgrade.playing, "Level-up waits for settlement")
	lab.advance(Research.STEP)
	check(events == [false, false, false, false, true] and not audio._report.playing
			and audio._upgrade.playing and audio._upgrade.stream == Effects.Bank.EVENTS[96][0],
			"The last tick plays the distinct upgrade sound once")
	audio._completed(site)
	check(audio._report.stream == Effects.Bank.EVENTS[93][0] and audio._upgrade.playing,
			"Another completion in the same tick does not cut off the upgrade")
	game.paused = true
	audio._process(0.0)
	check(audio._upgrade.stream_paused, "Pausing holds the upgrade sound")
	var gain := audio._upgrade.volume_db
	audio.set_level(0.4)
	check(is_equal_approx(audio._upgrade.volume_db, gain + linear_to_db(0.5)), "Adjust volume while paused")
	game.paused = false
	audio._process(0.0)
	check(audio._upgrade.playing and not audio._upgrade.stream_paused, "Resume playback")
	audio.set_level(0.0)
	audio._last.clear()
	lab.project_completed.emit(true)
	audio.select_structure(site)
	check(not audio._upgrade.playing and not audio._location.playing and audio._last.is_empty(),
			"Muted upgrades and selections stay silent")
	audio.set_level(0.8)
	check(not audio._upgrade.playing and not audio._location.playing, "No replay on unmute")
	# Give the audio mixer a buffer interval to release the stopped playback.
	await create_timer(0.15).timeout
	audio.free()
	site.free()
	game.free()
	ui.free()
	# Leave time for the audio thread to retire the stopped WAV playback.
	await create_timer(0.15).timeout
	print("Academy audio: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
