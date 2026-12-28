extends SceneTree
## Godot --headless --path client --script res://test/pause_menu_test.gd

const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Menu := preload("res://ui/rts/pause_menu.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
	return ok


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		root.push_input(event, true)


func _click(control: Control) -> void:
	if not check(is_instance_valid(control) and control.is_visible_in_tree(), "Expected a visible menu control"):
		return
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = control.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		root.push_input(event, true)


func _run() -> void:
	root.size = Vector2i(1440, 810)
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate() as Control
	ui.saves.directory = "user://pause_test_%d" % OS.get_process_id()
	var game := ui.get_node("Match") as Opening
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "color": 3, "stock": 1, "fog": false, "terrain_3d": false}, true)
	game.player_name = "守将"
	game.team_color = Color(Lobby.Maps.COLORS[game.skirmish.color])
	game.resource_level = game.skirmish.stock
	game.opening_seed = 794
	game.clock.profile = game.Clock.Profile.SLOW
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	await _exercise(ui, game)
	if is_instance_valid(current_scene):
		current_scene.queue_free()
	await process_frame
	await process_frame
	print("Pause menu: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _exercise(ui: Control, game: Opening) -> void:
	var initial_gold := game.treasury
	var rules := game.skirmish.duplicate(true)
	var directory: String = ui.saves.directory
	game.treasury = 17
	game.elapsed = 90.0
	_key(KEY_ESCAPE)
	var menu := ui._pause_overlay as Menu
	if not check(game.paused and menu != null and menu.resume.is_visible_in_tree(), "Esc opens the main menu"):
		return
	var goals := menu.find_child("任务目标", true, false) as Button
	check(goals != null and goals.disabled, "Skirmishes have no campaign objectives")
	root.size = Vector2i(800, 600)
	await process_frame
	await process_frame
	var area: Rect2 = ui.play_rect()
	check(area.encloses(menu._sheet.get_global_rect()), "Resizing keeps the panel between the HUD bars")
	_click(menu.find_child("游戏设置", true, false))
	check(menu.fast.is_visible_in_tree() and not menu.resume.is_visible_in_tree(), "Settings replace menu commands")
	_click(menu.fast)
	_click(menu.reveal)
	_click(menu.debug)
	check(game.speed == 2.0 and not game.occlusion_reveal_enabled and ui.show_debug_controls, "Apply all switches")
	_click(menu.debug)
	_key(KEY_ESCAPE)
	check(game.paused and menu.resume.is_visible_in_tree() and not ui.show_debug_controls, "Esc returns to the menu")
	_key(KEY_ESCAPE)
	check(not game.paused and ui._pause_overlay == null, "A second Esc resumes play")
	_key(KEY_F5)
	menu = ui._pause_overlay as Menu
	if not check(game.paused and menu != null and menu.fast.is_visible_in_tree(), "F5 opens settings directly"):
		return
	check(menu.fast.button_pressed and not menu.reveal.button_pressed, "Reopened settings reflect the match")
	_click(menu.find_child("返回菜单", true, false))
	_click(menu.find_child("退出游戏", true, false))
	_key(KEY_F2)
	check(ui.save_dialog == null, "A confirmation blocks menu shortcuts")
	_click(menu.find_child("取消", true, false))
	check(current_scene == ui and game.paused and menu.resume.is_visible_in_tree() and game.treasury == 17,
			"Cancelling exit keeps the paused match")
	_click(menu.find_child("重新开始", true, false))
	_click(menu.find_child("确定", true, false))
	for frame in 5:
		await process_frame
		if current_scene != null and not is_instance_valid(ui):
			break
	if not check(not is_instance_valid(ui) and current_scene != null and current_scene.has_node("Match"), "Restart creates a new match"):
		return
	var fresh := current_scene.get_node("Match") as Opening
	fresh.set_physics_process(false)
	check(fresh.skirmish == rules and fresh.player_name == "守将" and fresh.opening_seed == 794
			and fresh.team_color == Color(Lobby.Maps.COLORS[rules.color]) and current_scene.saves.directory == directory,
			"Restart preserves the lobby, identity, seed and save directory")
	check(fresh.speed == 2.0 and not fresh.occlusion_reveal_enabled and fresh.clock.profile == fresh.Clock.Profile.SLOW,
			"Restart preserves current display and clock settings")
	check(not fresh.paused and fresh.treasury == initial_gold and fresh.elapsed < 1.0, "Restart resets progress and resumes play")
	_key(KEY_ESCAPE)
	menu = current_scene._pause_overlay as Menu
	_click(menu.find_child("退出游戏", true, false))
	_key(KEY_Y)
	await process_frame
	await process_frame
	check(current_scene != null and current_scene.scene_file_path == "res://scenes/mvp/game_setup.tscn",
			"Confirming exit returns to the title screen")
