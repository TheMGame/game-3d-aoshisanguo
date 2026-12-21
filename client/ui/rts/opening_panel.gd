extends Control
## Draw in the 800 x 600 HUD coordinates, keeping the actual selection and orders in the controller.
const Art := preload("res://ui/rts/worker_art.gd")
const AcademyPanel := preload("res://ui/rts/academy_panel.gd")
const InnPanel := preload("res://ui/rts/inn_panel.gd")
const BarracksPanel := preload("res://ui/rts/barracks_panel.gd")
const Arsenal := preload("res://scripts/rts/economy/arsenal_production.gd")
const DIR := "res://ui/assets/opening/"
const INK := Color("#651e0f")
const GOLD := Color("#ffdf50")
const ROLES := {"general": "warrior", "spearman": "spear", "archer": "bow", "swordsman": "blade",
		"axeman": "axeman_card", "gold_spearman": "gold_spearman_card", "crossbowman": "crossbowman_card",
		"ballista": "ballista"}
# The two 70 x 110 source portraits have transposed filenames.
const PORTRAIT_FILES := {"gate": "market", "market": "gate"}
# Original cards 30030, 30032 and 30033. The existing 30032 texture shows
# a worker making rations, despite the filename wine.png.
const JOBS := {"grain": "grain", "meat": "meat", "food": "wine", "wine": "brewing", "": "resting"}
const JOB_LABELS := {"": "待命", "grain": "种田", "meat": "养猪", "food": "制粮", "wine": "酿酒"}
const MATERIAL := {"grain": "field", "meat": "pig", "food": "rations", "wine": "drink"}
const BUILDING_NAMES := {"office": "州府", "arch": "牌楼", "village": "村庄"}
const RECRUIT_SHADER := preload("res://ui/rts/recruit_card.gdshader")

var controller: Control
var game: RtsMatch
var hud: Control
var _art := {}
var _jobs: Array[RtsUnit] = []
var pending_jobs: Dictionary[RtsUnit, String] = {}
var _tax: HSlider
var _queue: Array[TextureRect] = []
var _hotspots: Array[Rect2] = []
var _people: Array[RtsUnit] = []
var _garrison: Array[RtsUnit] = []
var _legacy_parent: Control
var _orders: GridContainer
var _selected: RtsStructure
var workshop_member: RtsUnit
var academy: AcademyPanel
var inn: InnPanel
var barracks: BarracksPanel
var _grid: Control
var _stock: Control
var stock_open := false
var _drawer: Texture2D
var _notes: Array[Dictionary] = []
var _red_alert := false
const ASSAULT := "你正遭受攻击！"
var _notices: Control


func configure(ui: Control, bar_hud: Control, skin: String) -> void:
	controller = ui
	game = ui.match_game
	hud = bar_hud
	_tax = HSlider.new()
	_grid = Control.new()
	_stock = Control.new()
	_notices = Control.new()
	mouse_filter = MOUSE_FILTER_IGNORE
	_orders = ui._command_row
	_legacy_parent = _orders.get_parent()
	_drawer = art(skin + "_row")
	if game.config.has("skirmish"):
		for key: String in game.STORES:
			art(MATERIAL.get(key, key))
		for id in ["farm", "labor", JOBS[""], JOBS.grain, JOBS.meat]:
			art(id)
	# Only the individual cards intercept clicks. Blank parchment stays with the bar.
	add_child(_grid)
	_grid.gui_input.connect(_click)
	_grid.position = Vector2(166, 24)
	_grid.size = Vector2(350, 130)
	_grid.mouse_filter = MOUSE_FILTER_STOP
	academy = AcademyPanel.new()
	add_child(academy)
	academy.configure(game, hud)
	inn = InnPanel.new()
	add_child(inn)
	inn.configure(game)
	barracks = BarracksPanel.new()
	add_child(barracks)
	barracks.configure(game)
	for i in 10:
		var card := TextureRect.new()
		card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		card.texture = Art.texture("portrait")
		card.position = Vector2(260 + 45 * (i % 5), 68 + 43 * floori(i / 5.0))
		card.size = Vector2(40, 40)
		card.material = ShaderMaterial.new()
		card.material.shader = RECRUIT_SHADER
		card.gui_input.connect(_cancel_recruit.bind(i))
		add_child(card)
		_queue.append(card)
	add_child(_tax)
	_tax.position = Vector2(268, 72)
	_tax.size = Vector2(234, 25)
	_tax.step = 1
	_tax.tooltip_text = controller.office_panel.slider.tooltip_text
	_tax.add_theme_icon_override("grabber", preload("res://ui/assets/hud/tax_knob.svg"))
	_tax.value_changed.connect(func(value): controller.office_panel.slider.value = value)
	_tax.hide()
	hud.add_child(_stock)
	_stock.size = Vector2(80, 132)
	_stock.mouse_filter = MOUSE_FILTER_STOP
	_stock.draw.connect(_draw_stock)
	hud.add_child(_notices)
	_notices.mouse_filter = MOUSE_FILTER_IGNORE
	_notices.draw.connect(_draw_notes)
	hud.resized.connect(layout)
	layout()
	hide()


func layout() -> void:
	size = hud.bar.size
	academy.layout(hud.commands.position)
	inn.layout(hud.commands.position.x)
	barracks.layout(hud.commands.position.x)
	_stock.position = Vector2(hud.size.x - 80, 20)
	_notices.position = Vector2(10, hud.size.y - 210)
	if _orders.get_parent() == hud.bar:
		_orders.position = hud.commands.position


func style_orders() -> void:
	var arch := _selected != null and _selected.kind == "arch"
	_orders.layout_direction = LAYOUT_DIRECTION_RTL if arch else LAYOUT_DIRECTION_INHERITED
	var icons := {"出城": "leave", "停止": "stop", "撤销末项": "back",
			"取消施工": "back", "撤出": "back", "调整赋税": "tax",
			"种田": "grain", "养猪": "meat", "休工": "resting", "复工": "grain",
			"全部休工": "resting", "全部复工": "repeat", "制粮": "rations", "酿酒": "drink",
			"结队": "link", "解散": "cancel"}
	for button: Button in _orders.get_children():
		var key := button.text if not button.text.is_empty() else button.tooltip_text
		if key in icons:
			button.icon = art(icons[key])
		if button.disabled or (key == "招募民夫" and arch and _selected.repeat_recruit):
			button.material = Art.gray()
		button.text = ""
		button.custom_minimum_size = Vector2(35, 35)
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 34)
		button.add_theme_color_override("icon_disabled_color", Color.WHITE)
		for state in ["normal", "hover", "pressed", "disabled"]:
			var edge := StyleBoxFlat.new()
			edge.set_border_width_all(1)
			edge.set_content_margin_all(1)
			edge.border_color = Color("#574331") if state in ["normal", "disabled"] else Color("#ffe480")
			edge.bg_color = Color("#301e13")
			button.add_theme_stylebox_override(state, edge)
	_orders.reset_size()
	_orders.position = hud.commands.position


func art(id: String) -> Texture2D:
	if not _art.has(id):
		var path := DIR + str(PORTRAIT_FILES.get(id, id)) + ".png"
		if id == "ballista":
			path = "res://ui/assets/worker/ballista.svg"
		elif id == "guard":
			path = "res://ui/assets/skirmish/guard.png"
		elif id.begins_with("inn/"):
			path = "res://ui/assets/%s.png" % id
		_art[id] = load(path) if ResourceLoader.exists(path) else Art.texture(id)
	return _art[id]


func _draw_stock() -> void:
	if not is_instance_valid(game) or not stock_open or game.active_map != 0:
		return
	for i in game.STORES.size():
		var key: String = game.STORES[i]
		var y: int = 22 * i
		_stock.draw_texture_rect(_drawer, Rect2(0, y, 80, 22), false)
		_stock.draw_texture_rect(art(MATERIAL.get(key, key)), Rect2(3, y + 3, 16, 16), false)
		var count := str(game.stocks[0].count(key))
		_stock.draw_string(get_theme_default_font(), Vector2(24, y + 17), count, HORIZONTAL_ALIGNMENT_LEFT, 54, 12, Color.BLACK)
		_stock.draw_string(get_theme_default_font(), Vector2(23, y + 16), count, HORIZONTAL_ALIGNMENT_LEFT, 54, 12, GOLD)


func report(message: String) -> void:
	if message.is_empty() or not is_inside_tree():
		return
	var alert := message.ends_with(ASSAULT)
	if alert:
		_red_alert = not _red_alert
		# Successive warnings for one city replace its previous line.
		for i in range(_notes.size() - 1, -1, -1):
			if _notes[i].message == message:
				_notes.remove_at(i)
	if not _notes.is_empty() and _notes.back().message == message:
		_notes.back().until = game.elapsed + 6.0
	else:
		_notes.append({"message": message, "until": game.elapsed + (8.0 if alert else 6.0),
				"red": alert and _red_alert})
	while _notes.size() > 4:
		_notes.pop_front()
	_notices.queue_redraw()


func _draw_notes() -> void:
	var font := get_theme_default_font()
	for i in _notes.size():
		var at := Vector2(0, (i - _notes.size() + 1) * 23)
		var message: String = _notes[i].message
		_notices.draw_string(font, at + Vector2.ONE, message, HORIZONTAL_ALIGNMENT_LEFT, 590, 12, Color.BLACK)
		if message.ends_with(ASSAULT):
			var town := message.trim_suffix(ASSAULT)
			_notices.draw_string(font, at, town, HORIZONTAL_ALIGNMENT_LEFT, 590, 12, Color.YELLOW)
			at.x += font.get_string_size(town, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			_notices.draw_string(font, at, ASSAULT, HORIZONTAL_ALIGNMENT_LEFT, 590, 12,
					Color.RED if _notes[i].red else Color.YELLOW)
			continue
		_notices.draw_string(font, at, message, HORIZONTAL_ALIGNMENT_LEFT, 590, 12,
				Color.YELLOW if message.begins_with("选择") or message.contains("不足") else Color("#fff2d8"))


func sync(enabled: bool, show_orders: bool) -> void:
	if enabled != (_orders.get_parent() == hud.bar):
		_orders.reparent(hud.bar if enabled else _legacy_parent, false)
		_orders.columns = 2 if enabled else 3
		_orders.add_theme_constant_override("h_separation", 2 if enabled else 4)
		_orders.add_theme_constant_override("v_separation", 2 if enabled else 4)
		_orders.reset_size()
		layout()
	_orders.visible = not enabled or show_orders
	_stock.visible = enabled and stock_open and game.active_map == 0
	if _stock.visible:
		_stock.queue_redraw()
	_notices.visible = enabled
	for i in range(_notes.size() - 1, -1, -1):
		if _notes[i].until <= game.elapsed:
			_notes.remove_at(i)
			_notices.queue_redraw()
	var units: Array[RtsUnit] = controller.selected_units
	visible = enabled and (show_orders or units.size() == 1) and not hud.commander.visible
	var building: RtsStructure = controller.selected_building
	var operational := visible and building != null and building.side == 0 and building.is_complete()
	academy.sync(building if operational and building.kind == "academy" else null)
	inn.sync(building if operational and building.kind == "inn" else null)
	barracks.sync(building if operational and building.is_barracks() else null)
	_tax.visible = operational and controller.editing_tax
	if _tax.visible:
		_tax.position.y = 96 if building.kind == "village" else 72
		_tax.set_value_no_signal(controller.office_panel.slider.value)
	if not visible or _selected != controller.selected_building:
		pending_jobs.clear()
	if not visible:
		return
	_selected = controller.selected_building
	var site := _selected
	var recruiting := site != null and site.kind == "arch" and site.is_complete()
	var manufacturing: bool = operational and site.kind == "arsenal" and game.config.units.has("ballista")
	for i in _queue.size():
		var card := _queue[i]
		card.visible = (recruiting or manufacturing) and i < site.queue.size()
		if not card.visible:
			continue
		card.texture = art("ballista" if manufacturing else "portrait")
		card.tooltip_text = "点击撤销这辆弩车，退回全部制造费用。" if manufacturing else "左键撤销末项并停止循环，右键取消全部招募。"
		card.material.set_shader_parameter("looping", recruiting and site.repeat_recruit)
		if i == 0:
			var progress := Arsenal.progress(site) if manufacturing else float(site.queue[0].progress) / 250.0
			card.material.set_shader_parameter("progress", progress)
	_grid.visible = not controller._build_menu and not academy.visible and not inn.visible and not barracks.visible
	_grid.size.x = hud.commands.position.x - _grid.position.x - 9 if controller.prop_id == controller.GATE_ID else 350
	_jobs.clear()
	if not controller.selected_plot.is_empty() and (site == null or controller.selected_plot not in site.plots):
		controller.selected_plot = {}
	if not controller.selected_plot.is_empty():
		pending_jobs.clear()
	elif site != null and site.kind in ["farm", "workshop"]:
		_jobs.assign(site.reserved_jobs.keys())
		for worker: RtsUnit in pending_jobs.keys():
			if worker not in _jobs:
				pending_jobs.erase(worker)
	_grid.tooltip_text = "左键换工，勾选确认。右键撤出并丢弃货物。\nShift＋左键休工或复工，Ctrl＋左键应用到全体。" if not _jobs.is_empty() else ""
	if workshop_member not in _jobs:
		workshop_member = _jobs[0] if not _jobs.is_empty() else null
	_people.assign(units)
	if _people.size() > 1 and _people.any(func(u): return u.kind == "general"):
		_people.sort_custom(func(a, b): return a.kind == "general" and b.kind != "general")
	queue_redraw()


func order_ballista(site: RtsStructure) -> void:
	if controller.selected_building != site:
		return
	if not Arsenal.enqueue(game, site):
		controller.sounds.reject()
		return
	controller._refresh_text()


func cancel_ballista(site: RtsStructure, index := -1) -> void:
	if controller.selected_building == site and Arsenal.cancel(game, site, index):
		controller._refresh_text()


func _cancel_recruit(event: InputEvent, index: int) -> void:
	if not event is InputEventMouseButton or not event.pressed or not is_instance_valid(_selected):
		return
	if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if _selected.kind == "arsenal":
			cancel_ballista(_selected, index)
		elif _selected.kind == "arch":
			for i in (_selected.queue.size() if event.button_index == MOUSE_BUTTON_RIGHT else 1):
				game.cancel_job(_selected)
		accept_event()


func finish_jobs(apply: bool) -> void:
	if apply and is_instance_valid(_selected) and controller.selected_building == _selected:
		for worker: RtsUnit in pending_jobs:
			game.economy.assign_job(_selected, worker, pending_jobs[worker])
	pending_jobs.clear()
	controller._state_key = ""
	controller._refresh_text()


func _click(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed:
		return
	var at: Vector2 = event.position + _grid.position
	for i in _hotspots.size():
		if not _hotspots[i].has_point(at):
			continue
		if controller.prop_id == controller.GATE_ID and i < _garrison.size():
			if event.button_index != MOUSE_BUTTON_LEFT or not game.can_control_gate(game.active_map):
				return
			var member := _garrison[i]
			if not is_instance_valid(member) or member not in game.city_gate(game.active_map).garrison:
				return
			if member in controller.gate_members:
				controller.gate_members.erase(member)
			else:
				controller.gate_members.append(member)
			controller.sounds.click()
			controller._refresh_text()
		elif i < _jobs.size() and is_instance_valid(_selected):
			var worker := _jobs[i]
			if game.paused or game.finished or not _selected.reserved_jobs.has(worker):
				return
			if event.button_index == MOUSE_BUTTON_RIGHT:
				if not game.abandon_work(worker):
					return
				pending_jobs.erase(worker)
			elif event.button_index == MOUSE_BUTTON_LEFT and (event.shift_pressed or event.ctrl_pressed):
				if event.ctrl_pressed:
					controller._rest_farm(_selected, _jobs.any(func(u): return not u.resting))
				else:
					game.economy.toggle_rest(_selected, worker)
			elif event.button_index == MOUSE_BUTTON_LEFT:
				var farm := _selected.kind == "farm"
				if farm:
					controller._farm_panel.selected = worker
				else:
					workshop_member = worker
				var cycle := ["", "grain", "meat"] if farm else ["", "food", "wine"]
				var current: String = _selected.reserved_jobs[worker]
				var next: String = cycle[(cycle.find(pending_jobs.get(worker, current)) + 1) % cycle.size()]
				if next == current:
					pending_jobs.erase(worker)
				else:
					pending_jobs[worker] = next
			controller._state_key = ""
			controller._refresh_text()
		elif i < _people.size() and is_instance_valid(_people[i]):
			controller._choose([_people[i]] as Array[RtsUnit], false)
		accept_event()
		return


func _text(value: String, x: float, y: float, width := 80, centered := false, tint := INK) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), value,
			HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT, width, 12, tint)


func _stat(icon: String, value: String, x: int, y: int, edge := 16) -> void:
	draw_texture_rect(art(icon), Rect2(x, y, edge, edge), false)
	_text(value, x + edge + 3, y + edge * 0.5 + 5)


func _heading(value: String) -> void:
	var span := size.x - 384
	_text(value, 151, 20, span, true, Color.BLACK)
	_text(value, 150, 19, span, true, GOLD)


func _portrait(id: String, hp: float, maximum: float, background := "") -> void:
	var box := Rect2(178, 27, 70, 110)
	if not background.is_empty():
		draw_texture_rect(art(background), box, false)
	if id == "ballista":
		box = Rect2(178, 47, 70, 70)
	draw_texture_rect(art(id), box, false)
	if id == "elite_barracks":
		# The legacy portrait has a baked-in P. Show the Chinese hotkey used here.
		draw_rect(Rect2(233, 119, 15, 18), Color("#49220e"))
		draw_rect(Rect2(233, 119, 15, 18), Color("#bc8745"), false, 1)
		_text("U", 233, 133, 15, true, GOLD)
	_text("%d/%d" % [hp, maximum], 170, 151, 86, true)


func _card(id: String, x: int, y: int, ratio: float, selected := false, edge := 40) -> void:
	var box := Rect2(x, y, edge, edge)
	_hotspots.append(box)
	draw_rect(Rect2(x + 3, y + 3, edge, edge), Color.BLACK)
	draw_texture_rect(art(id), box, false)
	if selected:
		draw_rect(box, GOLD, false, 1)
	if ratio >= 0:
		var meter := Rect2(x + edge * 0.125, y + edge * 0.85, edge * 0.75, edge * 0.1)
		draw_rect(meter, Color("#321e0a"))
		meter.size.x *= clampf(ratio, 0, 1)
		draw_rect(meter, Color("#008100"))


func _gate() -> void:
	_heading("城门")
	var gate = game.city_gate(game.active_map)
	if gate == null:
		return
	_portrait("gate", gate.health, gate.MAX_HEALTH)
	if gate.side != 0 or gate.garrison.is_empty():
		return
	# Keep the drawn lineup for hit testing. A casualty can change the roster before the next draw.
	_garrison.assign(gate.garrison)
	var available := floori(_grid.position.x + _grid.size.x) - 260
	var columns := clampi(floori(available / 46.0), ceili(_garrison.size() / 2.0), 12)
	var spacing := mini(46, floori(float(available) / columns))
	var edge := mini(40, spacing - 4)
	for i in _garrison.size():
		var unit := _garrison[i]
		var x := 260 + (i % columns) * spacing
		var y := 66 + floori(float(i) / columns) * 44
		_card(ROLES.get(unit.kind, "portrait"), x, y, unit.health / float(unit.data.hp), unit in controller.gate_members, edge)


func _draw() -> void:
	_hotspots.clear()
	_garrison.clear()
	if is_instance_valid(_selected) and not _selected.destroyed:
		_building(_selected)
	elif not _people.is_empty():
		_units()
	elif is_instance_valid(controller.selected_resource):
		var resource: WoodSource = controller.selected_resource
		_heading("树木" if resource.resource_kind == "wood" else "铁矿")
		_stat(resource.resource_kind, str(resource.remaining), 190, 35)
	elif not controller.prop_id.is_empty():
		var id: String = controller.prop_id
		if id == controller.GATE_ID:
			_gate()
			return
		_heading(game.config.profiles.get(id, {}).get("label", ""))
		if id in ["MODEL-141", "MODEL-142", "MODEL-143"]:
			draw_texture_rect(art("buddha"), Rect2(178, 27, 70, 110), false)


func _units() -> void:
	var u := _people[0]
	if _people.size() == 1:
		_heading(u.data.label)
		var card := "huangfu" if u.data.label == "皇甫嵩" else u.kind
		if card == "general":
			card = "inn/" + str(u.data.model)
		_portrait(card, u.health, u.data.hp, "sky" if u.kind == "worker" else "dusk")
		if u.kind == "ballista":
			_text("远程器械", 262, 43, 105)
			_text(u.intent if not u.intent.is_empty() else "待命", 372, 43, 136)
			_text("攻击 %d–%d" % [u.data.get("min_damage", u.data.damage), u.data.get("max_damage", u.data.damage)], 262, 73, 115)
			_text("射程 %s–%s" % [u.data.get("min_range", 0), u.data.range], 382, 73, 120)
			_text("移速 %s" % u.data.speed, 262, 103, 115)
			_text("装填 %s 秒" % u.data.period, 382, 103, 120)
			_text("右键敌军攻击，按 %s 攻击移动" % controller._key_name("attack_move"), 262, 135, 245)
		elif u.kind == "worker":
			if controller._build_menu:
				return
			_card(hud._portrait(u), 260, 27, u.health / float(u.data.hp))
			_stat("gold", str(u.labor_level), 307, 29)
			_stat("wood", str(u.carry_capacity()), 367, 29)
			_stat("labor", str(u.pace()), 434, 29)
			if u.cargo_material > 0:
				_stat(MATERIAL.get(u.material_kind, u.material_kind), str(u.cargo_material), 260, 80)
			if u.training > 0:
				_text("保留训练度 %d" % u.training, 365, 94, 145)
		else:
			_stat("gold", str(u.data.get("level", 1)), 262, 32)
			if u.kind == "general" and u.data.has("intelligence"):
				_text("智力 %d　武力 %d　统帅 %d" % [u.data.intelligence, u.data.strength, u.data.leadership], 310, 45, 240)
			_stat("troops", "%d–%d" % [u.data.get("min_damage", u.data.damage), u.data.get("max_damage", u.data.damage)], 262, 62)
			_stat("health", "%d/%d" % [u.health, u.data.hp], 262, 92)
			_stat("labor", str(u.data.speed), 365, 62)
			_stat("officer", str(u.data.range), 449, 62)
			if u.kind in RtsUnit.SOLDIERS:
				_text("体力 %d　训练度 %d" % [u.stamina, u.training], 365, 105, 188)
				if u.kind in RtsUnit.ELITES:
					_text("可回普通兵营休整，精锐不能解职", 262, 135, 248)
				else:
					var promoted: String = game.barracks.PROMOTIONS[u.kind]
					_text("精锐兵营可升%s（%d 金）" % [game.config.units[promoted].label,
							game.barracks.UPGRADE_GOLD[promoted]], 306, 45, 230)
					_text("右键己方兵营可回营休整或解职", 262, 135, 248)
		return
	var lead := u.kind == "general" and _people.any(func(member): return member.commander == u)
	for i in _people.size():
		var member := _people[i]
		var slot := i - 1 if lead else i
		var x := 170 + (slot % 7) * 51
		var y := (76 if lead else 29) + floori(slot / 7.0) * 48
		if lead and i == 0:
			x = 170
			y = 27
			_text(member.data.label, 218, 41, 165)
			_stat("gold", "1", 218, 48)
		if y < 119:
			_card(ROLES.get(member.kind, "portrait"), x, y, member.health / float(member.data.hp))


func _building(b: RtsStructure) -> void:
	var plot: Dictionary = controller.selected_plot
	if not plot.is_empty() and plot in b.plots:
		var grain: bool = plot.job == "grain"
		_heading("田地" if grain else "猪圈")
		draw_texture_rect(art("crop_portrait" if grain else "pen_portrait"), Rect2(178, 27, 70, 110), false)
		_stat("field" if grain else "pig", "%d/%d" % [plot.remaining, plot.capacity], 260, 40)
		return
	_heading(BUILDING_NAMES.get(b.kind, b.data.label))
	if not b.is_complete():
		_portrait("sky", b.progress * b.data.hp, b.data.hp)
		_text("建筑物正在修建中。", 259, 42, 260)
		return
	if b.kind != "arch":
		_portrait(b.kind, b.health, b.data.hp)
	match b.kind:
		"arsenal":
			if b.side != 0 or not game.config.units.has("ballista"):
				return
			var stats: Dictionary = game.config.units.ballista
			_text("弩车  %d/%d" % [b.queue.size(), Arsenal.CAPACITY], 260, 39, 108)
			var status := "每辆 %s 秒" % stats.seconds
			if not b.queue.is_empty():
				var remaining: float = b.queue[0].remaining
				status = "等待出口腾空" if remaining <= 0 else "%d%%   剩余 %d 秒" % [
						floori(Arsenal.progress(b) * 100), ceili(remaining)]
			_text(status, 368, 39, 150)
			_stat("gold", str(int(stats.cost.get("gold", 0))), 260, 45)
			_stat("wood", str(int(stats.cost.get("wood", 0))), 330, 45)
			_stat("iron", str(int(stats.cost.get("iron", 0))), 400, 45)
			if b.queue.is_empty():
				_text("点击右侧弩车图标开始制造", 260, 96, 244)
				_text("右键地面可设置出厂集结点", 260, 123, 244)
			for i in b.queue.size():
				draw_rect(Rect2(_queue[i].position + Vector2(3, 3), _queue[i].size), Color.BLACK)
		"arch":
			draw_texture_rect(art("arch"), Rect2(178, 27, 70, 110), false)
			_stat("house", "%d/%d" % [game.worker_count(), game.population_limit()], 260, 26)
			for i in b.queue.size():
				draw_rect(Rect2(_queue[i].position + Vector2(3, 3), _queue[i].size), Color.BLACK)
		"house", "house_alt":
			_stat("residents", "%d/%d" % [game.population_limit() - game.worker_count(), game.population_limit()], 260, 28)
			_stat("house", "%d/%d" % [game.worker_count(), game.population_limit()], 260, 60)
		"office":
			_stat("residents", str(game.morale), 260, 28)
			_stat("guard", str(game.public_order), 350, 28)
			_stat("gold", "%d%%" % [int(_tax.value) if _tax.visible else game.tax_rate], 442, 28)
		"village":
			if b.side == 0:
				# res00 08384 and 08371 are the village's 20-pixel stat icons.
				_stat("village_rate", str(int(_tax.value) if _tax.visible else b.tax_rate), 260, 28, 20)
				_stat("village_residents", str(b.villagers), 260, 66, 20)
			else:
				_text("无相关信息。", 260, 42, 190)
		"warehouse":
			for i in game.STORES.size():
				var key: String = game.STORES[i]
				_stat(MATERIAL.get(key, key), str(game.stocks[b.map_index].count(key)), 260, 25 + 21 * i)
		"farm", "workshop":
			# A new construction order may release a worker between refresh and draw.
			_jobs.assign(b.reserved_jobs.keys())
			if _jobs.is_empty():
				_text("选中民夫，右键%s进驻" % b.data.label, 260, 53, 235)
				_text("最多五人，点击头像分配工作", 260, 80, 235)
				return
			for i in _jobs.size():
				var worker := _jobs[i]
				var x := 260 + 46 * i
				var job: String = pending_jobs.get(worker, b.reserved_jobs[worker])
				var chosen: bool = controller._farm_panel.selected == worker if b.kind == "farm" else workshop_member == worker
				var pending := pending_jobs.has(worker)
				_card(JOBS["" if worker.resting and not pending else job], x, 27, -1.0, chosen)
				var status: String = JOB_LABELS[job] if pending else worker.farm_status()
				if pending or status.begins_with("缺") or status == "休工":
					_text(status, x - 2, 145, 44, true, Color("#a42413") if pending or status.begins_with("缺") else INK)
				for row in 3:
					if i == 0:
						draw_texture_rect(art(["gold", "wood", "labor"][row]), Rect2(250, 74 + row * 20, 14, 14), false)
					_text(str([worker.labor_level, worker.carry_capacity(), worker.pace()][row]), x + 5, 86 + 20 * row, 35, true)
