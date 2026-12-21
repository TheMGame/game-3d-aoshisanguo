extends RefCounted
## Original effect banks have a fixed number of independent playback slots.
## A volley can overlap itself without cutting short an earlier hit or a cry.
signal played(cue: StringName)

const Bank := preload("res://assets/audio/rts/bank.gd")
const CUES := {
	50: &"destroy", 51: &"siege", 52: &"clash", 53: &"hoof", 55: &"bow",
	56: &"stone", 57: &"ballista", 59: &"vehicle_hit", 65: &"soldier_die",
	66: &"general_die", 67: &"civilservant_die", 68: &"wizard_die",
	69: &"stone_hit", 70: &"worker_die", 71: &"horse_die", 89: &"alarm",
}
var players: Array[AudioStreamPlayer] = []
var _slots: Dictionary[int, Array] = {}
var _next: Dictionary[int, int] = {}
var _game: RtsMatch
var _ui: Control
var _audio: Node
var _hoof_time := 0.0


func configure(audio: Node, ui: Control) -> void:
	_audio = audio
	_ui = ui
	_game = ui.match_game
	_game.combat.sound_requested.connect(_play)


func _play(event: int, index: int, point: Vector3) -> void:
	var level: float = _audio.level
	if level <= 0.0 or _game.paused or _game.finished:
		return
	# 0x5D78C0: only the faction alarm reaches other maps. Local sounds
	# attenuate in 32-pixel map cells, independently of camera zoom.
	var gain := -20.0 * (1.0 - level)
	if event != 89:
		if index != _game.active_map:
			return
		var offset := (point - _game.camera_rig().position).abs()
		var distance := (offset.x + offset.z) * 32.0
		if distance >= _ui.play_rect().size.x * 0.5:
			gain -= distance * level / 100.0
	if gain < -60.0:
		return
	var clips: Array = Bank.EVENTS[event]
	if not _slots.has(event):
		var slots: Array[AudioStreamPlayer] = []
		for clip: AudioStream in clips:
			var player := AudioStreamPlayer.new()
			player.stream = clip
			_audio.add_child(player)
			players.append(player)
			slots.append(player)
		_slots[event] = slots
	var slot: int = _next.get(event, 0)
	var voice: AudioStreamPlayer = _slots[event][slot]
	if voice.playing or voice.stream_paused:
		return
	_next[event] = (slot + 1) % clips.size()
	voice.volume_db = gain
	voice.play()
	played.emit(CUES[event])


func advance(delta: float) -> void:
	_hoof_time -= delta * _game.speed
	if _hoof_time > 0.0:
		return
	_hoof_time = 0.8
	for unit in _game.units:
		if unit.alive and unit.map_index == _game.active_map and unit._model.current_action == "mounted_walk" \
				and unit._model.horse != null and unit._model.horse.visible:
			_play(53, unit.map_index, unit.position)


func set_paused(paused: bool) -> void:
	for player in players:
		if player.playing or player.stream_paused:
			player.stream_paused = paused


func stop() -> void:
	for player in players:
		player.stop()
		player.stream_paused = false
	_hoof_time = 0.0
