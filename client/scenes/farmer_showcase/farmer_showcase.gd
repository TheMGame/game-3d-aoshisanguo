extends Control

const INK := Color("#dfebe3")
const MUTED := Color("#a3b9ae")
const GOLD := Color("#ebc683")
const ROSTER := [
	["民夫", "farmer_work_rig"], ["弓兵", "archer"], ["弩兵", "crossbowman"],
	["枪兵", "spearman"], ["金枪兵", "gold_spearman"], ["刀兵", "swordsman"], ["斧头兵", "axeman"],
	["攻击武将", "warrior"], ["防御武将", "defender"], ["智力武将", "strategist"], ["异人武将", "mystic"],
	["商人", "merchant"], ["商人的挑夫", "merchant_porter"],
]
const HEADINGS := {
	"idle": "待机与移动", "hoe_lift": "劳作", "pick_throw": "投掷", "fall_back_a": "倒地",
	"chop_tree": "伐木", "raise_bow": "射箭", "hit": "受击与倒地",
}
const ROTATION_DEGREES_PER_PIXEL := 0.4

@onready var camera: Camera3D = %Camera
@onready var facing: Node3D = %Facing
@onready var controls: VBoxContainer = %Controls
@onready var characters: Array[CharacterModel] = [%Farmer, %Archer]

var character: CharacterModel
var motion_list: VBoxContainer
var character_title: Label

var player: AnimationPlayer
var motions: Array
var active_motion := 0
var camera_angle := 0
var speed := 1.0
var motion_buttons: Array[Button] = []
var dragging_character := false
var rotated_character := false
var view_buttons: Array[Button] = []
var title_label: Label
var source_label: Label
var time_label: Label
var play_button: Button
var timeline: HSlider


func _ready() -> void:
	while characters.size() < ROSTER.size():
		var model := CharacterModel.new()
		model.visible = false
		facing.add_child(model)
		characters.append(model)
	theme = _make_theme()
	_build_sidebar()
	_build_preview_controls()
	set_camera_angle(0)
	_select_character(0)


func _build_sidebar() -> void:
	var picker := OptionButton.new()
	for entry: Array in ROSTER:
		picker.add_item(entry[0])
	picker.item_selected.connect(_select_character)
	controls.add_child(picker)
	_button(controls, "对比两套民夫骨架", func() -> void:
		get_tree().change_scene_to_file("res://scenes/farmer_comparison/farmer_comparison.tscn"))
	controls.add_child(_label("动作库", 24, INK))
	motion_list = VBoxContainer.new()
	controls.add_child(motion_list)

	controls.add_child(HSeparator.new())
	controls.add_child(_label("镜头", 14, GOLD))
	var views := HBoxContainer.new()
	controls.add_child(views)
	view_buttons.append(_button(views, "俯视", set_camera_angle.bind(0), true))
	view_buttons.append(_button(views, "平视", set_camera_angle.bind(1), true))
	view_buttons.append(_button(views, "高俯视", set_camera_angle.bind(2), true))


func _select_character(index: int) -> void:
	var selected := characters[index]
	if selected.anim == null and not selected.setup("res://assets/characters/" + str(ROSTER[index][1])):
		return
	for i in characters.size():
		characters[i].visible = i == index
		if i != index and characters[i].anim != null:
			characters[i].anim.stop()
	character = characters[index]
	rotated_character = false
	player = character.anim
	motions = character.meta["actions"]
	character_title.text = str(ROSTER[index][0]) + "动作展示"
	for child in motion_list.get_children():
		motion_list.remove_child(child)
		child.queue_free()
	motion_buttons.clear()
	_build_motion_list()
	select_motion(0)


func _build_motion_list() -> void:
	var filter := OptionButton.new()
	filter.add_item("原有动作")
	filter.visible = motions.any(func(motion: Dictionary) -> bool: return motion.has("group"))
	motion_list.add_child(filter)
	var sections: Array[Control] = []
	var section_groups: Array[int] = []
	var group := 0
	var grid: GridContainer
	for i in motions.size():
		var motion: Dictionary = motions[i]
		var heading: String = HEADINGS.get(motion["name"], "")
		if motion.has("group") and (i == 0 or motions[i - 1].get("group", "") != motion["group"]):
			heading = "帝国时代 IV · " + str(motion["group"])
			group = filter.item_count
			filter.add_item("dg-" + str(motion["group"]))
			filter.set_item_metadata(group, i)
		if motion.has("section") and (i == 0 or motions[i - 1].get("section") != motion["section"]):
			heading = motion["section"]
		if grid == null or not heading.is_empty():
			var caption := _label(heading, 14, GOLD)
			motion_list.add_child(caption)
			grid = GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 6)
			grid.add_theme_constant_override("v_separation", 5)
			motion_list.add_child(grid)
			for section: Control in [caption, grid]:
				section.visible = group == 0
				sections.append(section)
				section_groups.append(group)
		var button := _button(grid, motion["label"], select_motion.bind(i), true)
		if motion.has("section"):
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.custom_minimum_size.x = 120
		button.tooltip_text = motion["reference"]
		motion_buttons.append(button)
	filter.set_item_metadata(0, 0)
	filter.item_selected.connect(func(index: int) -> void:
		for i in sections.size():
			sections[i].visible = section_groups[i] == index
		select_motion(int(filter.get_item_metadata(index))))


func _build_preview_controls() -> void:
	var preview := $Layout/Preview as Control
	var viewport_container := $Layout/Preview/ViewportContainer as SubViewportContainer
	viewport_container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	viewport_container.gui_input.connect(_rotate_character.bind(viewport_container))
	var heading := VBoxContainer.new()
	heading.position = Vector2(29, 23)
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.add_child(heading)
	character_title = _label("", 27, INK)
	heading.add_child(character_title)
	title_label = _label("", 16, GOLD)
	heading.add_child(title_label)
	heading.add_child(_label("按住左键拖动旋转", 14, MUTED))

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(Color("#141e1cea"), Color("#4b5e53"), 8, 14))
	preview.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_left = 24
	panel.offset_right = -24
	panel.offset_top = -122
	panel.offset_bottom = -22

	var playback := VBoxContainer.new()
	playback.add_theme_constant_override("separation", 5)
	panel.add_child(playback)
	var details := HBoxContainer.new()
	playback.add_child(details)
	source_label = _label("", 14, MUTED)
	source_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_child(source_label)
	time_label = _label("", 14, MUTED)
	details.add_child(time_label)

	timeline = HSlider.new()
	timeline.step = 0.001
	timeline.custom_minimum_size.y = 18
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline.value_changed.connect(_scrub)
	playback.add_child(timeline)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	playback.add_child(buttons)
	play_button = _button(buttons, "暂停", _toggle_play)
	_button(buttons, "重播", _replay)
	_button(buttons, "← 上一帧", _step_frame.bind(-1))
	_button(buttons, "下一帧 →", _step_frame.bind(1))
	var rates := OptionButton.new()
	rates.add_item("0.25×")
	rates.add_item("0.5×")
	rates.add_item("1×")
	rates.select(2)
	rates.custom_minimum_size.x = 86
	rates.item_selected.connect(_set_rate)
	buttons.add_child(rates)


func select_motion(index: int) -> void:
	active_motion = index
	var motion: Dictionary = motions[index]
	set_camera_angle(camera_angle)
	# Centre both sets of hooves and the handler on the turntable.
	character.position = Vector3(-0.46, 0, 0.56) if "PackHorse" in motion["props"] else Vector3.ZERO
	title_label.text = motion["label"]
	%ChoppingTarget.visible = "Axe" in motion["props"]
	source_label.text = motion["reference"]
	var missing_props: Array = motion.get("missing_props", [])
	if not missing_props.is_empty():
		source_label.text += " · 缺少素材（%s）" % "、".join(missing_props)
	if not rotated_character:
		facing.rotation_degrees.y = 90.0 + int(motion["direction"]) * 45.0
	for i in motion_buttons.size():
		motion_buttons[i].set_pressed_no_signal(i == index)
	_replay()


func _rotate_character(event: InputEvent, viewport_container: Control) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging_character = event.pressed
		viewport_container.accept_event()
	elif event is InputEventMouseMotion and dragging_character:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			dragging_character = false
			return
		if not is_zero_approx(event.relative.x):
			rotated_character = true
			facing.rotation_degrees.y = wrapf(
				facing.rotation_degrees.y + event.relative.x * ROTATION_DEGREES_PER_PIXEL,
				-180.0, 180.0
			)
		viewport_container.accept_event()


func set_camera_angle(index: int) -> void:
	camera_angle = index
	var angles := [32.0, 8.0, 47.0]
	var angle := deg_to_rad(float(angles[index]))
	var mounted := not motions.is_empty() and String(motions[active_motion].name).begins_with("mounted_")
	camera.size = 4.90 if mounted else 3.95
	var target := Vector3(0.0, 0.97 if mounted else 0.62, 0.0)
	camera.position = target + Vector3(0.0, sin(angle), cos(angle)) * 8.0
	camera.look_at(target, Vector3.UP)
	for i in view_buttons.size():
		view_buttons[i].set_pressed_no_signal(i == index)


func _process(_delta: float) -> void:
	if player == null or player.assigned_animation.is_empty():
		return
	var time := player.current_animation_position
	timeline.set_value_no_signal(time)
	var motion: Dictionary = motions[active_motion]
	var frame := _frame_at(motion, time) + 1
	time_label.text = "%d / %d 帧    %.2f 秒" % [frame, motion["frames"], time]
	play_button.text = "暂停" if player.is_playing() else "播放"


func _replay() -> void:
	player.stop()
	character.set_speed(speed)
	character.play(motions[active_motion]["name"])
	player.advance(0.0)
	timeline.max_value = player.current_animation_length
	timeline.set_value_no_signal(0.0)


func _toggle_play() -> void:
	if player == null:
		return
	if player.is_playing():
		player.pause()
	elif is_equal_approx(player.current_animation_position, player.current_animation_length):
		_replay()
	else:
		player.play(StringName(motions[active_motion]["name"]))


func _scrub(time: float) -> void:
	if player == null or player.assigned_animation.is_empty():
		return
	player.pause()
	player.seek(time, true)


func _frame_at(motion: Dictionary, time: float) -> int:
	if motion.has("frame_times"):
		var times: Array = motion["frame_times"]
		return clampi(times.bsearch(time + 0.00001, false) - 1, 0, times.size() - 1)
	return mini(roundi(time / float(motion["frame_step"])), int(motion["frames"]) - 1)


func _step_frame(direction: int) -> void:
	var motion: Dictionary = motions[active_motion]
	var step: float = motion["frame_step"]
	var last := int(motion["frames"]) - 1
	var frame := _frame_at(motion, player.current_animation_position)
	var next := frame + direction
	next = posmod(next, last + 1) if motion["loop"] else clampi(next, 0, last)
	_scrub(float(motion["frame_times"][next]) if motion.has("frame_times") else next * step)


func _set_rate(index: int) -> void:
	speed = [0.25, 0.5, 1.0][index]
	character.set_speed(speed)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_toggle_play()
		get_viewport().set_input_as_handled()


func _button(parent: Container, caption: String, callback: Callable, toggle := false) -> Button:
	var button := Button.new()
	button.text = caption
	button.toggle_mode = toggle
	button.custom_minimum_size.y = 30
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(button)
	button.pressed.connect(callback)
	return button


func _label(caption: String, point_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", point_size)
	label.add_theme_color_override("font_color", color)
	return label


func _make_theme() -> Theme:
	var result := Theme.new()
	result.default_font_size = 14
	for control in ["Button", "OptionButton"]:
		result.set_stylebox("normal", control, _style(Color("#23342e"), Color("#3a5046"), 5, 6))
		result.set_stylebox("hover", control, _style(Color("#30463c"), Color("#768f7a"), 5, 6))
		result.set_stylebox("pressed", control, _style(Color("#594a2e"), Color("#b79357"), 5, 6))
		result.set_stylebox("focus", control, _style(Color.TRANSPARENT, GOLD, 5, 6))
		result.set_color("font_color", control, INK)
		result.set_color("font_pressed_color", control, Color("#ffe4a9"))
	result.set_color("font_color", "Label", INK)
	return result


func _style(fill: Color, edge: Color, radius: int, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style
