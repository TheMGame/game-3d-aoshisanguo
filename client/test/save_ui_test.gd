extends SceneTree
## Exercise actual match and title input against an isolated, freshly opened store.

const Store := preload("res://scripts/rts/save/save_store.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const MATCH := preload("res://scenes/mvp/multi03_opening.tscn")
const SETUP := preload("res://scenes/mvp/game_setup.tscn")
const TITLE := "潼关守备"

var store := Store.new()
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


func _key(code: Key, shift := false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.shift_pressed = shift
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame


func _click(target: Control) -> void:
	if not check(is_instance_valid(target) and target.is_visible_in_tree(), "Expected a visible click target"):
		return
	var point := target.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame


func _pause_button(label: String) -> Button:
	for button: Button in current_scene._pause_overlay.find_children("*", "Button", true, false):
		if button.text.begins_with(label):
			return button
	return null


func _dialog_visible() -> bool:
	return is_instance_valid(current_scene.save_dialog) and current_scene.save_dialog.is_visible_in_tree()


func _set_title(value: String) -> void:
	var edit: LineEdit = current_scene.save_dialog.title_edit
	edit.text = value
	edit.text_changed.emit(value)


func _settle() -> void:
	# Both a fresh load and a live reload may yield while building map viewports.
	var owner := current_scene
	var deadline := Time.get_ticks_msec() + 60000
	while is_instance_valid(owner) and owner == current_scene and _dialog_visible() and owner.save_dialog.busy:
		if Time.get_ticks_msec() > deadline:
			check(false, "Save dialog did not finish")
			return
		await process_frame
	await process_frame


func _run() -> void:
	root.size = Vector2i(1440, 810)
	store.directory = "user://test-save-ui-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.dir_exists_absolute(store.directory):
		push_error("Expected a fresh test directory")
		quit(1)
		return
	var ui := MATCH.instantiate()
	ui.saves.directory = store.directory
	var game := ui.get_node("Match") as Opening
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.terrain_3d = "--terrain-3d" in OS.get_cmdline_user_args()
	game.opening_seed = 54321
	game.player_name = "守将"
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	await _save_and_overwrite(game)
	if not failures:
		await _load_from_pause(game)
	if not failures:
		await _load_from_title()
	if not failures:
		await _delete()
	current_scene.queue_free()
	await process_frame
	for item in store.entries():
		store.remove(item.id)
	if DirAccess.dir_exists_absolute(store.directory):
		check(DirAccess.remove_absolute(store.directory) == OK, "No temporary files left after save and load")
	print("Saved game UI: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _save_and_overwrite(game: Opening) -> void:
	await _key(KEY_F2, true)
	check(game.active_map == 1 and not _dialog_visible(), "Shift+F2 still switches to the field")
	await _key(KEY_F3, true)
	check(game.active_map == 1 and not _dialog_visible(), "Shift+F3 cannot enter an undiscovered city")
	for city in game.passages.cities:
		if city.map == 2:
			game.maps[1].reveal(city.center, 1)
	await _key(KEY_F3, true)
	check(game.active_map == 2 and not _dialog_visible(), "Shift+F3 switches to the discovered second city")
	await _key(KEY_F1)
	await _key(KEY_F3)
	if not check(_dialog_visible() and not current_scene.save_dialog.saving and game.paused, "F3 opens the load list"):
		return
	check(current_scene.save_dialog.rows.is_empty() and current_scene.save_dialog.confirm_button.disabled,
			"An empty save list cannot be loaded")
	await _click(current_scene.save_dialog.cancel_button)
	check(not _dialog_visible() and not game.paused and game.active_map == 0, "Cancel returns to the same map")
	game.treasury = 413
	await _key(KEY_F2)
	if not check(_dialog_visible() and current_scene.save_dialog.saving and game.paused, "F2 opens the save dialog"):
		return
	var dialog: Control = current_scene.save_dialog
	check(not dialog.title_edit.text.is_empty(), "A new save has a suggested title")
	var at := game.elapsed
	game.advance(3)
	check(game.elapsed == at, "Opening the dialog suspends the match")
	_set_title("   ")
	await _click(dialog.confirm_button)
	if not check(store.entries().is_empty() and _dialog_visible(), "A blank name never creates a file"):
		return
	_set_title(TITLE)
	await _click(dialog.confirm_button)
	await _settle()
	var entries := store.entries()
	if not check(entries.size() == 1 and not _dialog_visible() and not game.paused, "A named save resumes play"):
		return
	var item := entries[0]
	check(item.valid and item.name == TITLE and item.player == game.player_name and item.city == "潼关"
			and item.scenario == game.config.scenario_name, "A separate store reads the title and match details")
	var checksum := FileAccess.get_sha256(store._path(item.id))
	game.treasury = 1177
	await _key(KEY_F2)
	dialog = current_scene.save_dialog
	_set_title(TITLE)
	await _click(dialog.confirm_button)
	if not check(dialog.confirm_box.visible and dialog.pending == "overwrite", "A duplicate title requests confirmation"):
		return
	await _click(dialog.no_button)
	check(FileAccess.get_sha256(store._path(item.id)) == checksum and not dialog.confirm_box.visible,
			"Declining overwrite leaves the original file intact")
	await _click(dialog.rows[0])
	check(dialog.selected_id == item.id, "Clicking a save selects its stable ID")
	await _click(dialog.confirm_button)
	await _click(dialog.yes_button)
	await _settle()
	entries = store.entries()
	check(entries.size() == 1 and entries[0].id == item.id and FileAccess.get_sha256(store._path(item.id)) != checksum
			and not game.paused, "Confirmed overwrite updates one slot in place")


func _load_from_pause(game: Opening) -> void:
	game.treasury = 25
	await _key(KEY_ESCAPE)
	await process_frame
	if not check(game.paused and is_instance_valid(current_scene._pause_overlay), "Escape opens pause controls"):
		return
	await _click(_pause_button("保存进度"))
	if not check(_dialog_visible() and current_scene.save_dialog.saving, "Pause menu opens save"):
		return
	await _key(KEY_ESCAPE)
	check(not _dialog_visible() and game.paused and current_scene._pause_overlay.visible, "Escape returns to pause")
	await _click(_pause_button("载入进度"))
	if not check(_dialog_visible() and not current_scene.save_dialog.saving, "Pause menu opens load"):
		return
	var dialog: Control = current_scene.save_dialog
	await _click(dialog.rows[0])
	await _click(dialog.confirm_button)
	if not check(dialog.confirm_box.visible and dialog.pending == "load", "Replacing a running match requires confirmation"):
		return
	await _click(dialog.no_button)
	check(game.treasury == 25 and game.paused, "Declining load preserves the running match")
	await _click(dialog.confirm_button)
	await _click(dialog.yes_button)
	await _settle()
	if not check(not is_instance_valid(game) and current_scene.has_node("Match"), "Load replaces the previous scene"):
		return
	var loaded := current_scene.get_node("Match") as Opening
	loaded.set_physics_process(false)
	check(current_scene.saves.directory == store.directory and loaded.treasury == 1177 and not loaded.paused,
			"Loading restores the confirmed overwrite and resumes play")


func _load_from_title() -> void:
	current_scene.queue_free()
	await process_frame
	var setup := SETUP.instantiate()
	setup.preferences = store.directory.path_join("unused.cfg")
	setup.saves.directory = store.directory
	root.add_child(setup)
	current_scene = setup
	await process_frame
	await _click(setup.content.get_node("单人游戏"))
	await _click(setup.content.get_node("载入游戏进度"))
	if not check(_dialog_visible() and setup.save_dialog.rows.size() == 1, "Title screen discovers the saved match on disk"):
		return
	await _click(setup.save_dialog.rows[0])
	await _click(setup.save_dialog.confirm_button)
	await _settle()
	if not check(not is_instance_valid(setup) and current_scene.has_node("Match"), "Title menu loads without overwriting a live game"):
		return
	var game := current_scene.get_node("Match") as Opening
	game.set_physics_process(false)
	check(current_scene.saves.directory == store.directory and game.treasury == 1177 and game.player_name == "守将",
			"A fresh session restores the saved match and directory")


func _delete() -> void:
	await _key(KEY_F3)
	var dialog: Control = current_scene.save_dialog
	await _click(dialog.rows[0])
	await _click(dialog.delete_button)
	if not check(dialog.confirm_box.visible and dialog.pending == "delete", "Deleting a save requests confirmation"):
		return
	await _click(dialog.no_button)
	check(store.entries().size() == 1, "Declining delete leaves the save")
	await _click(dialog.delete_button)
	await _click(dialog.yes_button)
	check(store.entries().is_empty() and dialog.rows.is_empty(), "Deleting refreshes the list and removes the save on disk")
	await _key(KEY_ESCAPE)
	check(not current_scene.source.paused and not _dialog_visible(), "Canceling F3 resumes live play")
