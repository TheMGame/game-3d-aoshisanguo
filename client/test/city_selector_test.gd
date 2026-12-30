extends "res://test/warehouse_test.gd"
## Also run with -- --no-fog for the complete eight-city strip.

var full_map := "--no-fog" in OS.get_cmdline_user_args()


func _settings() -> Dictionary:
	game.team_color = Color(Lobby.Maps.COLORS[4])
	return {"map": 14, "city_seed": 794, "cities": 8 if full_map else 4, "color": 4,
			"ai": 6 if full_map else 2, "fog": not full_map, "terrain_3d": false}


func _visible() -> Array[int]:
	var indices: Array[int] = []
	var selector = ui.worker_hud.city_selector
	for index in selector.buttons:
		if selector.buttons[index].is_visible_in_tree():
			indices.append(index)
	return indices


func _color(index: int) -> Color:
	return ui.worker_hud.city_selector.buttons[index].material.get_shader_parameter("team")


func _play() -> void:
	ui._refresh_text()
	var selector = ui.worker_hud.city_selector
	check(selector.caption.text == "合肥" and _color(0) == game.team_color, "Random home slot uses the player's violet")
	check(not selector.buttons.has(1), "The field has its own button")
	if full_map:
		await _eight_cities()
		return
	var field := game.maps[1]
	var city: Dictionary = field.world_cities.filter(func(c): return c.map == 2)[0]
	var map: RtsMinimap = ui.worker_hud.field_map
	var marker := map._map(city.center, field.playable_cells)
	check(_visible() == [0] and not ui._group_tabs[2].visible and not ui._city_tabs[2].visible,
			"Only the player's city is listed, even on the alternate HUD")
	check(map._city_at_marker(marker, field.playable_cells) == -1, "Unexplored marker cannot be picked")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F4
	key.pressed = true
	ui._key(key)
	check(game.active_map == 0 and ui._city_minimap.map_index == 0, "F4 cannot expose a hidden city")
	var edge: Vector3 = city.center + Vector3.BACK * 6
	field.reveal(edge + Vector3.BACK, 0)
	ui._refresh_text()
	check(_visible() == [0], "The road just outside MODEL-048 is not a city cell")
	var other: Dictionary = field.world_cities.filter(func(c): return c.map == 3)[0]
	field.reveal(other.center, 0)
	ui._refresh_text()
	var first_slot: Vector2 = selector.buttons[3].position
	check(selector.slots == [0, 3] and first_slot == Vector2(17, 0), "First contact gets the next free slot")
	field.observe(edge, 0)
	field.refresh_overview()
	ui._refresh_text()
	check(field.can_see(edge) and not field.is_explored(city.center) and _visible() == [0, 2, 3],
			"Contact with the wall reveals just that city")
	check(selector.slots == [0, 3, 2] and selector.buttons[3].position == first_slot
			and selector.buttons[2].position == Vector2(34, 0), "A lower map ID does not move the earlier contact")
	check(_color(2) == game.faction_color(1) and ui._group_tabs[2].visible and ui._city_tabs[2].visible,
			"Other owner's color and map shortcuts follow discovery")
	field.refresh_overview()
	ui._refresh_text()
	check(not field.can_see(edge) and selector.slots == [0, 3, 2], "The icon stays after the scout leaves")
	check(map._city_at_marker(marker, field.playable_cells) == 2, "Remembered city is also selectable on the field")
	_click(ui.worker_hud.bar.get_node("battlefield"))
	map.city_clicked.emit(2, false)
	ui._refresh_text()
	check(game.active_map == 1 and ui.worker_hud.town_map.map_index == 2 and selector.caption.text == city.label,
			"Field preview updates the name without entering")
	var worker := game.units.filter(func(u): return u.side == 0 and u.kind == "worker")[0] as RtsUnit
	var orders := worker.orders.duplicate()
	ui._choose([worker] as Array[RtsUnit], false)
	_click(selector.buttons[2])
	ui._refresh_text()
	check(game.active_map == 2 and selector.caption.text == city.label, "Gate enters the corresponding city")
	check(ui.selected_units == [worker] and worker.orders == orders, "Changing cities keeps worker selection and orders")
	_click(selector.buttons[0])
	ui._refresh_text()
	check(game.active_map == 0 and selector.caption.text == "合肥", "Home remains the first clickable gate")
	_click(selector.buttons[2])
	_click(ui.worker_hud.bar.get_node("battlefield"))
	ui._refresh_text()
	if not await _reload():
		return
	ui._refresh_text()
	selector = ui.worker_hud.city_selector
	check(_visible() == [0, 2, 3] and _color(2) == game.faction_color(1) and selector.slots == [0, 3, 2],
			"Only discovered gates survive reload, in discovery order")
	check(game.active_map == 1 and ui.worker_hud.town_map.map_index == 2 and selector.caption.text == city.label,
			"Field and preview restore independently")
	game.take_city(game.first_building("office", 2, 1), 0)
	ui._refresh_text()
	check(_color(2) == game.team_color and selector.slots == [0, 3, 2]
			and game.player_name in selector.buttons[2].tooltip_text, "Capture updates the existing gate and owner")
	game.take_city(game.first_building("office", 2, 0), 2)
	ui._refresh_text()
	check(_color(2) == game.faction_color(2) and selector.slots == [0, 3, 2], "Losing the city updates its color again")
	selector.restore_slots(game, [1, 4, 3, 3, -1, "2"])
	ui._refresh_text()
	check(selector.slots == [0, 3, 2], "Invalid saved slots cannot add an undiscovered city or duplicate a gate")
	game.maps[4].reveal(game.first_building("office", 4, -1).position, 1)
	ui._refresh_text()
	check(selector.slots == [0, 3, 2, 4], "Interior sight also discovers a city")


func _eight_cities() -> void:
	root.size = Vector2i(800, 600)
	await process_frame
	ui._refresh_text()
	var selector = ui.worker_hud.city_selector
	check(_visible() == [0, 2, 3, 4, 5, 6, 7, 8], "No fog reveals all cities in slot order")
	check(_color(8) == Color("#b7afa1"), "Neutral city has no enemy tint")
	var previous := 0.0
	for index in _visible():
		var gate: Button = selector.buttons[index]
		var rect := gate.get_rect()
		check(rect.position.x >= previous and rect.end.x <= selector.size.x and not rect.intersects(selector.caption.get_rect()),
				"Gate %d fits at native resolution" % index)
		previous = rect.end.x
		_click(gate)
		ui._refresh_text()
		check(game.active_map == index and ui.worker_hud.town_map.map_index == index
				and selector.caption.text == game.config.maps[index].label and _color(index) == game.city_color(index),
				"Gate %d is clickable and shows the right map, name and owner" % index)
