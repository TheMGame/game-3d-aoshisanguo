extends Control
## Draw in the 800 x 600 HUD coordinates, keeping the actual selection and orders in the controller.
const Art := preload("res://ui/rts/worker_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const IconBadge := preload("res://ui/rts/icon_badge.gd")
const AcademyPanel := preload("res://ui/rts/academy_panel.gd")
const InnPanel := preload("res://ui/rts/inn_panel.gd")
const Portraits := preload("res://ui/rts/officer_portraits.gd")
const PackHorses := preload("res://scripts/rts/economy/pack_horses.gd")
const BarracksPanel := preload("res://ui/rts/barracks_panel.gd")
const Arsenal := preload("res://scripts/rts/economy/arsenal_production.gd")
const DIR := "res://ui/assets/opening/"
const INK := Color("#651e0f")
const GOLD := Color("#ffdf50")
const ROLES := {"general": "warrior", "spearman": "spear", "archer": "bow", "swordsman": "blade",
		"axeman": "axeman_card", "gold_spearman": "gold_spearman_card", "crossbowman": "crossbowman_card",
		"ballista": "ballista", "horse": "stable/horse"}
# The two 70 x 110 source portraits have transposed filenames.
const PORTRAIT_FILES := {"gate": "market", "market": "gate"}
# Original cards 30030, 30032 and 30033. The existing 30032 texture shows
# a worker making rations, despite the filename wine.png.
const JOBS := {"grain": "grain", "meat": "meat", "food": "wine", "wine": "brewing", "": "resting"}
const JOB_LABELS := {"": "待命", "grain": "种田", "meat": "养猪", "food": "制粮", "wine": "酿酒"}
const MATERIAL := {"grain": "field", "meat": "pig", "food": "rations", "wine": "drink"}
const STOCK_ICONS := {"gold": "resource_gold", "grain": "resource_grain", "meat": "resource_meat",
		"wood": "resource_wood", "iron": "resource_iron", "food": "resource_food", "wine": "resource_wine"}
const STOCK_NAMES := {"gold": "黄金", "grain": "谷物", "meat": "生肉",
		"wood": "木材", "iron": "镔铁", "food": "食物", "wine": "酒水"}
const BUILDING_NAMES := {"office": "州府", "arch": "牌楼", "village": "村庄"}
const RECRUIT_SHADER := preload("res://ui/rts/recruit_card.gdshader")
const ORDER_POOL := "UIOJKLBNMQWERTYDFHZXCV"
const ORDER_KEYS := {
	"巡逻": "P",
	"出城": "L", "返回本城": "B", "停止": "S", "攻击移动": "A", "建造": "Z", "采集": "C",
	"交回": "D", "放弃工作": "X", "撤销末项": "U", "取消施工": "X", "撤出": "X", "移除预览": "X",
	"调整赋税": "T", "种田": "F", "养猪": "P", "休工": "E", "复工": "E", "全部休工": "R", "全部复工": "R",
	"制粮": "M", "酿酒": "W", "结队": "J", "解散": "J", "招募民夫": "R", "招募": "R",
	"集结": "G", "集结点": "G", "模型图鉴": "K", "查看占地": "V", "人口更新": "N",
	"确认赋税（Enter）": "Enter", "取消调整（Esc）": "Esc", "确认分工（Enter）": "Enter", "取消分工（Esc）": "Esc",
	"买入": "B", "卖出": "S", "确定": "Enter", "取消": "Esc",
	"推进一次": "T", "推进到交付": "T", "采集一步": "T", "采集一份": "T",
	"城门开锁": "L", "城门上锁": "L", "离营": "E", "全体离营": "Q", "全体军士离营": "Q",
	"移动码头": "K", "建造码头": "K", "饲养普通马匹": "M", "饲养战马": "W",
	"循环饲养": "C", "停止循环": "C", "拔营": "P", "扎营": "P", "收梯": "L", "架梯": "L",
	"放飞孔明灯": "F", "放飞天神鸢": "F", "离开": "L", "全部离开": "Q", "下船": "L", "全部下船": "Q", "下马": "M",
}
const ORDER_LABELS := {
	"出城": "出城", "返回本城": "返城", "停止": "停止", "攻击移动": "攻击", "建造": "建造", "采集": "采集",
	"交回": "交回", "放弃工作": "放弃", "撤销末项": "撤销", "取消施工": "取消", "撤出": "撤出", "移除预览": "移除",
	"调整赋税": "赋税", "种田": "种田", "养猪": "养猪", "休工": "休工", "复工": "复工",
	"全部休工": "全休", "全部复工": "全复", "制粮": "制粮", "酿酒": "酿酒",
	"结队": "结队", "解散": "解散", "招募民夫": "招募", "招募": "招募", "集结": "集结", "集结点": "集结",
	"模型图鉴": "图鉴", "查看占地": "占地", "人口更新": "人口",
	"确认赋税（Enter）": "确认", "取消调整（Esc）": "取消", "确认分工（Enter）": "确认", "取消分工（Esc）": "取消",
	"买入": "买入", "卖出": "卖出", "确定": "确定", "取消": "取消",
	"推进一次": "推进", "推进到交付": "交付", "采集一步": "一步", "采集一份": "一份",
	"城门开锁": "开锁", "城门上锁": "上锁", "离营": "离营", "全体离营": "全离", "全体军士离营": "全离",
	"移动码头": "移码头", "建造码头": "建码头", "饲养普通马匹": "马匹", "饲养战马": "战马",
	"循环饲养": "循环", "停止循环": "停环", "拔营": "拔营", "扎营": "扎营", "收梯": "收梯", "架梯": "架梯",
	"放飞孔明灯": "孔明灯", "放飞天神鸢": "天神鸢", "离开": "离开", "全部离开": "全离",
	"制造三弓床弩": "床弩",
	"下船": "下船", "全部下船": "全下", "下马": "下马",
}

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
var temple := preload("res://ui/rts/temple_panel.gd").new()
var market := preload("res://ui/rts/market_panel.gd").new()
var academy: AcademyPanel
var inn: InnPanel
var barracks: BarracksPanel
var _grid: Control
var combat_card := preload("res://ui/rts/combat_card.gd").new()
var _stock: Control
var stock_open := false
var _drawer: Texture2D
var _skin := "red"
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
	_skin = skin
	_drawer = art(skin + "_row")
	if game.config.has("skirmish"):
		for key: String in game.STORES:
			art(MATERIAL.get(key, key))
			art(STOCK_ICONS.get(key, MATERIAL.get(key, key)))
		for id in ["farm", "labor", "stat_level", "stat_sack", "stat_speed", JOBS[""], JOBS.grain, JOBS.meat]:
			art(id)
	# Only the individual cards intercept clicks. Blank parchment stays with the bar.
	add_child(_grid)
	_grid.gui_input.connect(_click)
	_grid.position = Vector2(166, 24)
	_grid.size = Vector2(350, 130)
	_grid.mouse_filter = MOUSE_FILTER_STOP
	_grid.add_child(combat_card)
	combat_card.setup(self)
	add_child(market)
	market.configure(ui)
	academy = AcademyPanel.new()
	add_child(academy)
	academy.configure(game, hud)
	add_child(temple)
	temple.configure(game)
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
	if combat_card.visible:
		_grid.size.x = hud.commands.position.x - _grid.position.x - 16
	academy.layout(hud.commands.position)
	temple.layout(hud.commands.position)
	inn.layout(hud.commands.position.x)
	barracks.layout(hud.commands.position.x)
	_stock.position = Vector2(hud.size.x - 80, 20)
	_notices.position = Vector2(10, hud.size.y - 210)
	if _orders.get_parent() == hud.bar:
		_orders.position = hud.commands.position


func style_orders() -> void:
	var arch := _selected != null and _selected.kind == "arch"
	_orders.layout_direction = LAYOUT_DIRECTION_RTL if arch else LAYOUT_DIRECTION_INHERITED
	# Keep the command's own icon. Several distinct actions share a short caption.
	var used := {}
	for button: Button in _orders.get_children():
		var key := str(button.get_meta("caption", ""))
		if key.is_empty():
			key = button.text if not button.text.is_empty() else button.tooltip_text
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
		var hotkey := _order_hotkey(key)
		if used.has(hotkey):
			for letter in ORDER_POOL:
				if not used.has(letter):
					hotkey = letter
					break
		used[hotkey] = true
		IconBadge.decorate(button, hotkey, _order_label(key))
	_orders.reset_size()
	_orders.position = hud.commands.position


func _order_hotkey(caption: String) -> String:
	if caption == "巡逻" and controller._keys.find_key(KEY_P) != null:
		return ""
	if ORDER_KEYS.has(caption):
		return str(ORDER_KEYS[caption])
	if caption.begins_with("生产"):
		return "P"
	if caption.begins_with("制造"):
		return "M"
	return "U"


func _order_label(caption: String) -> String:
	if ORDER_LABELS.has(caption):
		return str(ORDER_LABELS[caption])
	if caption.begins_with("生产") or caption.begins_with("制造"):
		var rest := caption.substr(2)
		return rest if rest.length() <= 3 else rest.substr(rest.length() - 3)
	return caption.substr(0, mini(3, caption.length()))


func art(id: String) -> Texture2D:
	if not _art.has(id):
		var path := DIR + str(PORTRAIT_FILES.get(id, id)) + ".png"
		if id == "ballista":
			path = "res://ui/assets/arsenal/ballista.png"
		elif id == "guard":
			path = "res://ui/assets/skirmish/guard.png"
		elif id.begins_with("inn/") or id.begins_with("stable/") or id.begins_with("shipyard/") or id.begins_with("arsenal/"):
			path = "res://ui/assets/%s.png" % id
		_art[id] = load(path) if ResourceLoader.exists(path) else Art.texture(id)
	return _art[id]


func _draw_stock() -> void:
	if not is_instance_valid(game) or not stock_open or not game.owns_city(game.active_map):
		return
	for i in game.STORES.size():
		var key: String = game.STORES[i]
		var y: int = 22 * i
		_stock.draw_texture_rect(_drawer, Rect2(0, y, 80, 22), false)
		_stock.draw_texture_rect(art(STOCK_ICONS.get(key, MATERIAL.get(key, key))), Rect2(2, y + 2, 18, 18), false)
		var name := str(STOCK_NAMES.get(key, key))
		var count := str(game.stocks[game.local_city()].count(key))
		if _skin == "red":
			# Dark lacquer row: gold numerals with a hard drop shadow.
			_stock.draw_string(get_theme_default_font(), Vector2(22, y + 15), name, HORIZONTAL_ALIGNMENT_LEFT, 24, 10, Color("#f1dfb6"))
			_stock.draw_string(get_theme_default_font(), Vector2(24, y + 17), count, HORIZONTAL_ALIGNMENT_RIGHT, 54, 12, Color.BLACK)
			_stock.draw_string(get_theme_default_font(), Vector2(23, y + 16), count, HORIZONTAL_ALIGNMENT_RIGHT, 54, 12, GOLD)
		else:
			# Light silver/jade rows: deep ink numerals with a cream emboss for contrast.
			_stock.draw_string(Look.body_font(0.3), Vector2(22, y + 15), name, HORIZONTAL_ALIGNMENT_LEFT, 24, 10, Color("#3a1307"))
			_stock.draw_string(Look.body_font(0.3), Vector2(24, y + 17), count, HORIZONTAL_ALIGNMENT_RIGHT, 54, 12, Color(1.0, 0.95, 0.82, 0.6))
			_stock.draw_string(Look.body_font(0.3), Vector2(23, y + 16), count, HORIZONTAL_ALIGNMENT_RIGHT, 54, 12, Color("#3a1307"))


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
	_stock.visible = enabled and stock_open and game.owns_city(game.active_map)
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
	market.sync(building if operational and building.kind == "market" else null)
	temple.sync(building if operational and building.kind == "temple" else null)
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
	var breeding := operational and site.kind in ["stable", "shipyard"]
	for i in _queue.size():
		var card := _queue[i]
		card.visible = (recruiting or manufacturing or breeding) and i < site.queue.size()
		if not card.visible:
			continue
		if breeding:
			var job := site.queue[i]
			if site.kind == "shipyard":
				card.texture = art("shipyard/" + job.kind)
				card.tooltip_text = "点击撤销%s，已扣费用全退" % game.config.units[job.kind].label
			else:
				card.texture = art("stable/warhorse" if job.war else "stable/horse")
				card.tooltip_text = "点击撤销%s，已扣费用全退" % ("战马" if job.war else "普通马")
			card.material.set_shader_parameter("looping", site.repeat_recruit)
			card.material.set_shader_parameter("progress", float(job.work) / RtsMatch.Stable.WORK)
			continue
		card.texture = art("arsenal/" + site.queue[i].kind if manufacturing else "portrait")
		card.tooltip_text = "点击撤销%s，已扣费用全退" % game.config.units[site.queue[i].kind].label if manufacturing else "左键撤销末项并停止循环，右键取消全部招募。"
		card.material.set_shader_parameter("looping", recruiting and site.repeat_recruit)
		if i > 0:
			card.material.set_shader_parameter("progress", 0.0)
		else:
			var progress := Arsenal.progress(site) if manufacturing else float(site.queue[0].progress) / 250.0
			card.material.set_shader_parameter("progress", progress)
	_grid.visible = not market.visible and not controller._build_menu and not temple.visible and not academy.visible and not inn.visible and not barracks.visible
	var combatant: bool = units.size() == 1 and (units[0].kind == "general" or units[0].kind in RtsUnit.SOLDIERS) \
			and units[0].summon_id < 0 and site == null and not hud.transport.visible and _grid.visible
	combat_card.sync(units[0] if combatant else null)
	if combatant:
		_grid.size.x = hud.commands.position.x - _grid.position.x - 16
	else:
		_grid.size.x = hud.commands.position.x - _grid.position.x - 9 if controller.prop_id == controller.GATE_ID else 350
	_jobs.clear()
	if not controller.selected_plot.is_empty() and (site == null or controller.selected_plot not in site.plots):
		controller.selected_plot = {}
	if not controller.selected_plot.is_empty():
		pending_jobs.clear()
	elif site != null and site.kind in ["farm", "workshop", "stable", "shipyard", "arsenal"]:
		_jobs.assign(site.reserved_jobs.keys())
		for worker: RtsUnit in pending_jobs.keys():
			if worker not in _jobs:
				pending_jobs.erase(worker)
	_grid.tooltip_text = "左键换工，勾选确认。右键撤出并丢弃货物。\nShift＋左键休工或复工，Ctrl＋左键应用到全体。" if not _jobs.is_empty() else ""
	if breeding or manufacturing:
		_grid.tooltip_text = "右键头像让民夫离岗"
	if units.size() == 1 and units[0].is_ship():
		_grid.tooltip_text = "靠岸后点击乘员头像下船"
	elif units.size() == 1 and (units[0].kind == "general" or units[0].kind in RtsUnit.SOLDIERS):
		var member: RtsUnit = units[0]
		var lines := PackedStringArray()
		if not member.unlocked_skills.is_empty():
			lines.append("已解锁　" + _skill_names(member))
			lines.append("点击武将技可查看效果、施放或分配技能点。")
		if member.lacks_rations:
			lines.append("缺粮，士气下降")
		for effect: Dictionary in member.magic.effects.values():
			var timer := "剩余 %d 步" % effect.left if effect.left >= 0 else "长期"
			if effect.id == 38:
				timer += "，可抵挡 %d" % effect.absorb
			lines.append("%s %d 级　%s" % [RtsUnit.Skills.label(effect.id), effect.rank + 1, timer])
		_grid.tooltip_text = "\n".join(lines)
	if workshop_member not in _jobs:
		workshop_member = _jobs[0] if not _jobs.is_empty() else null
	_people.assign(units)
	if _people.size() > 1 and _people.any(func(u): return u.kind == "general"):
		_people.sort_custom(func(a, b): return a.kind == "general" and b.kind != "general")
	queue_redraw()


func order_vehicle(site: RtsStructure, kind: String) -> void:
	if controller.selected_building != site:
		return
	if not Arsenal.enqueue(game, site, kind):
		controller.sounds.reject()
		return
	controller._refresh_text()


func cancel_vehicle(site: RtsStructure, index := -1) -> void:
	if controller.selected_building == site and Arsenal.cancel(game, site, index):
		controller._refresh_text()


func _cancel_recruit(event: InputEvent, index: int) -> void:
	if not event is InputEventMouseButton or not event.pressed or not is_instance_valid(_selected):
		return
	if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if _selected.kind == "shipyard":
			game.navy.cancel(_selected, index)
		elif _selected.kind == "stable":
			RtsMatch.Stable.cancel(game, _selected, index)
		elif _selected.kind == "arsenal":
			cancel_vehicle(_selected, index)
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
		if _people.size() == 1 and _people[0].is_ship():
			if event.button_index == MOUSE_BUTTON_LEFT:
				game.navy.unload(_people[0], i)
			return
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
			elif _selected.kind in ["stable", "shipyard", "arsenal"]:
				return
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


const STAT_ALIAS := {"field": "grain", "pig": "meat"}


func _stat(icon: String, value: String, x: int, y: int, edge := 16) -> void:
	# Small stat glyphs and the larger illustrated resource cards use different sprites.
	icon = "stat_" + str(STAT_ALIAS.get(icon, icon))
	draw_texture_rect(art(icon), Rect2(x, y, edge, edge), false)
	_text(value, x + edge + 3, y + edge * 0.5 + 5)


func _heading(value: String) -> void:
	var span := size.x - 384
	# Gilded title on parchment: a dark outline keeps the gold strokes crisp
	# against the textured paper instead of letting them bleed into it.
	draw_string_outline(get_theme_default_font(), Vector2(150, 19), value, HORIZONTAL_ALIGNMENT_CENTER, span, 12, 4, Color("#2a1108"))
	draw_string(get_theme_default_font(), Vector2(150, 19), value, HORIZONTAL_ALIGNMENT_CENTER, span, 12, GOLD)


func _portrait(id: String, hp: float, maximum: float, background := "", face: Texture2D = null) -> void:
	var box := Rect2(178, 27, 70, 110)
	if not background.is_empty():
		draw_texture_rect(art(background), box, false)
	if id == "ballista" or id.begins_with("stable/") or id.begins_with("shipyard/") or id.begins_with("arsenal/"):
		box = Rect2(178, 47, 70, 70)
	draw_texture_rect(face if face != null else art(id), box, false)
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
	if id.begins_with("inn/"):
		var portrait := art(id)
		var width := portrait.get_width()
		draw_texture_rect(art("dusk"), box, false)
		draw_texture_rect_region(portrait, box, Rect2(0, 0, width, width))
	else:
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
	if hud.transport.visible:
		return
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
		if id in ["MODEL-141", "MODEL-142", "MODEL-143", "MODEL-144"]:
			var repaired: bool = id != "MODEL-144" and controller.selected_statue_repaired()
			var card := "buddha_broken"
			var title := "残缺的佛像"
			if id == "MODEL-144":
				card = "buddha_head"
				title = "佛头"
			elif repaired:
				card = "buddha"
				title = "佛像"
			_heading(title)
			draw_texture_rect(art(card), Rect2(178, 27, 70, 110), false)
			if repaired:
				_text("佛像已修复，剩余 %d 天。" % controller.source.statues.days_left[controller._statue_key], 260, 55, 264)
				return
			_text("选中民夫，右键拾取佛头，最多携带三个", 260, 55, 280)
			_text("携带佛头时右键残像，修复后获得奖励", 260, 82, 280)
		else:
			_heading(game.config.profiles.get(id, {}).get("label", ""))


func _skill_names(unit: RtsUnit, max_count := 14) -> String:
	var names := PackedStringArray()
	for id in unit.unlocked_skills.slice(0, max_count):
		names.append(RtsUnit.Skills.label(id))
	if names.size() < unit.unlocked_skills.size():
		names.append("等%d项" % unit.unlocked_skills.size())
	return "、".join(names)


func _summoned(u: RtsUnit) -> void:
	var status := game.summons.status(u)
	if status.is_empty():
		return
	_portrait(u.kind, u.health, u.data.hp, "dusk", Portraits.for_unit(u))
	draw_arc(Vector2(213, 36), 15, 0, TAU, 24, status.color, 2.0, true)
	var role := "幽魂" if u.summon_id == 4 else "%d 级%s" % [status.level, "武将" if status.hero else "军士"]
	_text(role, 262, 42, 98)
	_text("剩余 %d 秒" % status.seconds, 372, 42, 120)
	_stat("health", "%d/%d" % [u.health, u.data.hp], 262, 57)
	_stat("speed", str(u.travel_speed()), 372, 57)
	if u.summon_id == 35:
		_text("兵偶可移动，无法攻击", 262, 98, 240)
	else:
		_stat("attack", "%d–%d" % [u.data.get("min_damage", u.data.damage), u.data.get("max_damage", u.data.damage)], 262, 85)
		_stat("range", str(u.data.range), 372, 85)
	_text("临时部队，时间结束后消失", 262, 132, 245)


func _units() -> void:
	var u := _people[0]
	if _people.size() == 1:
		if combat_card.visible:
			var nameplate := str(u.data.label)
			if u.kind == "general" and u.military_title >= 0:
				nameplate = combat_card.Titles.label(u.military_title) + "　" + nameplate
			if combat_card.details:
				nameplate += "　详情"
			var span := size.x - 394
			draw_string_outline(Look.body_font(0.3), Vector2(160, 19), nameplate, HORIZONTAL_ALIGNMENT_CENTER, span, 13, 3, Color("#291809"))
			draw_string(Look.body_font(0.3), Vector2(160, 19), nameplate, HORIZONTAL_ALIGNMENT_CENTER, span, 13, Color("#fff5df"))
			return
		_heading("战马" if u.warhorse else u.data.label)
		if u.summon_id >= 0:
			_summoned(u)
			return
		if u.is_ship():
			_portrait("shipyard/" + u.kind, u.health, u.data.hp, "sky")
			_text("乘员 %d/%d    %s" % [u.passengers.size(), u.data.berths, u.intent], 260, 39, 270)
			if u.passengers.is_empty():
				_text("靠岸后选中部队，右键登船", 260, 75, 250)
				_text("搭载弓弩兵可从船上射击", 260, 102, 250)
			for i in u.passengers.size():
				var passenger := u.passengers[i]
				_card(ROLES.get(passenger.kind, "portrait"), 260 + (i%8)*31, 51 + floori(i/8.0)*32,
						passenger.health / passenger.data.hp, false, 29)
			return
		if u.kind == "horse":
			_portrait("stable/warhorse" if u.warhorse else "stable/horse", u.health, u.data.hp, "dusk")
			_text("生命 %d/%d" % [u.health, u.data.hp], 262, 43, 200)
			if not u.pack_goods.is_empty():
				_stat(MATERIAL.get(u.pack_goods, u.pack_goods), "%s %d" % [STOCK_NAMES[u.pack_goods], PackHorses.LOAD], 262, 59)
				_text("跟随民夫回牌楼" if u.pack_leader != null else "派民夫右键牵马交回物资", 262, 106, 249)
				return
			_text("选中军士或武将，右键马匹上马", 262, 77, 249)
			_text("民夫可牵马增加运量", 262, 106, 249)
			return
		if u.kind in RtsUnit.UTILITY:
			_portrait("arsenal/" + u.kind, u.health, u.data.hp, "dusk")
			_text(u.data.label, 262, 43, 240)
			match u.kind:
				"supply_cart":
					_text("粮 %d/%d 酒 %d/%d" % [u.cargo_food, u.supply_limit(), u.cargo_wine, u.supply_limit()], 262, 133, 246)
					_text("驻军 %d/%d" % [u.passengers.size(), RtsMatch.Siege.CAMP_SEATS], 371, 103, 135)
				"kite_cart": _text("步兵右键登车  %d/2" % u.passengers.size(), 262, 133, 246)
				"ladder": _text("敌墙外架梯，步兵右键登城", 262, 133, 246)
				"lantern_cart": _text("放飞孔明灯侦察目标", 262, 133, 246)
			_text("生命 %d/%d" % [u.health, u.data.hp], 262, 73, 240)
			_text(u.intent if not u.intent.is_empty() else "待命", 262, 103, 106 if u.kind == "supply_cart" else 240)
			return
		var card := u.kind
		if u.kind in RtsUnit.ARTILLERY:
			card = "arsenal/" + u.kind
		_portrait(card, u.health, u.data.hp, "sky" if u.kind == "worker" else "dusk", Portraits.for_unit(u))
		if u.mount != null and u.kind != "general":
			_text("%s  %d/%d" % ["战马" if u.mount.warhorse else "普通马", u.mount.health, u.mount.data.hp], 262, 135, 235)
		if u.kind in RtsUnit.ARTILLERY:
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
			_stat("level", str(u.labor_level), 307, 29)
			if u.has_meta("plague_city") or u.has_meta("riot_city"):
				var status := "感染瘟疫" if u.has_meta("plague_city") else ""
				if u.has_meta("riot_city"):
					status += "  参与暴乱"
				_text(status, 260, 61, 220)
			var hauling := not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.HAUL
			_stat("sack", str(100 if hauling and u.mount != null else u.carry_capacity()), 367, 29)
			if controller.source.statues.count(u) > 0:
				_text("佛头 %d/3" % controller.source.statues.count(u), 260, 80, 108)
			elif not u.pack_horses.is_empty():
				var loads := {}
				for horse in u.pack_horses:
					if not horse.pack_goods.is_empty():
						loads[horse.pack_goods] = loads.get(horse.pack_goods, 0) + PackHorses.LOAD
				var column := 0
				for material: String in loads:
					_stat(MATERIAL.get(material, material), str(loads[material]), 260 + 48 * column, 77)
					column += 1
				var action := u.intent if not u.intent.is_empty() else "随行"
				_text("牵马 %d 匹　%s" % [u.pack_horses.size(), action], 260, 118, 235)
			if u.stone_pose != null and u.stone_pose.rising > 0.0:
				_text("抱起佛头", 260, 118, 235)
			elif not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.STATUE:
				_text(u.intent, 260, 118, 235)
			if hauling:
				var service := "持续运输" if u.orders[0].option == "repeat" else "运输"
				_text("%s　%s" % [service, u.intent], 260, 118, 235)
			_stat("speed", str(u.pace()), 434, 29)
			if u.cargo_material > 0:
				_stat(MATERIAL.get(u.material_kind, u.material_kind), str(u.cargo_material), 260, 80)
			if u.training > 0:
				_text("保留训练度 %d" % u.training, 365, 94, 145)
		else:
			_stat("level", str(u.combat_level), 262, 26)
			_stat("attack", "%d–%d" % [u.data.get("min_damage", u.data.damage), u.data.get("max_damage", u.data.damage)], 262, 62)
			_stat("health", "%d/%d" % [u.health, u.data.hp], 262, 81)
			_stat("speed", str(u.travel_speed()), 365, 62)
			_stat("range", str(u.data.range), 449, 62)
			var status := "士气 %d" % u.combat_condition
			if u.magic.locked():
				status += " 冰封" if u.magic.effects.has(40) else " 受困"
			elif u.lacks_rations:
				status += " 缺粮"
			_text(status, 425, 112, 94)
		return
	var lead := u.kind == "general" and _people.any(func(member): return member.commander == u)
	var compact := _people.size() > (8 if lead else 14)
	var columns := (11 if lead else 9) if compact else 7
	var edge := (28 if lead else 34) if compact else 40
	var spacing := (31 if lead else 38) if compact else 51
	var row_height := 38 if compact else 48
	for i in _people.size():
		var member := _people[i]
		var slot := i - 1 if lead else i
		var x := 170 + (slot % columns) * spacing
		var y := (76 if lead else 29) + floori(float(slot) / columns) * row_height
		if lead and i == 0:
			x = 170
			y = 27
			var rank := preload("res://scripts/rts/units/general_titles.gd").label(member.military_title)
			_text("%s　%s" % [member.data.label, rank], 218, 41, 286)
			_stat("level", str(member.combat_level), 218, 48)
			var followers := _people.filter(func(troop): return troop.commander == member).size()
			_text("随队 %d　忠诚 %d" % [followers, member.data.get("loyalty", 100)], 277, 61, 184)
		if y + edge <= 154:
			var badge: String = ROLES.get(member.kind, "portrait")
			if member.kind in Arsenal.TYPES:
				badge = "arsenal/" + member.kind
			elif member.kind == "general" and member.data.has("model"):
				badge = "inn/" + str(member.data.model)
			_card(badge, x, y, member.health / float(member.data.hp), false, 40 if lead and i == 0 else edge)
			if member.kind == "general" or member.kind in RtsUnit.SOLDIERS:
				draw_rect(Rect2(x, y, 14, 15), Color("#311a0c"))
				_text(str(member.combat_level), x, y + 12, 14, true, GOLD)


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
		"market":
			return
		"stable", "shipyard", "arsenal":
			_jobs.assign(b.reserved_jobs.keys())
			for i in _jobs.size():
				var worker := _jobs[i]
				_card(hud._portrait(worker), 260 + i * 45, 26, worker.health / worker.data.hp, worker.indoors, 36)
			if _jobs.is_empty():
				_text("选中民夫右键派工，最多五人", 260, 45, 243)
			if b.kind == "shipyard" and b.dock_cell == game.navy.NONE:
				_text("派工后点击码头，选择城外岸边", 260, 94, 260)
			elif b.queue.is_empty():
				_text({"arsenal": "点击右侧器械图标开始制造", "shipyard": "点击右侧船型开始造船", "stable": "点击右侧马匹图标开始饲养"}[b.kind], 260, 94, 249)
			else:
				var head := b.queue[0]
				var status := "%d%%" % (100 * Arsenal.progress(b) if b.kind == "arsenal" else head.work / 100.0)
				if not _jobs.any(func(u): return u.indoors):
					status = "等待民夫"
				elif b.kind == "shipyard" and game.navy.berth_blocked(b):
					status = "泊位被占"
					_text("驶离码头后继续造船", 495, 86, 150)
				elif not head.get("paid", true):
					status = "等待扣费"
				elif head.get("work", 0) == RtsMatch.Stable.WORK or head.get("remaining", 1) == 0:
					status = "等待空地"
				_text("%d/10  %s" % [b.queue.size(), status], 495, 48, 115)
		"arch":
			draw_texture_rect(art("arch"), Rect2(178, 27, 70, 110), false)
			_stat("house", "%d/%d" % [game.worker_count(0, b.map_index), game.population_limit(0, b.map_index)], 260, 26)
			for i in b.queue.size():
				draw_rect(Rect2(_queue[i].position + Vector2(3, 3), _queue[i].size), Color.BLACK)
		"house", "house_alt":
			var capacity: int = game.population_limit(0, b.map_index)
			var used: int = game.worker_count(0, b.map_index)
			_stat("residents", "%d/%d" % [maxi(capacity - used, 0), capacity], 260, 28)
			_stat("house", "%d/%d" % [used, capacity], 260, 60)
		"office":
			_stat("city_morale", str(game.city_morale(b.map_index)), 260, 28)
			_stat("guard", str(game.public_order if b == game.home else b.local_order), 350, 28)
			_stat("village_rate", "%d%%" % [int(_tax.value) if _tax.visible else (game.tax_rate if b == game.home else b.tax_rate)], 442, 28)
		"village":
			if b.side == 0:
				# res00 08384 and 08371 are the village's 20-pixel stat icons.
				_stat("village_rate", str(int(_tax.value) if _tax.visible else b.tax_rate), 260, 28, 20)
				_stat("village_residents", str(b.villagers), 260, 66, 20)
			else:
				_text("无相关信息。", 260, 42, 190)
		"warehouse":
			_text("选民夫右键仓库运载", 365, 45, 145)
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
						draw_texture_rect(art(["stat_level", "stat_sack", "stat_speed"][row]), Rect2(250, 74 + row * 20, 14, 14), false)
					_text(str([worker.labor_level, worker.carry_capacity(), worker.pace()][row]), x + 5, 86 + 20 * row, 35, true)
