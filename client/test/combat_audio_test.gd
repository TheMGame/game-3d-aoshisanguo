extends SceneTree
## Godot --headless --path client --script res://test/combat_audio_test.gd
## Tick only the attacker and live projectiles so nearby idle units cannot
## contribute sounds to a strike under test.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Effects := preload("res://ui/rts/match_audio.gd")
const STEP := Opening.STEP_SECONDS
const EVENTS := {
	&"clash": 52, &"siege": 51, &"bow": 55, &"ballista": 57, &"vehicle_hit": 59,
	&"stone": 56, &"stone_hit": 69, &"soldier_die": 65, &"worker_die": 70, &"alarm": 89,
}
var ui: Control
var game: Opening
var audio: Effects
var actor: RtsUnit
var victim: RtsUnit
var heard: Array[StringName] = []
var times: Array[float] = []
var clock := 0.0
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
	root.size = Vector2i(1600, 900)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.fog = false
	game.skirmish.terrain_3d = "--terrain-3d" in OS.get_cmdline_user_args()
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	audio = ui.sounds
	audio.set_process(false)
	audio.set_level(0.8)
	audio.combat_audio.played.connect(_heard)
	await process_frame
	if check(_place(), "Unobstructed combat lane"):
		# Let spawned meshes register before replacing any character models.
		await process_frame
		_overlap()
		_melee("swordsman")
		victim.change_role("ballista", game.config.units.ballista)
		_melee("swordsman")
		victim.change_role("spearman", game.config.units.spearman)
		for kind in ["swordsman", "spearman", "gold_spearman", "axeman"]:
			_melee(kind)
		_generals()
		_filters()
		actor.position = victim.position + Vector3.LEFT * 5
		for kind in ["archer", "crossbowman", "ballista"]:
			victim.health = victim.data.hp
			_ranged(kind, victim)
		_stone()
		_alarm()
		_casualties()
		_siege()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Combat audio: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _place() -> bool:
	var region := game.maps[0]
	for z in range(36, 52):
		for x in range(38, 82):
			if not region.is_free(Rect2i(x, z, 7, 1)):
				continue
			var point := region.cell_center(Vector2i(x + 5, z))
			victim = game.spawn_unit("worker", 1, 0, point)
			actor = game.spawn_unit("swordsman", 0, 0, point + Vector3.LEFT)
			game.center_camera(point)
			game._update_exploration()
			return true
	return false


func _heard(cue: StringName) -> void:
	heard.append(cue)
	times.append(clock)
	if not check(EVENTS.has(cue), "Unexpected combat cue %s" % cue):
		return
	var clips: Array = Effects.Bank.EVENTS[EVENTS[cue]]
	check(audio.combat_audio.players.any(func(p: AudioStreamPlayer):
		return p.playing and p.stream is AudioStreamWAV and p.stream in clips and p.pitch_scale == 1.0 \
				and p.stream.get_length() > 0 and p.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED),
			"%s plays a non-looping sample from event %d at its original pitch" % [cue, EVENTS[cue]])


func _advance(steps: int) -> void:
	for i in steps:
		clock += STEP
		audio._process(STEP)


func _reset_audio() -> void:
	audio.stop_world()
	heard.clear()
	times.clear()
	clock = 0.0


func _overlap() -> void:
	_reset_audio()
	for i in 7:
		game.combat.sound_requested.emit(52, 0, victim.position)
	var playing := audio.combat_audio.players.filter(func(p): return p.playing)
	if check(heard.count(&"clash") == 6 and playing.size() == 6, "Six melee buffers overlap without stealing voices"):
		for i in 6:
			var file := "sword1.wav" if i < 3 else "sword.wav"
			check(playing[i].stream.resource_path.get_file() == file, "Event 52 slot %d uses %s" % [i, file])


func _begin(target: Node3D) -> void:
	_reset_audio()
	actor.clear_orders()
	actor.cooldown = 0.0
	var order := RtsOrder.new(RtsOrder.Kind.ATTACK, actor.map_index, target.global_position, target)
	check(game.command(actor, order), actor.kind + " can attack")
	_strike(target)


func _strike(target: Node3D) -> void:
	if target == victim:
		game._tick_unit(actor, STEP)
	elif not actor.orders.is_empty():
		game._gate_posts[actor.map_index].execute(actor, actor.orders[0], STEP)


func _melee(kind: String, stats := {}) -> void:
	if actor.kind != kind or kind == "general":
		actor.change_role(kind, game.config.units[kind] if stats.is_empty() else stats)
	victim.health = victim.data.hp
	var hp := victim.health
	var expected := [] if victim.kind == "worker" else [&"clash"]
	if victim.kind == "ballista":
		expected = [&"vehicle_hit"]
	_begin(victim)
	check(victim.health < hp and victim.alive and heard == expected,
			"%s hits %s on the damage step, heard %s" % [actor.data.model, victim.kind, heard])
	var after := victim.health
	_strike(victim)
	_advance(44)
	check(heard == expected, "%s cooldown and animation add no further cues" % actor.data.model)
	check(victim.health == after, "Audio never reapplies " + kind + " damage")


func _generals() -> void:
	var styles := ["warrior", "mystic", "defender", "strategist"]
	for stats: Dictionary in game.config.get("generals", {}).values():
		if not styles.has(stats.model):
			continue
		_melee("general", stats)
		styles.erase(stats.model)
	check(styles.is_empty(), "All four general models were exercised")


func _ranged(kind: String, target: Node3D) -> void:
	actor.change_role(kind, game.config.units[kind])
	var cue := &"ballista" if kind == "ballista" else &"bow"
	var shots := 3 if kind == "crossbowman" else 1
	var hp: float = target.health
	_begin(target)
	check(actor.bow_target == target and heard.is_empty(), kind + " stays silent while drawing")
	for tick in 60:
		if not game.combat._arrows.is_empty():
			break
		_advance(1)
		_strike(target)
	check(heard == [cue] and hp == target.health, kind + " release precedes impact")
	game.combat.restore_projectile_visuals()
	check(heard == [cue], kind + " restoring airborne visuals does not replay the release")
	var synced := true
	var hits := 0
	for tick in range(1, 26):
		_advance(1)
		game.combat.tick_arrows(STEP)
		if target.health < hp:
			hp = target.health
			hits += 1
		# The second and third bolts leave three simulation steps apart.
		if heard.count(cue) != mini(shots, 1 + floori(tick / 3.0)):
			synced = false
	check(synced and hits == shots and heard.size() == shots and game.combat._arrows.is_empty(),
			"%s plays once per release with silent impacts, heard %s" % [kind, heard])
	for i in range(1, times.size()):
		check(is_equal_approx(times[i] - times[i - 1], 3.0 * STEP), "Crossbow releases three ticks apart")


func _filters() -> void:
	actor.change_role("swordsman", game.config.units.swordsman)
	victim.health = victim.data.hp
	_begin(victim)
	var playing := audio.combat_audio.players.filter(func(p): return p.playing)
	if check(playing.size() == 1 and heard == [&"clash"], "A nearby melee contact uses one voice"):
		var player: AudioStreamPlayer = playing[0]
		check(is_equal_approx(player.volume_db, -4.0), "Nearby sound follows the 80 percent effects setting")
		game.paused = true
		_advance(1)
		game.combat.sound_requested.emit(55, 0, victim.position)
		_advance(40)
		check(player.stream_paused and heard.size() == 1, "Pause holds active sounds and blocks new releases")
		var gain := player.volume_db
		audio.set_level(0.4)
		check(is_equal_approx(player.volume_db, gain + linear_to_db(0.5)), "Volume applies to paused combat sounds")
		game.paused = false
		_advance(10)
		check(not player.stream_paused and heard == [&"clash"], "Resume continues the original contact without duplicates")
	audio.set_level(0.0)
	check(audio.combat_audio.players.all(func(p): return not p.playing), "Mute stops all combat voices")
	var before := victim.health
	_begin(victim)
	audio.set_level(0.8)
	_advance(44)
	check(victim.health < before and heard.is_empty(), "A muted hit is not deferred until unmute")
	game.center_camera(victim.position + Vector3.RIGHT * 42)
	before = victim.health
	_begin(victim)
	playing = audio.combat_audio.players.filter(func(p): return p.playing)
	var offset := (victim.position - game.camera_rig().position).abs()
	var distance := (offset.x + offset.z) * 32.0
	if check(distance >= ui.play_rect().size.x * 0.5 and victim.health < before and heard == [&"clash"]
			and playing.size() == 1, "A distant fight on the current map remains audible"):
		check(is_equal_approx(playing[0].volume_db, -4.0 - distance * 0.008), "Offscreen volume uses map distance")
	game.center_camera(victim.position)
	_begin(victim)
	ui._switch(1)
	game.combat.sound_requested.emit(55, 0, victim.position)
	_advance(44)
	check(heard == [&"clash"] and audio.combat_audio.players.all(func(p): return not p.playing),
			"Changing maps stops existing sounds and ignores subsequent releases from the old map")
	ui._switch(0)
	game.center_camera(victim.position)


func _stone() -> void:
	_reset_audio()
	actor.change_role("swordsman", game.config.units.swordsman)
	actor.position = victim.position + Vector3.LEFT * 3 + Vector3.UP * 6
	actor.clear_orders()
	actor.cooldown = 0.0
	victim.health = victim.data.hp
	var hp := victim.health
	game.combat._attack(actor, victim, victim.position + Vector3.UP, STEP, true)
	check(heard == [&"stone"] and victim.health == hp, "A defender launches a stone with no immediate damage")
	for tick in 32:
		_advance(1)
		game.combat.tick_arrows(STEP)
		if victim.health < hp or heard.size() > 1:
			break
	check(victim.health < hp and heard == [&"stone", &"stone_hit"] and game.combat._arrows.is_empty(),
			"The stone impact and damage occur on the same simulation step")
	actor.position = victim.position + Vector3.LEFT


func _alarm() -> void:
	var start := game.elapsed
	ui._switch(1)
	_reset_audio()
	game.combat._hit(actor, 1.0, false, victim.side)
	check(heard == [&"alarm"], "A surviving friendly unit raises an alarm even on another map")
	_reset_audio()
	game.combat._hit(actor, 1.0, false, victim.side)
	check(heard.is_empty(), "Further damage in the same period does not repeat the alarm")
	game.elapsed += 312.0 * STEP
	game.combat._hit(actor, 1.0, false, victim.side)
	check(heard == [&"alarm"], "A new period allows another alarm")
	game.elapsed = start
	ui._switch(0)
	game.center_camera(victim.position)


func _casualties() -> void:
	victim.health = 1.0
	_begin(victim)
	check(not victim.alive and heard == [&"clash", &"soldier_die"], "A fatal melee strike and soldier cry coincide")
	game.combat._hit(victim, 10.0, false, actor.side)
	check(heard.size() == 2, "A fallen soldier cannot cry twice")
	victim = game.spawn_unit("worker", 1, 0, actor.position + Vector3.RIGHT)
	victim.health = 1.0
	game._update_exploration()
	_begin(victim)
	check(not victim.alive and heard == [&"worker_die"], "A worker's fatal hit plays only the worker cry")


func _siege() -> void:
	ui._switch(2)
	var post := game._gate_posts[2]
	var gate := post.gate
	game.center_camera(post._contact)
	actor = game.spawn_unit("swordsman", 0, 2, post._contact)
	var hp := gate.health
	_begin(gate)
	check(gate.health < hp and heard == [&"siege"], "Gate damage plays event 51 on contact")
	_advance(44)
	check(heard == [&"siege"], "The gate strike adds no delayed contacts")
	actor.position = post.approach
	_ranged("archer", gate)
