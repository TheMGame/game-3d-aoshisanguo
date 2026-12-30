extends Control
## Native UI coordinates are 800 x 600. Widescreen adds space to the parchment.
const Art := preload("res://ui/rts/worker_art.gd")
const MenuArt := preload("res://ui/rts/skirmish_art.gd")
const Plans := preload("res://ui/rts/construction_panel.gd")
const IconBadge := preload("res://ui/rts/icon_badge.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const GOLD := Color("#fff33f")
const SIDE := 150
const ORDERS := 84
const HEIGHT := 162
const COMMAND_KEYS := {
	"stop": "S", "build": "Z", "leave": "L", "repeat": "C", "return": "D",
	"repair": "R", "cancel": "X", "unhitch": "M", "haul": "T",
}
const COMMAND_NAMES := {
	"stop": "停止", "build": "建造", "leave": "出城", "repeat": "采集", "return": "撤出",
	"repair": "修理", "cancel": "撤销", "unhitch": "解马", "haul": "运载",
}
const COMMANDER_KEYS := ["O", "J", ".", "P", "T", "V", "C", "K"]
const COMMANDER_NAMES := ["县衙", "军士", "民夫", "任命", "出城", "物资", "本城", "帮助"]

var top := TextureRect.new()
var bar := Control.new()
var portraits := ScrollContainer.new()
var cards := HFlowContainer.new()
var plans := Plans.new()
var commands := GridContainer.new()
var commander := Control.new()
var transport := preload("res://ui/rts/transport_panel.gd").new()
var opening := preload("res://ui/rts/opening_panel.gd").new()
var greeting := preload("res://ui/rts/inn_greeting.gd").new()
var ledger: Control
var disasters: Control
var relief_button: Button
var treasury_button: Button
var lord_commands := Control.new()
var appoint_button: Button
var appointments := preload("res://ui/rts/officer_appointments.gd").new()
var _commander_info := Control.new()
var _office_buttons: Array[Button] = []
var _office_labels: Array[Label] = []
var _office_icons: Array[TextureRect] = []
var _commander_counts: Array[Label] = []
var build_info := Control.new()
var filters := Control.new()
var page := Button.new()
var build_status := Label.new()
var town_map: RtsMinimap
var field_map: RtsMinimap
var city_selector := preload("res://ui/rts/city_selector.gd").new()
var stats := {}
var _members: Array[RtsUnit] = []
var _icons: Array[TextureRect] = []
var _bars: Array[ColorRect] = []
var _textures := {}
var _ui: Control
var _footer := Art.texture("frame")


func configure(ui: Control, city: RtsMinimap, field: RtsMinimap) -> void:
	_ui = ui
	mouse_filter = MOUSE_FILTER_IGNORE
	_build_top()
	add_child(bar)
	bar.mouse_filter = MOUSE_FILTER_STOP
	bar.draw.connect(_draw_bar)
	town_map = city
	field_map = field
	for map in [town_map, field_map]:
		bar.add_child(map)
		map.custom_minimum_size = Vector2.ZERO
		map.show_inactive_view = true
		map.size = Vector2(130, 128)
		map.position.y = 28
	town_map.position.x = 10
	bar.add_child(city_selector)
	city_selector.configure(ui)
	var field_button := Art.button(bar, "battlefield", Vector2.ZERO, Vector2(24, 24), ui._switch_from_hud.bind(1),
			"城外战场", true)
	var field_caption := IconBadge.caption(field_button, "战场", Rect2(28, 5, 44, 14), 10,
			IconBadge.CAPTION_LIGHT, IconBadge.OUTLINE_DARK)
	field_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	Art.button(bar, "idle_worker", Vector2(10, -31), Vector2(30, 30), ui._focus_idle, "闲置民夫")
	bar.add_child(portraits)
	portraits.position = Vector2(170, 29)
	portraits.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	portraits.add_child(cards)
	cards.size_flags_horizontal = SIZE_EXPAND_FILL
	cards.add_theme_constant_override("h_separation", 8)
	cards.add_theme_constant_override("v_separation", 6)
	bar.add_child(filters)
	filters.size = Vector2(25, 40)
	Art.button(filters, "health", Vector2.ZERO, Vector2(25, 18), _select_weakest, "选中生命最低的民夫")
	Art.button(filters, "labor", Vector2(0, 22), Vector2(25, 18), _select_idle, "选中本城闲置民夫")
	Art.icon_button(filters, "mounted_haul", preload("res://ui/assets/logistics/load.png"),
			Vector2(0, 50), Vector2(28, 28), ui._open_haul, "运载", true).hide()
	bar.add_child(commands)
	commands.columns = 2
	commands.add_theme_constant_override("h_separation", 2)
	commands.add_theme_constant_override("v_separation", 2)
	# Laborer hotkeys in DATA/chinesetaiwan.txs: Z (8246) builds, R (8245) repairs.
	_command("stop", ui._stop, "停止")
	_command("build", ui._open_build_menu, "建造 [Z]")
	_command("leave", ui._depart_city, "出城")
	_command("repeat", ui._auto_gather, "就近采集", preload("res://ui/assets/orders/collect.png"))
	var abandon := _command("return", ui._abandon_work,
			"左键放弃工作并丢弃货物，货物不会入库。\n右键将货物交回最近的仓库或牌楼。")
	# Keep pressed exclusive to the left button. A delivery must never discard the load.
	abandon.button_mask = MOUSE_BUTTON_MASK_LEFT
	abandon.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
			abandon.accept_event()
			if event.pressed and not abandon.disabled:
				ui._return_cargo())
	_command("repair", ui._set_mode.bind("repair"), "修理 [R]")
	_command("cancel", ui._undo_worker_order, "撤销末项", preload("res://ui/assets/orders/undo.png"))
	var unhitch := Art.icon_button(commands, "unhitch", preload("res://ui/assets/stable/unhitch.png"),
			Vector2.ZERO, Vector2(35, 35), ui._release_mounts, "解马", true)
	IconBadge.decorate(unhitch, COMMAND_KEYS["unhitch"], COMMAND_NAMES["unhitch"])
	unhitch.hide()
	var haul := Art.icon_button(commands, "haul", preload("res://ui/assets/logistics/load.png"),
			Vector2.ZERO, Vector2(35, 35), ui._open_haul, "运载", true)
	IconBadge.decorate(haul, COMMAND_KEYS["haul"], COMMAND_NAMES["haul"])
	haul.hide()
	bar.add_child(plans)
	plans.position = Vector2(170, 26)
	plans.configure(ui.match_game, ui._cost_text)
	plans.picked.connect(ui._set_mode)
	bar.add_child(build_info)
	build_info.size = Vector2(78, 142)
	var back := Art.button(build_info, "back", Vector2.ZERO, Vector2(35, 35), ui._close_build_menu, "返回", true)
	IconBadge.decorate(back, "Esc", "返回")
	build_info.add_child(page)
	page.flat = false
	page.focus_mode = FOCUS_NONE
	page.size = Vector2(39, 35)
	page.position = Vector2(39, 0)
	page.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	page.tooltip_text = "金锁表示尚未解锁。无锁的灰色图标表示缺少物资或本城不支持造船。"
	page.add_theme_font_size_override("font_size", 10)
	page.add_theme_color_override("font_color", Color("#ffdf76"))
	for state in ["normal", "pressed", "hover"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#421d10")
		style.set_border_width_all(1)
		style.border_color = Color("#996533") if state == "normal" else Color("#ffe06e")
		style.content_margin_left = 18
		style.content_margin_right = 1
		page.add_theme_stylebox_override(state, style)
	IconBadge.badge(page, "Tab", Vector2(1, 1), 10.0, 7)
	page.pressed.connect(_toggle_plans)
	build_info.add_child(build_status)
	build_status.position = Vector2(1, 41)
	build_status.size = Vector2(76, 91)
	build_status.mouse_filter = MOUSE_FILTER_PASS
	build_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	build_status.add_theme_font_size_override("font_size", 11)
	build_status.add_theme_color_override("font_color", Color("#ffdc87"))
	build_status.add_theme_color_override("font_shadow_color", Color.BLACK)
	for id in ["portrait", "logger", "miner", "builder", "porter"]:
		_textures[id] = Art.texture(id)
	ui.resized.connect(_layout)
	bar.add_child(commander)
	commander.hide()
	commander.add_child(lord_commands)
	commander.add_child(_commander_info)
	commander.add_child(appointments)
	appointments.configure(ui.match_game)
	appointments.closed.connect(_close_appointments)
	commander.visibility_changed.connect(_close_appointments)
	_layout()
	bar.add_child(opening)
	opening.hide()
	var skin := "red"
	if ui.match_game.config.has("skirmish"):
		match int(ui.match_game.config.skirmish.color):
			3, 4, 5, 7: skin = "silver"
			2, 6: skin = "jade"
		if skin != "red":
			top.texture = opening.art(skin + "_top")
			_footer = opening.art(skin)
			for label: Label in stats.values():
				label.add_theme_color_override("font_color", Color("#771615"))
				label.add_theme_color_override("font_shadow_color", Color("#e7d09f"))
			bar.queue_redraw()
	opening.configure(ui, self, skin)
	bar.add_child(transport)
	transport.configure(ui)
	add_child(greeting)
	greeting.game = ui.match_game
	if ui.match_game.config.has("skirmish"):
		ledger = preload("res://ui/rts/tax_ledger.gd").new()
		add_child(ledger)
		ledger.configure(ui, opening)
		disasters = preload("res://ui/rts/disaster_panel.gd").new()
		add_child(disasters)
		disasters.configure(ui.match_game)
		relief_button = MenuArt.hit(top, Rect2(0, 0, 74, 20), disasters.toggle)
		relief_button.add_theme_font_size_override("font_size", 13)
		if skin == "red":
			relief_button.add_theme_color_override("font_color", GOLD)
		else:
			relief_button.add_theme_color_override("font_color", Color("#771615"))
			relief_button.add_theme_color_override("font_shadow_color", Color("#e7d09f"))
		relief_button.visible = ui.match_game.config.skirmish.get("disasters", false)
		ledger.visibility_changed.connect(func():
			if ledger.visible:
				disasters.hide())
		disasters.visibility_changed.connect(func():
			if disasters.visible:
				ledger.hide())
		treasury_button = MenuArt.hit(top, Rect2(0, 0, 90, 19), ledger.toggle)
		treasury_button.tooltip_text = "税收清单"
		_layout()
	Look.crisp_text(self)


func show_commander(player: String, portrait: int, color: Color) -> void:
	commander.show()
	if not _commander_counts.is_empty():
		_refresh_counts(_ui.match_game)
		return
	MenuArt.portrait(commander, portrait, Rect2(178, 25, 70, 110))
	_rect(commander, Vector2(333, 10), Vector2(11, 9), color)
	MenuArt.caption(commander, player, Rect2(353, 1, bar.size.x - 600, 22), Color("#f4ca53"))
	var ink := Color("#3a1307")
	for i in 3:
		var spot := Vector2(258 + i * 81, 26)
		var mark := TextureRect.new()
		mark.texture = opening.art(["stat_morale", "stat_troops", "stat_general"][i])
		mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mark.mouse_filter = MOUSE_FILTER_IGNORE
		MenuArt.place(_commander_info, mark, Rect2(spot, Vector2(16, 16)))
		var count := MenuArt.caption(_commander_info, "", Rect2(spot.x + 19, 23, 59, 21), ink, false, 12)
		count.add_theme_font_override("font", Look.body_font(0.3))
		_commander_counts.append(count)
	# Legacy filenames follow the officer slots 30260–30263: 治安、科技、祭祀、政务.
	var hover := Look.flat(Color("#ffdf7b38"), Color("#92531e"), 2, 0)
	for i in RtsMatch.OFFICE_NAMES.size():
		var at := Vector2(258 + (i % 2) * 148, 49 + floori(i / 2.0) * 46)
		var slot := MenuArt.hit(_commander_info, Rect2(at - Vector2(2, 2), Vector2(146, 42)), _open_appointments.bind(i))
		slot.add_theme_stylebox_override("hover", hover)
		slot.add_theme_stylebox_override("pressed", hover)
		slot.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		slot.tooltip_text = "任命" + RtsMatch.OFFICE_NAMES[i] + "官"
		_office_buttons.append(slot)
		var icon := MenuArt.picture(slot, ["bow", "formation", "cavalry", "army"][i], Rect2(2, 2, 38, 38))
		icon.material = Art.gray()
		_office_icons.append(icon)
		var label := MenuArt.caption(slot, "", Rect2(46, 2, 100, 38), ink, false, 13)
		label.add_theme_font_override("font", Look.body_font(0.42))
		label.add_theme_color_override("font_shadow_color", Color(1.0, 0.95, 0.8, 0.62))
		_office_labels.append(label)
	# Original command 0x499 occupies the fourth slot on the ruler's panel.
	# A few legacy node names refer to different actions (lord, diplomacy, tax).
	# Share the same sprites as the corresponding unit cards and HUD commands.
	var actions := [
		["office", "县衙", _focus_office, MenuArt.texture("office")],
		["guard", "选中军士", _select_troops, opening.art("warrior")],
		["lord", "寻找闲置民夫", _ui._focus_idle, opening.art("resting")],
		["appoint", "任命治安、科技、祭祀或政务官", _open_appointments],
		["town", "城外战场", _ui._switch.bind(1), Art.texture("leave")],
		["treasury", "物资", _toggle_stock, Art.texture("stock")],
		["laborer", "选中本城民夫", _select_workers, MenuArt.texture("laborer")],
		["scrolls", "帮助", _toggle_help, MenuArt.texture("scrolls")],
	]
	for i in actions.size():
		var rect := Rect2(37 * (i % 2), 37 * floori(i / 2.0), 35, 35)
		var button: Button
		if actions[i][0] == "appoint":
			appoint_button = appointments.command(lord_commands, "appoint", rect.position, actions[i][2], actions[i][1])
			button = appoint_button
		else:
			button = Art.icon_button(lord_commands, actions[i][0], actions[i][3],
					rect.position, Vector2(35, 35), actions[i][2], actions[i][1], true)
		IconBadge.decorate(button, COMMANDER_KEYS[i], COMMANDER_NAMES[i])
	_refresh_counts(_ui.match_game)


func _open_appointments(role: RtsMatch.Office = appointments.role) -> void:
	if appoint_button.disabled or not commander.is_visible_in_tree():
		return
	lord_commands.hide()
	_commander_info.hide()
	appointments.open(role)


func _close_appointments() -> void:
	appointments.hide()
	lord_commands.show()
	_commander_info.show()


func _refresh_counts(game: RtsMatch) -> void:
	var generals := 0
	var soldiers := 0
	for unit in game.units:
		if unit.side == 0 and unit.alive and unit.kind in RtsUnit.MILITARY:
			if unit.kind == "general":
				generals += 1
			else:
				soldiers += 1
	_commander_counts[0].text = "%d/100" % game.morale
	_commander_counts[1].text = str(soldiers)
	_commander_counts[2].text = str(generals)
	appoint_button.disabled = game.research == null or game.paused or game.finished
	appoint_button.material = Art.gray() if appoint_button.disabled else null
	for i in _office_icons.size():
		var officer := game.appointed(i)
		_office_buttons[i].disabled = appoint_button.disabled
		_office_icons[i].material = null if officer != null else Art.gray()
		_office_labels[i].text = RtsMatch.OFFICE_NAMES[i] + "官\n" + (str(officer.data.label) if officer != null else "未任命")
	if appointments.visible:
		appointments.refresh()


func _focus_office() -> void:
	var game: RtsMatch = _ui.match_game
	_ui._switch(game.local_city())
	_ui._choose([] as Array[RtsUnit], false)
	_ui.selected_building = game.first_building("office", game.active_map, 0)
	if _ui.selected_building != null:
		game.center_camera(_ui.selected_building.position)


func _select_troops() -> void:
	var game: RtsMatch = _ui.match_game
	var units := game.units.filter(func(u): return u.map_index == game.active_map and u.kind in RtsUnit.MILITARY and _ui._selectable(u))
	if not units.is_empty():
		_ui._choose(units, false)
		game.center_camera(units[0].position)


func _select_workers() -> void:
	var game: RtsMatch = _ui.match_game
	var city := game.local_city()
	var workers := game.units.filter(func(u): return u.map_index == city and u.kind == "worker" and _ui._selectable(u))
	if not workers.is_empty():
		_ui._switch(city)
		_ui._choose(workers, false)
		game.center_camera(workers[0].position + Vector3(2, 0, -1))


func _command(id: String, action: Callable, tip: String, icon: Texture2D = null) -> Button:
	var button := Art.icon_button(commands, id, icon if icon != null else Art.texture(id),
			Vector2.ZERO, Vector2(35, 35), action, tip, true)
	IconBadge.decorate(button, str(COMMAND_KEYS.get(id, "")), str(COMMAND_NAMES.get(id, "")))
	return button


func _build_top() -> void:
	add_child(top)
	top.texture = Art.texture("bar")
	top.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	top.mouse_filter = MOUSE_FILTER_STOP
	for key in ["map", "residents", "workers", "gold"]:
		var label := Label.new()
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", GOLD)
		label.add_theme_color_override("font_shadow_color", Color("#33251a"))
		label.add_theme_constant_override("shadow_offset_y", 1)
		top.add_child(label)
		stats[key] = label
		if key != "map":
			Art.picture(top, key, Vector2.ZERO, Vector2(16, 16)).name = key
	Art.button(top, "menu", Vector2(2, 2), Vector2(22, 14), _ui._toggle_pause, "菜单")
	Art.button(top, "help", Vector2(30, 2), Vector2(22, 14), _toggle_help, "帮助")
	Art.button(top, "settings", Vector2.ZERO, Vector2(22, 14), _toggle_tabs, "切换地图")
	Art.button(top, "stock", Vector2.ZERO, Vector2(22, 14), _toggle_stock, "物资")


func _toggle_stock() -> void:
	if _ui.match_game.config.has("skirmish"):
		opening.stock_open = not opening.stock_open
		return
	_ui._resources.visible = not _ui._resources.visible


func _toggle_help() -> void:
	_ui._help.visible = not _ui._help.visible


func _toggle_tabs() -> void:
	var tabs: Control = _ui._group_tabs[0].get_parent()
	tabs.visible = not tabs.visible


func _layout() -> void:
	var screen := get_viewport_rect().size
	var factor := minf(screen.x / 800.0, screen.y / 600.0)
	if factor <= 0.0:
		return
	scale = Vector2.ONE * factor
	size = screen / factor
	top.size = Vector2(size.x, 20)
	stats.map.position = Vector2(58, 0)
	var anchors := {"residents": 0.375, "workers": 0.5, "gold": 0.75}
	for key in anchors:
		var x := roundf(size.x * anchors[key])
		top.get_node(key).position = Vector2(x, 1)
		stats[key].position = Vector2(x + 19, 0)
	top.get_node("settings").position = Vector2(size.x - 56, 2)
	top.get_node("stock").position = Vector2(size.x - 26, 2)
	if ledger != null:
		ledger.position = Vector2((size.x - 416) / 2, (size.y - HEIGHT - 384 + 20) / 2)
		disasters.position = ledger.position
		relief_button.position = Vector2(roundf(size.x * 0.625) - 12, 0)
		treasury_button.position = Vector2(top.get_node("gold").position.x, 0)
	bar.position = Vector2(0, size.y - HEIGHT)
	bar.size = Vector2(size.x, HEIGHT)
	field_map.position.x = size.x - 140
	bar.get_node("battlefield").position = Vector2(size.x - 134, 16)
	var x := size.x - SIDE - ORDERS
	commands.position = Vector2(x + 5, 10)
	commander.position = Vector2.ZERO
	lord_commands.position = commands.position
	appointments.layout(commands.position)
	if opening.is_inside_tree() and opening.controller != null:
		opening.layout()
	build_info.position = commands.position
	filters.position = Vector2(x - 45, 31)
	portraits.size = Vector2(filters.position.x - portraits.position.x - 4, 122)
	bar.queue_redraw()


func _draw_bar() -> void:
	var right := SIDE + ORDERS
	# The HUD frame art is authored at 3x (2400x486); keep the 800x600 slice grid.
	var k := _footer.get_width() / 800.0
	var h := _footer.get_height()
	var w := bar.size.x
	bar.draw_texture_rect_region(_footer, Rect2(0, 0, SIDE, HEIGHT), Rect2(0, 0, SIDE * k, h))
	bar.draw_texture_rect_region(_footer, Rect2(w - right, 0, right, HEIGHT), Rect2(566 * k, 0, right * k, h))
	# Frame metrics on the native 800 grid. The wooden posts, the baked edge
	# shading and the dragon medallion stay 1:1; only extra widescreen space is
	# filled, with mirrored parchment wings (no stretching, no gaps).
	var post := 32.0 / 3.0
	var tail := 10.0 / 3.0
	var inner_l := SIDE + post
	var inner_r := w - right - tail
	var edge := 24.0
	var art_l := 482.0 / 3.0
	var art_r := 1688.0 / 3.0
	var extra := (inner_r - inner_l - (art_r - art_l)) * 0.5
	bar.draw_texture_rect_region(_footer, Rect2(SIDE, 0, post, HEIGHT), Rect2(150 * k, 0, post * k, h))
	bar.draw_texture_rect_region(_footer, Rect2(inner_r, 0, tail, HEIGHT), Rect2(art_r * k, 0, tail * k, h))
	if extra <= 0.01:
		bar.draw_texture_rect_region(_footer, Rect2(inner_l, 0, inner_r - inner_l, HEIGHT),
				Rect2(art_l * k, 0, (art_r - art_l) * k, h))
		return
	bar.draw_texture_rect_region(_footer, Rect2(inner_l, 0, edge, HEIGHT), Rect2(art_l * k, 0, edge * k, h))
	bar.draw_texture_rect_region(_footer, Rect2(inner_r - edge, 0, edge, HEIGHT),
			Rect2((art_r - edge) * k, 0, edge * k, h))
	var s0 := art_l + edge
	var s1 := art_r - edge
	var mid_w := s1 - s0
	bar.draw_texture_rect_region(_footer, Rect2(inner_l + extra + edge, 0, mid_w, HEIGHT),
			Rect2(s0 * k, 0, mid_w * k, h))
	var half := extra * 0.5
	var wing := Rect2(s0 * k, 0, half * k, h)
	_draw_wrap(Rect2(inner_l + edge, 0, half, HEIGHT), wing, false)
	_draw_wrap(Rect2(inner_l + edge + half, 0, half, HEIGHT), wing, true)
	var right_wing := Rect2((s1 - half) * k, 0, half * k, h)
	_draw_wrap(Rect2(inner_r - edge - extra + half, 0, half, HEIGHT), right_wing, false)
	_draw_wrap(Rect2(inner_r - edge - extra, 0, half, HEIGHT), right_wing, true)


func _draw_wrap(dst: Rect2, src: Rect2, flipped: bool) -> void:
	if dst.size.x <= 0.01:
		return
	if not flipped:
		bar.draw_texture_rect_region(_footer, dst, src)
		return
	bar.draw_set_transform(Vector2(dst.end.x, 0.0), 0.0, Vector2(-1.0, 1.0))
	bar.draw_texture_rect_region(_footer, Rect2(0.0, dst.position.y, dst.size.x, dst.size.y), src)
	bar.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _toggle_plans() -> void:
	_ui._set_mode("")
	plans.show_all_plans(not plans.expanded)
	_ui._refresh_text()


func _construction_status(game: RtsMatch, choice: String) -> String:
	if game.research == null:
		return ""
	var lines := "%s科技\n解锁 %d/%d\n可建 %d" % [
			plans.Rules.LEVELS[game.research.level], plans.unlocked_count, plans.buttons.size(), plans.available]
	if choice in plans.buttons:
		return lines + "\n\n" + str(game.config.buildings[choice].label)
	var lab := game.research
	if lab.level < lab.MAX_LEVEL:
		lines += "\n研究 %d/%d" % [lab.tier_count(), lab.REQUIRED]
		lines += "\n科技升级中" if lab.tier_count() >= lab.REQUIRED and not lab.can_upgrade() else "\n升级 %d金" % lab.upgrade_option().cost.gold
	return lines


func _select_weakest() -> void:
	var weakest := _members[0]
	for unit in _members:
		if unit.health < weakest.health:
			weakest = unit
	_ui._choose([weakest] as Array[RtsUnit], false)


func _select_idle() -> void:
	var selection: Array[RtsUnit] = []
	for unit: RtsUnit in _ui.match_game.units:
		if unit.map_index == _ui.match_game.active_map and _ui.match_game.is_idle(unit):
			selection.append(unit)
	if not selection.is_empty():
		_ui._choose(selection, false)


func _populate(units: Array[RtsUnit]) -> void:
	_members = units.duplicate()
	_icons.clear()
	_bars.clear()
	for card in cards.get_children():
		card.free()
	portraits.scroll_vertical = 0
	for unit in units:
		var card := Button.new()
		card.flat = true
		card.focus_mode = FOCUS_NONE
		card.custom_minimum_size = Vector2(43, 43)
		card.pressed.connect(_ui._choose.bind([unit] as Array[RtsUnit], false))
		cards.add_child(card)
		_rect(card, Vector2(3, 3), Vector2(40, 40), Color.BLACK)
		_icons.append(Art.picture(card, "portrait", Vector2.ZERO, Vector2(40, 40)))
		_bars.append(_rect(card, Vector2(5, 34), Vector2(30, 4), Color("#008100")))


func _rect(parent: Control, at: Vector2, extent: Vector2, color: Color) -> ColorRect:
	var rect := ColorRect.new()
	rect.position = at
	rect.size = extent
	rect.color = color
	rect.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(rect)
	return rect


func _portrait(unit: RtsUnit) -> String:
	if unit.orders.is_empty():
		return "portrait"
	var order := unit.orders[0]
	match order.kind:
		RtsOrder.Kind.GATHER:
			if unit.delivery_target != null or unit.cargo_material >= unit.carry_capacity():
				return "porter"
			return "miner" if order.option == "iron" else "logger"
		RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR:
			return "builder"
		RtsOrder.Kind.RETURN_MATERIAL, RtsOrder.Kind.HAUL:
			return "porter"
	return "portrait"


func refresh(game: RtsMatch, units: Array[RtsUnit], building: bool, choice: String) -> void:
	city_selector.refresh(game, town_map.map_index)
	if commander.visible and not _commander_counts.is_empty():
		_refresh_counts(game)
	var field := game.active_map == 1 and game.config.has("skirmish")
	stats.map.text = game.config.scenario_name if field else game.config.maps[game.active_map].label
	for key in ["residents", "workers"]:
		stats[key].visible = not field
		top.get_node(key).visible = not field
	top.get_node("stock").visible = not field
	if ledger != null and ledger.visible:
		ledger.refresh()
	var city := game.local_city()
	if disasters != null:
		var count: int = game.temples.disasters.get(city, {}).size()
		relief_button.text = "灾情 %d" % count if count else "灾情"
		if disasters.visible:
			disasters.refresh()
	stats.residents.text = str(game.residents if city == 0 else game.first_building("office", city, 0).villagers)
	stats.workers.text = "%d/%d" % [game.worker_count(0, city), game.population_limit(0, city)]
	stats.gold.text = str(game.treasury)
	if units != _members:
		_populate(units)
	transport.sync(choice, commands.position)
	var active := not units.is_empty() and not building and not transport.visible
	var single := game.config.has("skirmish") and units.size() == 1
	portraits.visible = active and not single
	filters.visible = active
	commands.visible = active
	var hitched := units.any(func(u): return u.mount != null)
	var haul := active and units.size() == 1 and game.first_building("warehouse", units[0].map_index, 0) != null
	commands.get_node("unhitch").visible = hitched
	commands.get_node("haul").visible = haul and not hitched
	filters.get_node("mounted_haul").visible = haul and hitched
	build_info.visible = building
	plans.visible = building
	if building:
		plans.refresh(game, choice)
		var shown := plans.get_children().filter(func(item: Node) -> bool: return (item as Button).visible).size()
		var columns := 6 if single and bar.size.x < 900 and shown <= 12 else 8
		if plans.columns != columns:
			plans.columns = columns
			plans.reset_size()
		plans.position.x = 170 if columns == 8 and single and bar.size.x < 900 else (260 if single else 170)
		if game.research == null and not plans.expanded and choice in plans.buttons and not plans.buttons[choice].visible:
			plans.show_all_plans(true)
		page.text = "可建" if plans.expanded else "全部"
		build_status.text = _construction_status(game, choice)
		build_status.tooltip_text = plans.Rules.research_hint(game)
		if game.research != null and game.research.level == 1:
			build_status.tooltip_text += "\n市场 [M] 需要高级科技和本城作坊。点「全部」可查看建造费用。"
	elif active:
		for i in units.size():
			var unit := units[i]
			_icons[i].texture = _textures[_portrait(unit)]
			_bars[i].size.x = 30.0 * unit.health / unit.data.hp
		_enable("return", units.any(func(u): return game.can_abandon_work(u)))
		_enable("cancel", not choice.is_empty() or units.any(func(u): return not u.orders.is_empty()))
		_enable("build", game.owns_city(game.active_map))
		_enable("repair", game.owns_city(game.active_map) or game.can_control_gate(game.active_map))
		_enable("leave", game.active_map != RtsMatch.CityConnections.FIELD)


func _enable(id: String, enabled: bool) -> void:
	var btn := commands.get_node(id) as Button
	btn.disabled = not enabled
	btn.material = null if enabled else Art.gray()
