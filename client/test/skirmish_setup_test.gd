extends SceneTree
## Click through the actual title, lobby, loading and HUD at widescreen scale.
const Setup := preload("res://ui/rts/game_setup.gd")
const Maps := preload("res://scripts/rts/map/skirmish_maps.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func click(target: Control, button := MOUSE_BUTTON_LEFT) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = target.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = button
		event.pressed = pressed
		root.push_input(event, true)


func _run() -> void:
	root.size = Vector2i(800, 600)
	var setup := preload("res://scenes/mvp/game_setup.tscn").instantiate() as Setup
	var path := "user://skirmish-test-%s.cfg" % Time.get_ticks_usec()
	setup.preferences = path
	root.add_child(setup)
	current_scene = setup
	await process_frame
	check(setup.page == Setup.Page.MAIN and setup.menu_links.size() == 3, "Main menu")
	check(setup.hand.icon() == setup.hand.POINT and setup.hand.icon_rect(setup.hand.icon()).size == Vector2(30, 21),
			"Main menu uses the logical hand size at 800x600")
	root.size = Vector2i(1600, 900)
	await process_frame
	var menu_hand := setup.hand.icon_rect(setup.hand.icon()).size
	check(menu_hand == Vector2(45, 31.5) and setup.hand.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"Resizing the menu scales the hand without intercepting clicks")
	click(setup.menu_links[1])
	check(setup.page == Setup.Page.OPTIONS, "Game options")
	click(setup.content.get_node("Speed"))
	click(setup.content.get_node("Clock"))
	check(setup.clock_index == 1, "Native slow clock selectable without changing speed")
	click(setup.content.get_node("Reveal"))
	click(setup.content.get_node("返回"))
	click(setup.menu_links[0])
	check(setup.page == Setup.Page.SINGLE and setup.menu_links.map(func(link): return String(link.name))
		== ["模拟联机游戏", "载入游戏进度", "返回"], "Single-player menu includes saved games")
	click(setup.menu_links[0])
	var lobby := setup.lobby
	check(lobby.visible and lobby.options == Lobby.DEFAULTS and lobby.missions.size() == 15, "Fresh lobby")
	_check_terrain(lobby)
	click(lobby.get_node("返回"))
	check(setup.page == Setup.Page.SINGLE, "Back to single player")
	click(setup.menu_links[0])
	lobby.player.text = "  "
	click(lobby.get_node("开始"))
	check(lobby.status.text.contains("姓名") and setup.page == Setup.Page.LOBBY, "Empty name rejected")
	lobby.player.text = " ABC "
	click(lobby.get_node("风云再起"))
	for i in 6:
		click(lobby.buttons.ai)
	check(lobby.options.ai == 7 and lobby.options.cities == 8, "Eight-city limit")
	click(lobby.get_node("谁与争锋"))
	check(lobby.options.ai == 3 and lobby.options.cities == 4, "Smaller map clamps settings")
	click(lobby.buttons.ai, MOUSE_BUTTON_RIGHT)
	click(lobby.buttons.cities)
	check(lobby.options.ai == 2 and lobby.options.cities == 3, "City count cannot drop below players")
	click(lobby.buttons.ai)
	click(lobby.buttons.color)
	click(lobby.buttons.difficulty)
	click(lobby.get_node("下一位"))
	click(lobby.get_node("下一位"))
	check(lobby.options.portrait == 2 and lobby.options.difficulty == 2 and lobby.options.color == 1, "Video setup")
	for key in ["statues", "fog", "disasters", "diplomacy", "tech", "city", "stock"]:
		var before: Variant = lobby.options[key]
		click(lobby.buttons[key])
		check(lobby.options[key] != before, key)
		click(lobby.buttons[key], MOUSE_BUTTON_RIGHT)
	click(lobby.get_node("开始"))
	check(setup.page == Setup.Page.LOADING, "Camp and lanterns")
	for i in 440:
		if not is_instance_valid(setup):
			break
		await process_frame
	check(not is_instance_valid(setup), "Enter game after loading")
	if is_instance_valid(setup):
		quit(1)
		return
	var hand: Control = current_scene.hand
	check(hand.icon() == hand.POINT and hand.icon_rect(hand.icon()).size == menu_hand,
			"Entering the match keeps the menu pointer size")
	var game := current_scene.get_node("Match") as Opening
	game.set_physics_process(false)
	var cities: Array = Maps.missions()[0].cities
	var expected := Maps.city_slots({"cities": 4, "city_seed": game.skirmish.get("city_seed")}, cities.size())
	check(game.skirmish.map == 0 and game.maps.size() == 5 and expected.size() == 4 \
			and game.skirmish.get("city_slots") == expected and game.config.maps[0].label == cities[expected[0]].label,
			"Home city and all three rival slots follow the actual lobby seed")
	check(game.skirmish.terrain_3d, "3D terrain choice reaches the match")
	check(game.player_name == "ABC" and game.team_color == Color(Maps.COLORS[1]), "Identity transferred")
	check(game.worker_count() == 5 and game.treasury == 150 and game.population_limit() == 8, "Opening resources")
	check(game.speed == 1.5 and not game.occlusion_reveal_enabled, "Game options applied")
	check(game.clock.profile == game.Clock.Profile.SLOW, "Clock choice applied to the match")
	check(game.maps[0].scouting and game.passages.links.size() == 8, "Fog and gates")
	check(current_scene.worker_hud.commander.visible and current_scene.selected_units.is_empty(), "Commander selected")
	_check_opening_assets(game)
	click(current_scene.worker_hud.top.get_node("stock"))
	await process_frame
	check(current_scene.worker_hud.opening._stock.visible, "Top bar opens the stock drawer")
	click(current_scene.worker_hud.lord_commands.get_child(5))
	await process_frame
	check(not current_scene.worker_hud.opening._stock.visible, "Commander button closes the same drawer")
	for side in range(1, 4):
		check(game.units.filter(func(u): return u.side == side and u.kind == "worker" and not u.orders.is_empty()).size() == 5, "Active AI %d" % side)
	click(current_scene.worker_hud.lord_commands.get_child(6))
	check(current_scene.selected_units.size() == 5, "Commander panel selects workers")
	var saved := ConfigFile.new()
	check(saved.load(path) == OK and saved.get_value("match", "name") == "ABC" and saved.get_value("match", "portrait") == 2, "Remember lobby")
	check(saved.get_value("terrain_3d", Maps.missions()[0].field, false), "Remember 3D terrain on disk")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	current_scene.queue_free()
	await process_frame
	_check_maps()
	print("Skirmish setup: %d/%d checks passed" % [checks - failures, checks])
	quit(0 if failures == 0 else 1)


func _check_opening_assets(game: Opening) -> void:
	var panel: Control = current_scene.worker_hud.opening
	for key: String in game.STORES:
		var card: Texture2D = panel._art.get(panel.MATERIAL.get(key, key))
		var glyph: Texture2D = panel._art.get(panel.STOCK_ICONS[key])
		check(card != null, "Resource card ready before first draw " + key)
		check(glyph != null and glyph != card and glyph.resource_path.ends_with("/resource_%s.png" % key),
				"Stock drawer uses the small resource glyph for " + key)
	for id in ["farm", "labor", "resting", "grain", "meat", "stat_level", "stat_sack", "stat_speed"]:
		check(panel._art.get(id) is Texture2D, "Farm card ready before first assignment " + id)
	var wheat := preload("res://scripts/rts/buildings/wheat_rows.gd")._rows
	check(wheat != null and wheat.has_meta(RtsStructure.Occlusion.PICK_SURFACE), "Wheat geometry and picking prepared")
	check(preload("res://scripts/rts/buildings/pig_yard.gd")._thatch != null, "Pig shelter prepared")
	var clips := RtsUnit.FacilityMotion._library
	check(clips != null and clips.has_animation("feed5") and clips.has_animation("feed7")
			and game.units[0]._tools == null, "Feeding clips prepared without equipping an idle worker")
	check(game.first_building("farm", 0, 0) == null and game.stocks[0].count("wood") == 100,
			"Preparing farm visuals leaves the city and wood supply unchanged")
	for kind: String in ["barracks", "warehouse", "house", "farm"]:
		var definition: Dictionary = game.config.buildings[kind]
		for stage in range(-1, RtsStructure.STAGE_COUNT):
			var path := RtsStructure.scene_path(definition, stage)
			check(ResourceLoader.has_cached(path), "Opening model ready before first preview " + path)
	check(not ResourceLoader.has_cached(RtsStructure.scene_path(game.config.buildings.academy)),
			"Locked buildings still load on demand")


func _check_terrain(lobby: Lobby) -> void:
	var modern: Button = lobby.buttons.terrain_3d
	var classic: Button = lobby.buttons.classic
	check(modern.button_pressed and lobby.uses_terrain_3d(), "First map defaults to 3D")
	click(classic)
	check(classic.button_pressed and not lobby.uses_terrain_3d(), "Original first map still available")
	click(lobby.get_node("争雄岁月"))
	check(classic.button_pressed and not modern.disabled and not lobby.uses_terrain_3d(), "Langzhong offers both versions")
	click(modern)
	check(modern.button_pressed and lobby.uses_terrain_3d(), "Choose 3D Langzhong")
	click(lobby.get_node("千秋一战"))
	click(modern)
	check(modern.disabled and classic.button_pressed and not lobby.uses_terrain_3d(), "Other maps stay classic")
	var saved := ConfigFile.new()
	lobby.save(saved)
	click(lobby.get_node("谁与争锋"))
	click(modern)
	click(lobby.get_node("争雄岁月"))
	click(classic)
	lobby.restore(saved)
	lobby.refresh()
	check(lobby.options.map == 1 and modern.disabled and classic.button_pressed, "Restore classic-only map")
	click(lobby.get_node("争雄岁月"))
	check(modern.button_pressed and lobby.uses_terrain_3d(), "Restore Langzhong terrain")
	click(lobby.get_node("谁与争锋"))
	check(classic.button_pressed and not lobby.uses_terrain_3d(), "Terrain preference is per map")
	click(modern)


func _check_maps() -> void:
	for i in 15:
		var options := Lobby.DEFAULTS.duplicate()
		options.map = i
		options.cities = 4 if i < 12 else 8
		options.statues = false
		var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json"))
		var regions := Maps.configure(config, options)
		check(regions.size() == options.cities + 1 and regions[1].cities.size() == options.cities, "City slots %d" % i)
		check(regions[1].ground.size() == (128 if i < 12 else 256), "Field size %d" % i)
		for j in regions.size():
			var region: Dictionary = regions[j]
			var edge: int = region.ground.size()
			check(Marshalls.base64_to_raw(region.tiles).decompress(edge * edge * 4, FileAccess.COMPRESSION_DEFLATE).size() == edge * edge * 4, "Tiles")
			check(not region.source_objects.objects.any(func(row): return row.model_id in ["MODEL-141", "MODEL-142", "MODEL-143"]), "Statues disabled")
			if j != 1:
				check(region.gates.size() == 1 and region.has("arch") and region.has("office"), "City anchors")
				check(regions[1].cities.any(func(city): return city[2] == j), "Connected field marker")
				var naval := i == 3 or (i == 4 and j in [0, 2])
				check(region.allows_shipyard == naval, "Field shipyard flag in mission %d city %d" % [i, j])
