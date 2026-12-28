extends ColorRect
## The in-match menu and its subpages share the ledger's 416 × 384 canvas.

signal restart_requested
signal exit_requested

const Art := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Audio := preload("res://ui/rts/match_audio.gd")
const PAPER := preload("res://ui/assets/opening/ledger.png")
const INK := Color("#361908")
const RED := Color("#781e0e")
const BRONZE := Color("#794624")
const WIDTH := 416
const LEFT := 48
const INNER := WIDTH - LEFT * 2
const SETTINGS_TOP := 76
const ROW := 43

var reveal := CheckButton.new()
var fast := CheckButton.new()
var debug := CheckButton.new()
var save := Button.new()
var load_game := Button.new()
var resume := Button.new()
var _sheet := Control.new()
var _main := Control.new()
var _settings := Control.new()
var _confirm := Control.new()
var _heading: Label
var _question: Label
var _restarting := false


func configure(game: Opening, sounds: Audio, show_debug: bool) -> void:
	name = "PauseMenu"
	color = Color(0.045, 0.028, 0.018, 0.47)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var vignette := Look.vignette(0.38)
	add_child(vignette)
	vignette.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Art.place(self, _sheet, Rect2(0, 0, WIDTH, 384))
	_sheet.draw.connect(_draw_sheet)
	_heading = _caption(_sheet, "", 32, 38, 26, RED)
	_heading.add_theme_font_override("font", Look.heading_font(0.45))
	for page in [_main, _settings, _confirm]:
		Art.place(_sheet, page, Rect2(Vector2.ZERO, _sheet.size))
	_build_menu(game)
	_build_settings(game, sounds, show_debug)
	_build_confirmation()
	_back()
	# The HUD recomputes the bounds of the playable area on viewport resize.
	resized.connect(_fit, CONNECT_DEFERRED)
	_fit()
	Look.crisp_text(self)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _fit() -> void:
	var area: Rect2 = get_parent().play_rect()
	var factor := minf(size.x / 800.0, size.y / 600.0)
	_sheet.scale = Vector2.ONE * factor
	var offset := (size - _sheet.size * factor) * 0.5
	offset.y = clampf(area.get_center().y - _sheet.size.y * factor * 0.5, 0.0, offset.y * 2.0)
	_sheet.position = offset.round()


func _build_menu(game: Opening) -> void:
	# The original menu (0x5C1D80, 0x5C2110) skips the tutorial-only slot.
	var goals := Button.new()
	var settings := Button.new()
	var restart := Button.new()
	var leave := Button.new()
	var buttons := [goals, save, load_game, settings, restart, resume, leave]
	var titles := ["任务目标", "保存进度", "载入进度", "游戏设置", "重新开始", "回到游戏", "退出游戏"]
	var keys := ["", "F2", "F3", "F5", "", "Esc", ""]
	for i in buttons.size():
		_action(_main, buttons[i], titles[i], keys[i], Rect2(108, 72 + 35 * i, 200, 24))
	goals.disabled = true
	goals.tooltip_text = "仅战役关卡有任务目标"
	settings.pressed.connect(open_settings)
	restart.pressed.connect(_ask.bind(true))
	leave.pressed.connect(_ask.bind(false))
	leave.tooltip_text = "退出本局，返回主菜单"
	var city := str(game.config.maps[game.active_map].label)
	_caption(_main, game.player_name + "  ·  " + city, 313, 26, 16, INK)


func _build_settings(game: Opening, sounds: Audio, show_debug: bool) -> void:
	_settings.draw.connect(_draw_rows)
	_toggle(reveal, "显示被建筑遮挡的人物", game.occlusion_reveal_enabled, SETTINGS_TOP)
	_toggle(fast, "双倍速度", game.speed == 2.0, SETTINGS_TOP + ROW)
	_volume(sounds, SETTINGS_TOP + 2 * ROW)
	_toggle(debug, "显示研究调试按钮", show_debug, SETTINGS_TOP + 3 * ROW)
	var back := Button.new()
	_action(_settings, back, "返回菜单", "Esc", Rect2(108, 308, 200, 28))
	back.pressed.connect(_back)
	if game.skirmish.is_empty():
		return
	var rules := game.skirmish
	var levels := preload("res://ui/rts/skirmish_lobby.gd").LEVELS
	_caption(_settings, "%s　%d 城　%d 名对手　难度%s" % [
		game.config.scenario_name, rules.cities, rules.ai, levels[rules.difficulty]], 253, 21, 14, INK)
	_caption(_settings, "当前科技%s　外交%s　%s灾祸　%s黑雾" % [levels[game.research.level],
		"可变" if rules.diplomacy else "固定", "有" if rules.disasters else "无",
		"有" if rules.fog else "无"], 276, 21, 14, Color("#542810"))


func _build_confirmation() -> void:
	_question = _caption(_confirm, "", 129, 40, 22, INK)
	_caption(_confirm, "未保存的进度将丢失。", 170, 30, 16, BRONZE)
	var yes := Button.new()
	var no := Button.new()
	_action(_confirm, yes, "确定", "Y", Rect2(79, 243, 120, 30))
	_action(_confirm, no, "取消", "Esc", Rect2(217, 243, 120, 30))
	yes.pressed.connect(_accept)
	no.pressed.connect(_back)


func _show_page(page: Control, title: String) -> void:
	_heading.text = title
	_main.visible = page == _main
	_settings.visible = page == _settings
	_confirm.visible = page == _confirm


func _back() -> void:
	_show_page(_main, "游戏菜单")


func open_settings() -> void:
	_show_page(_settings, "游戏设置")


func _ask(restarting: bool) -> void:
	_restarting = restarting
	_question.text = "确定重新开始本局吗？" if restarting else "确定退出本局，返回主菜单吗？"
	_show_page(_confirm, "重新开始" if restarting else "退出游戏")


func _accept() -> void:
	if _restarting:
		restart_requested.emit()
	else:
		exit_requested.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	if _confirm.visible:
		get_viewport().set_input_as_handled()
		if key in [KEY_N, KEY_ESCAPE]:
			_back()
		elif key == KEY_Y and not event.ctrl_pressed and not event.alt_pressed:
			_accept()
	elif _settings.visible and key == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_back()


func _caption(page: Control, text: String, y: int, height: int, pt: int, tint: Color) -> Label:
	var label := Art.caption(page, text, Rect2(34, y, WIDTH - 68, height), tint, true, pt)
	label.add_theme_font_override("font", Look.body_font(0.42))
	label.add_theme_color_override("font_shadow_color", Color("#ffedaf88"))
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label


func _ink(control: Control) -> void:
	control.add_theme_font_override("font", Look.body_font(0.5))
	control.add_theme_font_size_override("font_size", 17)
	control.add_theme_color_override("font_color", INK)
	control.add_theme_color_override("font_pressed_color", INK)
	for state in ["hover", "hover_pressed", "focus"]:
		control.add_theme_color_override("font_" + state + "_color", RED)


func _toggle(button: CheckButton, title: String, enabled: bool, y: int) -> void:
	button.name = title
	button.text = title
	button.button_pressed = enabled
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_ink(button)
	# Keep native keyboard and toggle behavior. The seal also spells out the state.
	button.add_theme_color_override("button_checked_color", Color.TRANSPARENT)
	button.add_theme_color_override("button_unchecked_color", Color.TRANSPARENT)
	for state in ["normal", "pressed", "hover", "hover_pressed", "focus"]:
		var tint := Color.TRANSPARENT if state in ["normal", "pressed"] else Color("#9842091b")
		var style := Look.flat(tint, Color.TRANSPARENT, 2, 0)
		style.content_margin_left = 31
		button.add_theme_stylebox_override(state, style)
	button.draw.connect(_draw_switch.bind(button))
	Art.place(_settings, button, Rect2(LEFT, y + 2, INNER, ROW - 4))


func _draw_switch(button: CheckButton) -> void:
	var on := button.button_pressed
	var field := Rect2(INNER - 64, 7, 60, 25)
	var fill := Color("#175348") if on else Color("#544030")
	var edge := Look.GOLD_BRIGHT if button.is_hovered() else Color("#ab8146")
	button.draw_style_box(Look.flat(Color("#40230f"), Color("#e7bc72"), 13, 0), field.grow(1))
	button.draw_style_box(Look.flat(fill, edge, 12, 0), field)
	var center := field.get_center() + Vector2(17 if on else -17, 0)
	button.draw_circle(center, 10, Color("#3c2411"), true, -1, true)
	button.draw_circle(center, 9, Color("#cd9746"), true, -1, true)
	button.draw_circle(center - Vector2(0, 1), 8, Color("#fbe1a4"), true, -1, true)
	button.draw_circle(center, 5.5, Color("#b6833d"), false, 1, true)
	button.draw_string(Look.body_font(0.5), Vector2(field.position.x + (6 if on else 27), 25),
			"开" if on else "关", HORIZONTAL_ALIGNMENT_CENTER, 27, 14, Look.GOLD_BRIGHT)


func _volume(sounds: Audio, y: int) -> void:
	var title := Art.caption(_settings, "语音和音效", Rect2(LEFT + 31, y, 96, ROW), INK, false, 17)
	_ink(title)
	title.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	var slider := sounds.volume_slider()
	Art.place(_settings, slider, Rect2(LEFT + 121, y + 5, 150, ROW - 10))
	slider.add_theme_icon_override("grabber", preload("res://ui/assets/hud/tax_knob.svg"))
	slider.add_theme_icon_override("grabber_highlight", slider.get_theme_icon("grabber"))
	for state in ["slider", "grabber_area", "grabber_area_highlight"]:
		var fill := Color("#392215") if state == "slider" else Color("#267264")
		var track := Look.flat(fill, Color("#ae7e3c"), 4, 0)
		track.content_margin_top = 4
		track.content_margin_bottom = 4
		slider.add_theme_stylebox_override(state, track)
	var value := Art.caption(_settings, "%d%%" % slider.value, Rect2(WIDTH - LEFT - 49, y, 46, ROW), RED, false, 15)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_override("font", Look.body_font(0.6))
	value.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	slider.value_changed.connect(func(amount: float): value.text = "%d%%" % amount)


func _action(page: Control, button: Button, title: String, key: String, rect: Rect2) -> void:
	button.name = title
	button.text = title
	button.focus_mode = FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	Look.style_button(button, button == resume, 0, 0)
	button.add_theme_font_override("font", Look.body_font(0.55))
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_color", Color("#ffd95e"))
	button.add_theme_color_override("font_disabled_color", Color("#a59c8a"))
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := button.get_theme_stylebox(state) as StyleBoxFlat
		style.set_corner_radius_all(2)
	button.draw.connect(_draw_trim.bind(button))
	Art.place(page, button, rect)
	if not key.is_empty():
		var hint := Art.caption(button, key, Rect2(rect.size.x - 37, 0, 30, rect.size.y), Look.GOLD, true, 12)
		hint.add_theme_font_override("font", Look.BODY_FILE)
		hint.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)


func _draw_trim(button: Button) -> void:
	var bevel := Rect2(Vector2.ZERO, button.size).grow(-2)
	var light := Color("#ffce7366") if not button.disabled else Color("#b4a89144")
	var dark := Color("#0e0605bc")
	var down := button.get_draw_mode() == BaseButton.DRAW_PRESSED
	button.draw_line(bevel.position, Vector2(bevel.end.x, bevel.position.y), dark if down else light)
	button.draw_line(Vector2(bevel.position.x, bevel.end.y), bevel.end, light if down else dark)
	for x in [6.0, button.size.x - 6.0]:
		var stud := Vector2(x, button.size.y * 0.5)
		button.draw_circle(stud, 2.3, dark, true, -1, true)
		button.draw_circle(stud, 1.7, light, true, -1, true)
		button.draw_circle(stud - Vector2(0.4, 0.6), 0.9, light, true, -1, true)


func _draw_sheet() -> void:
	var bounds := Rect2(Vector2.ZERO, _sheet.size)
	_sheet.draw_style_box(Look.flat(Color("#1e0e07"), Color.TRANSPARENT, 3, 0, 0, 16), bounds.grow(-2))
	_sheet.draw_texture_rect(PAPER, bounds, false)
	for side in [-1, 1]:
		var tip := Vector2(WIDTH / 2 + 70 * side, 52)
		_sheet.draw_line(tip, tip + Vector2(58 * side, 0), Color("#85482099"), 1)
		_sheet.draw_colored_polygon(PackedVector2Array([tip + Vector2(-5, 0), tip + Vector2(0, 3),
				tip + Vector2(5, 0), tip - Vector2(0, 3)]), BRONZE)


func _draw_rows() -> void:
	for i in 5:
		var y := SETTINGS_TOP + ROW * i
		_settings.draw_line(Vector2(LEFT, y), Vector2(WIDTH - LEFT, y), Color("#72371157"), 1)
		_settings.draw_line(Vector2(LEFT, y + 1), Vector2(WIDTH - LEFT, y + 1), Color("#ffeaad66"), 1)
		if i == 4:
			break
		var center := Vector2(LEFT + 14, y + ROW * 0.5)
		_settings.draw_circle(center, 5, BRONZE, false, 1, true)
		_settings.draw_circle(center, 2.5, RED, true, -1, true)
