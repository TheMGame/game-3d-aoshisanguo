extends Node
## Sound IDs refer to the event table in snd.lib, not the WAV directory order.
const Bank := preload("res://assets/audio/rts/bank.gd")
const SETTINGS := "user://rts_audio.cfg"
const VOICES := {
	"worker": [44, 45], "swordsman": [27, 28], "spearman": [29, 30], "archer": [31, 32],
	"warrior": [35, 36], "defender": [150, 151], "mystic": [39, 40], "strategist": [37, 38],
}
const BUILDINGS := {
	"market": 0, "barracks": 3, "spear_barracks": 4, "bow_barracks": 5,
	"arsenal": 6, "shipyard": 7, "workshop": 10, "stable": 11, "warehouse": 15,
	"office": 16, "house": 17, "house_alt": 17, "inn": 18, "farm": 19, "elite_barracks": 135,
}
const TREE := 20
const GATE := 21
const MINE := 9
const CHOP := 60
const HAMMER := 61
const CLICK := 90
const ERROR := 91
const COMPLETE := 93
const LABOR_READY := 87
const SOLDIER_READY := 49
const GATE_TOGGLE := 75
const IMPACT := RtsUnit.TOOL_IMPACT
const WORK := {"chop_tree_2": CHOP, "kneel_hammer": HAMMER}

var level := 0.8
var _ui: Control
var _game: RtsMatch
var _voice := AudioStreamPlayer.new()
var _interface := AudioStreamPlayer.new()
var _report := AudioStreamPlayer.new()
var _location := AudioStreamPlayer.new()
var _impacts: Dictionary[int, AudioStreamPlayer] = {}
var _last: Dictionary[int, int] = {}
var _variant: Dictionary[int, int] = {}
var _swing: Dictionary[RtsUnit, int] = {}
var _command_frame := -1


func _ready() -> void:
	var settings := ConfigFile.new()
	if settings.load(SETTINGS) == OK:
		level = clampf(float(settings.get_value("audio", "level", level)), 0.0, 1.0)
	for player in [_voice, _interface, _report, _location]:
		add_child(player)
	for event: int in WORK.values():
		var player := AudioStreamPlayer.new()
		_impacts[event] = player
		add_child(player)
	set_process(false)


func configure(ui: Control) -> void:
	_ui = ui
	_game = ui.match_game
	_game.structure_completed.connect(_completed)
	_game.unit_ready.connect(_ready_unit)
	ui.source.order_accepted.connect(_accepted)
	ui.source.placement_rejected.connect(reject)
	ui.source.gate_toggled.connect(_gate)
	set_process(true)
	process_priority = 50


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var button := get_viewport().gui_get_hovered_control() as BaseButton
		if button != null and get_parent().is_ancestor_of(button):
			if button.disabled:
				reject()
			else:
				click()


func click() -> void:
	_play(_interface, CLICK, -7.0, 70)


func reject() -> void:
	_play(_interface, ERROR, -3.0, 150)


func select_unit(unit: RtsUnit, command := false) -> void:
	var key: String = unit.data.model if unit.kind == "general" else unit.kind
	if unit.side != 0 or not VOICES.has(key):
		return
	_location.stop()
	_play(_voice, VOICES[key][int(command)], -1.0, 220)


func _accepted(unit: RtsUnit) -> void:
	# One response per input, even when a command is dispatched to a whole group.
	var frame := Engine.get_process_frames()
	if frame == _command_frame or unit not in _ui.selected_units:
		return
	_command_frame = frame
	select_unit(unit, true)


func select_structure(building: RtsStructure) -> void:
	if not building.is_complete() or not BUILDINGS.has(building.kind):
		click()
		return
	_play(_location, BUILDINGS[building.kind], -3.0, 250)


func select_resource(tree: WoodSource) -> void:
	_play(_location, TREE if tree.resource_kind == "wood" else MINE, 0.0, 200)


func select_gate() -> void:
	_play(_location, GATE, -2.0, 200)


func _gate(index: int) -> void:
	if index == _game.active_map:
		_play(_location, GATE_TOGGLE, -1.0, 100)


func _completed(building: RtsStructure) -> void:
	if building.side == 0:
		_play(_report, COMPLETE, -2.0, 250)


func _ready_unit(unit: RtsUnit) -> void:
	if unit.side == 0:
		_play(_report, LABOR_READY if unit.kind == "worker" else SOLDIER_READY, -2.0, 200)


func _play(player: AudioStreamPlayer, event: int, gain: float, cooldown_ms: int) -> void:
	var now := Time.get_ticks_msec()
	if level <= 0.0 or (event in _last and now - _last[event] < cooldown_ms):
		return
	_last[event] = now
	var clips: Array = Bank.EVENTS[event]
	var index: int = _variant.get(event, 0)
	_variant[event] = (index + 1) % clips.size()
	player.stream = clips[index]
	player.volume_db = linear_to_db(level) + gain
	player.play()


func _process(_delta: float) -> void:
	if _game.paused or _game.finished or level <= 0.0:
		return
	for unit in _game.units:
		if (unit.kind != "worker" or unit.map_index != _game.active_map or not unit.alive
				or unit.indoors or unit.in_training or not unit.visible or unit.orders.is_empty()):
			_swing.erase(unit)
			continue
		var action := unit._model.current_action
		var anim := unit._model.anim
		if not WORK.has(action) or anim == null or not anim.is_playing():
			_swing.erase(unit)
			continue
		var event: int = WORK[action]
		var order := unit.orders[0]
		if order.map_index != unit.map_index or not _working(unit, order, event):
			_swing.erase(unit)
			continue
		if anim.current_animation_position + 0.00001 < anim.current_animation_length * IMPACT[action]:
			_swing[unit] = event
		elif _swing.get(unit) == event:
			_swing.erase(unit)
			_strike(event, unit.position)


func _working(unit: RtsUnit, order: RtsOrder, event: int) -> bool:
	if event == HAMMER:
		return order.kind in [RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR]
	if order.kind != RtsOrder.Kind.GATHER or unit.cargo_material >= unit.carry_capacity():
		return false
	return order.option == ("wood" if event == CHOP else "iron")


func _strike(event: int, point: Vector3) -> void:
	var view: Rect2 = _ui.play_rect()
	var at := _game.camera().unproject_position(point)
	if not view.has_point(at):
		return
	var delta := (at - view.get_center()).abs() / view.size
	var gain := -2.0 - 12.0 * (delta.x + delta.y)
	_play(_impacts[event], event, gain, 190)


func stop_world() -> void:
	_swing.clear()
	_location.stop()
	for player in _impacts.values():
		player.stop()


func set_level(value: float) -> void:
	var previous := level
	level = clampf(value, 0.0, 1.0)
	if level <= 0.0:
		stop_world()
		_voice.stop()
		_report.stop()
		_interface.stop()
	elif previous > 0.0:
		for player: AudioStreamPlayer in get_children():
			if player.playing:
				player.volume_db += linear_to_db(level / previous)


func add_volume_control(parent: Control) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var title := Label.new()
	title.text = "语音和音效 %d%%" % roundi(level * 100.0)
	title.custom_minimum_size.x = 130
	row.add_child(title)
	var slider := HSlider.new()
	slider.custom_minimum_size.x = 150
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value = roundf(level * 100.0)
	row.add_child(slider)
	slider.value_changed.connect(func(value: float):
		title.text = "语音和音效 %d%%" % roundi(value)
		set_level(value / 100.0))
	slider.drag_ended.connect(func(changed: bool):
		if changed:
			click())
	slider.tree_exiting.connect(_save_level.bind(level))


func _save_level(previous: float) -> void:
	if is_equal_approx(previous, level):
		return
	var settings := ConfigFile.new()
	settings.set_value("audio", "level", level)
	if settings.save(SETTINGS) != OK:
		push_warning("无法保存音效音量。")
