extends SceneTree
## Godot --headless --path client --script res://test/worker_abandon_ui_test.gd
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func click(point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = point
		event.global_position = point
		event.pressed = down
		root.push_input(event, true)


func _run() -> void:
	root.size = Vector2i(1200, 900)
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	var game := ui.get_node("Match") as Opening
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"fog": false, "ai": 0, "terrain_3d": false}, true)
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	var first := game.units[0]
	var second := game.units[1]
	var stock := game.stocks[0].count("wood")
	ui._choose([first] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	var grid: GridContainer = ui.worker_hud.commands
	var button := grid.get_child(4) as Button
	# Conditional haul / unhitch buttons stay in the tree even when hidden.
	var visible_commands := grid.get_children().filter(func(b): return b.visible)
	check(grid.columns == 2 and visible_commands.size() == 7 and visible_commands[4] == button and visible_commands[5].name == "repair"
			and button.tooltip_text.contains("丢弃") and button.tooltip_text.contains("交回"), "Third row, left of repair")
	check(button.icon == preload("res://ui/assets/worker/return.png")
			and button.icon != preload("res://ui/assets/orders/return.png"), "Discard cargo differs from deposit")
	check(grid.get_node("repeat").icon == preload("res://ui/assets/orders/collect.png")
			and grid.get_node("cancel").icon == preload("res://ui/assets/orders/undo.png"), "Gather and undo icons")
	check(button.disabled, "Empty-handed idle worker has nothing to abandon")
	var tree := game.economy._nearest_source(first, "wood")
	check(game.command(first, RtsOrder.new(RtsOrder.Kind.GATHER, 0, tree.position, tree)), "Begin logging")
	ui._refresh_text()
	check(not button.disabled, "Work alone enables abandon before the first log")
	click(button.get_global_rect().get_center())
	check(first.orders.is_empty() and button.disabled, "Left click cancels empty-handed work immediately")

	first.material_kind = "wood"
	first.cargo_material = 3
	ui._refresh_text()
	check(not button.disabled, "A load alone enables the button")
	check(game.command(second, RtsOrder.new(RtsOrder.Kind.GATHER, 0, tree.position, tree)), "Second worker is busy")
	ui._choose([first, second] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	var point := button.get_global_rect().get_center()
	click(point, MOUSE_BUTTON_RIGHT)
	check(first.cargo_material == 3 and first.orders.size() == 1 and first.orders[0].kind == RtsOrder.Kind.RETURN_MATERIAL
			and first.orders[0].option == "nearest" and not second.orders.is_empty()
			and second.orders[0].kind == RtsOrder.Kind.GATHER,
			"Right button press and release send the loaded worker only, without discarding")
	game.paused = true
	ui._refresh_text()
	click(point)
	check(button.disabled and first.cargo_material == 3 and not second.orders.is_empty(), "Pause prevents abandoning")
	game.paused = false
	ui._refresh_text()
	ui._set_mode("repair")
	click(point)
	check(first.orders.is_empty() and second.orders.is_empty() and first.cargo_material == 0
			and game.stocks[0].count("wood") == stock, "Group abandon drops cargo without a deposit")
	check(button.disabled and ui.order_mode.is_empty() and ui.selected_units.size() == 2,
			"Discard refreshes controls and keeps the group selected")
	ui.queue_free()
	await process_frame
	await process_frame
	print("Worker abandon UI: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
