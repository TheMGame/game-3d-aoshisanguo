extends Control

const Art := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const SaveDialog := preload("res://ui/rts/save_dialog.gd")
const MATCH := "res://scenes/mvp/multi03_opening.tscn"
const SPEEDS := [0.5, 1.0, 1.5, 2.0]
enum Page { MAIN, SINGLE, OPTIONS, LOBBY, LOADING }

var preferences := "user://local_match.cfg"
var saves := preload("res://scripts/rts/save/save_store.gd").new()
var save_dialog: SaveDialog
var saved := ConfigFile.new()
var sounds := preload("res://ui/rts/match_audio.gd").new()
var canvas := Control.new()
var lobby := Lobby.new()
var page := Page.MAIN
var content: Control
var backdrop := TextureRect.new()
var edges := ShaderMaterial.new()
var speed_index := 1
var clock_index := 0
var reveal := true
var camp: TextureRect
var scroll: TextureRect
var progress := 0.0
var menu_links: Array[Button] = []
var active := -1


func _ready() -> void:
	add_child(sounds)
	saved.load(preferences)
	lobby.restore(saved)
	lobby.start_requested.connect(_start)
	lobby.back_requested.connect(_show_page.bind(Page.SINGLE))
	speed_index = clampi(int(saved.get_value("game", "speed", 1)), 0, SPEEDS.size() - 1)
	clock_index = clampi(int(saved.get_value("game", "clock", 0)), 0, Opening.Clock.LABELS.size() - 1)
	reveal = bool(saved.get_value("game", "reveal", true))
	var black := ColorRect.new()
	black.color = Color.BLACK
	add_child(black)
	black.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	edges.shader = preload("res://ui/rts/menu_edges.gdshader")
	backdrop.material = edges
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(canvas)
	canvas.size = Vector2(800, 600)
	Art.place(canvas, lobby, Rect2(0, 0, 800, 600))
	lobby.hide()
	resized.connect(_fit)
	_fit()
	_show_page(Page.MAIN)
	Look.crisp_text(self)
	if DisplayServer.get_name() != "headless":
		Input.set_custom_mouse_cursor(preload("res://ui/assets/worker/hand.png"))


func _exit_tree() -> void:
	if DisplayServer.get_name() != "headless":
		Input.set_custom_mouse_cursor(null)


func _fit() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	canvas.scale = Vector2.ONE * minf(size.x / 800.0, size.y / 600.0)
	canvas.position = ((size - canvas.size * canvas.scale) * 0.5).round()
	edges.set_shader_parameter("overscan", size / (canvas.size * canvas.scale))


func _show_page(next: Page) -> void:
	if is_instance_valid(content):
		content.hide()
		if content != lobby:
			content.queue_free()
	menu_links.clear()
	active = -1
	page = next
	backdrop.visible = page != Page.LOADING
	if page == Page.LOBBY:
		backdrop.texture = Art.texture("board_hd")
		content = lobby
		lobby.show()
		lobby.refresh()
		return
	content = Control.new()
	Art.place(canvas, content, Rect2(0, 0, 800, 600))
	match page:
		Page.MAIN, Page.SINGLE:
			backdrop.texture = Art.texture("palace_hd")
			Art.picture(content, "palace_hd", Rect2(0, 0, 800, 600))
			Art.picture(content, "logo_hd", Rect2(187, 12, 427, 310))
			if page == Page.MAIN:
				_link("单人游戏", 358, _show_page.bind(Page.SINGLE))
				_link("游戏设置", 438, _show_page.bind(Page.OPTIONS))
				_link("退出游戏", 518, get_tree().quit)
			else:
				_link("模拟联机游戏", 358, _show_page.bind(Page.LOBBY))
				_link("载入游戏进度", 438, _open_saves.bind(false))
				_link("返回", 518, _show_page.bind(Page.MAIN))
		Page.OPTIONS:
			_options()
		Page.LOADING:
			camp = Art.picture(content, "camp0", Rect2(0, 100, 800, 400))
			scroll = Art.picture(content, "scroll00", Rect2(548, 500, 231, 68))


func _link(title: String, y: int, action: Callable) -> void:
	var link := Art.link(content, title, 400, y, action, true)
	link.mouse_entered.connect(_focus_link.bind(menu_links.size()))
	link.mouse_exited.connect(func():
		if active >= 0 and active < menu_links.size() and menu_links[active] == link:
			active = -1)
	menu_links.append(link)


func _open_saves(saving := false) -> void:
	if saving or is_instance_valid(save_dialog) or page != Page.SINGLE:
		return
	save_dialog = SaveDialog.new()
	save_dialog.dismissed.connect(func(_name: String): save_dialog = null)
	add_child(save_dialog)


func _focus_link(index: int) -> void:
	if active >= 0 and active < menu_links.size():
		menu_links[active].get_child(0).hide()
	active = wrapi(index, 0, menu_links.size())
	menu_links[active].get_child(0).show()


func _options() -> void:
	backdrop.texture = Art.texture("options_hd")
	Art.picture(content, "options_hd", Rect2(0, 0, 800, 600))
	var title := Art.caption(content, "游戏设置", Rect2(300, 107, 200, 36), Look.GOLD_BRIGHT, true, 22)
	Look.style_heading(title, Look.GOLD_BRIGHT)
	var volume := VBoxContainer.new()
	Art.place(content, volume, Rect2(220, 182, 360, 42))
	sounds.add_volume_control(volume)
	var row := volume.get_child(0)
	row.get_child(0).add_theme_color_override("font_color", Look.INK)
	var slider := row.get_child(1) as HSlider
	slider.add_theme_icon_override("grabber", Look.knob(22))
	slider.add_theme_icon_override("grabber_highlight", Look.knob(24))
	for state in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := StyleBoxFlat.new()
		track.content_margin_top = 3
		track.content_margin_bottom = 3
		track.set_corner_radius_all(3)
		track.set_border_width_all(1)
		track.border_color = Color("#a58e53") if state == "slider" else Look.GOLD
		track.bg_color = Color("#1d120c") if state == "slider" else Color("#b0662c")
		slider.add_theme_stylebox_override(state, track)
	Art.caption(content, "游戏速度", Rect2(220, 238, 140, 30), Look.INK, false, 15)
	var speed := Art.link(content, "", 527, 253, _cycle_speed)
	speed.name = "Speed"
	Art.caption(content, "建筑遮挡透视", Rect2(220, 295, 160, 30), Look.INK, false, 15)
	var toggle := Art.link(content, "", 527, 310, _toggle_reveal)
	toggle.name = "Reveal"
	Art.caption(content, "对局时钟", Rect2(220, 352, 160, 30), Look.INK, false, 15)
	var clock := Art.link(content, "", 527, 367, _cycle_clock)
	clock.name = "Clock"
	clock.tooltip_text = "录像按实测速率推进。原版慢、中、快三档每帧最多更新一次，帧率低时会变慢。"
	_update_options()
	Art.link(content, "返回", 400, 452, _leave_options)


func _update_options() -> void:
	content.get_node("Speed").get_child(1).text = "%s 倍" % SPEEDS[speed_index]
	content.get_node("Reveal").get_child(1).text = "开启" if reveal else "关闭"
	content.get_node("Clock").get_child(1).text = Opening.Clock.LABELS[clock_index]


func _cycle_clock() -> void:
	clock_index = (clock_index + 1) % Opening.Clock.LABELS.size()
	_update_options()


func _toggle_reveal() -> void:
	reveal = not reveal
	_update_options()


func _cycle_speed() -> void:
	speed_index = (speed_index + 1) % SPEEDS.size()
	_update_options()


func _leave_options() -> void:
	saved.set_value("game", "speed", speed_index)
	saved.set_value("game", "clock", clock_index)
	saved.set_value("game", "reveal", reveal)
	_save()
	_show_page(Page.MAIN)


func _save() -> void:
	if saved.save(preferences) != OK:
		push_warning("无法保存模拟联机设置。")


func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(save_dialog):
		return
	if not event is InputEventKey or not event.pressed or event.echo or page == Page.LOADING:
		return
	match event.keycode:
		KEY_ESCAPE:
			match page:
				Page.LOBBY: _show_page(Page.SINGLE)
				Page.OPTIONS: _leave_options()
				Page.SINGLE: _show_page(Page.MAIN)
		KEY_UP, KEY_DOWN:
			var step := 1 if event.keycode == KEY_DOWN else -1
			if page == Page.LOBBY:
				lobby.select_map(lobby.options.map + step)
			elif not menu_links.is_empty():
				_focus_link(active + step if active >= 0 else 0)
		KEY_ENTER, KEY_KP_ENTER:
			if page == Page.LOBBY:
				_start()
			elif not menu_links.is_empty():
				menu_links[maxi(active, 0)].pressed.emit()
		_:
			return
	get_viewport().set_input_as_handled()


func _city_seed() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--city-seed="):
			var value := arg.trim_prefix("--city-seed=")
			if value.is_valid_int() and int(value) >= 0 and int(value) <= 0xFFFFFFFF:
				return int(value)
			push_warning("Ignoring invalid --city-seed, expected an unsigned 32-bit integer.")
	return randi()


func configured_match(city_seed := -1) -> Control:
	var game := (load(MATCH) as PackedScene).instantiate() as Control
	game.saves.directory = saves.directory
	var simulation := game.get_node("Match") as Opening
	simulation.skirmish = lobby.options.duplicate(true)
	if city_seed >= 0 and not simulation.skirmish.has("city_seed") and not simulation.skirmish.has("city_slots"):
		simulation.skirmish.city_seed = city_seed
	simulation.skirmish.terrain_3d = lobby.uses_terrain_3d()
	# Reproduce the recorded Langzhong draw (5,000 residents and Huangfu Song)
	# through the same ordinary skirmish RNG as the other city levels.
	if lobby.options.map == 2:
		simulation.fixture_rng_state = 267
	simulation.player_name = lobby.player.text.strip_edges()
	simulation.team_color = Color(Lobby.Maps.COLORS[lobby.options.color])
	simulation.city_level = lobby.options.city
	simulation.resource_level = lobby.options.stock
	simulation.speed = SPEEDS[speed_index]
	simulation.clock.profile = clock_index
	simulation.occlusion_reveal_enabled = reveal
	return game


func _progress(value: float) -> void:
	var stage := roundi(value * 4)
	var frame := roundi(value * 19)
	if stage != roundi(progress * 4) and is_instance_valid(camp):
		camp.texture = Art.texture("camp%d" % stage)
	if frame != roundi(progress * 19) and is_instance_valid(scroll):
		scroll.texture = Art.texture("scroll%02d" % frame)
	progress = value


func _map_loaded(count: int, total: int) -> void:
	var target := 0.2 + 0.6 * count / total
	await create_tween().tween_method(_progress, progress, target, 0.95 / total).finished


func _start() -> void:
	if page != Page.LOBBY:
		return
	if not lobby._validate():
		sounds.reject()
		lobby.player.grab_focus()
		return
	lobby.save(saved)
	_save()
	_show_page(Page.LOADING)
	await create_tween().tween_method(_progress, 0.0, 0.2, 0.42).finished
	var game := configured_match(_city_seed())
	game.process_mode = Node.PROCESS_MODE_DISABLED
	game.hide()
	var simulation := game.get_node("Match") as Opening
	simulation.loading_step = _map_loaded
	var tree := get_tree()
	tree.root.add_child(game)
	if simulation.loading:
		await simulation.initialized
	simulation.loading_step = Callable()
	await create_tween().tween_method(_progress, progress, 1.0, 0.5).finished
	game.show()
	game.process_mode = Node.PROCESS_MODE_INHERIT
	tree.current_scene = game
	queue_free()
