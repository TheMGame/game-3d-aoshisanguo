extends Control
const Portraits := preload("res://ui/rts/officer_portraits.gd")

const Temple := preload("res://scripts/rts/economy/temple.gd")
const Art := preload("res://ui/rts/worker_art.gd")
const DIR := "res://ui/assets/temple/"
const INK := Color("#60230f")
enum { MAIN, FOLK, STATE, REVIVAL, REMOVE }

var game: RtsMatch
var temple: Temple
var site: RtsStructure
var page := MAIN
var selected := 0
var person := -1
var commands: Array[Button] = []
var cards: Array[Button] = []
var roster := ItemList.new()
var attributes: Array[TextureRect] = []
const FIELDS := ["level", "experience", "intelligence", "strength", "leadership", "loyalty", "gold", "incense"]
var names: Array = []
var confirm: Button
var back: Button
var stop: Button
var demolish: Button
var hint := preload("res://ui/rts/academy_hint.gd").new()


func configure(match_game: RtsMatch) -> void:
	game = match_game
	temple = game.temples
	position = Vector2(260, 25)
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	add_child(hint)
	hint.z_index = 2
	for i in 3:
		var key: String = ["folk", "state", "revive"][i]
		var btn := Art.icon_button(self, key, load(DIR + key + ".png"), Vector2.ZERO,
				Vector2(35, 35), open.bind(i + 1), "", true)
		commands.append(btn)
		hint.watch(btn, ["民间祭祀", "国家祭祀", "复活"][i])
	confirm = Art.icon_button(self, "confirm", preload("res://ui/assets/academy/confirm.png"),
			Vector2.ZERO, Vector2(35, 35), _confirm, "", true)
	back = Art.button(self, "back", Vector2.ZERO, Vector2(35, 35), open.bind(MAIN), "", true)
	stop = Art.button(self, "stop", Vector2.ZERO, Vector2(35, 35), _stop, "", true)
	demolish = Art.icon_button(self, "demolish", preload("res://ui/assets/academy/demolish.png"),
			Vector2.ZERO, Vector2(20, 20), open.bind(REMOVE), "")
	hint.watch(confirm, "确定")
	hint.watch(back, "取消")
	hint.watch(stop, "停止")
	hint.watch(demolish, "拆除")
	for i in Temple.RITES.size():
		var slot := i % 6
		var key := "rite_%d" % i
		var btn := Art.icon_button(self, key, load(DIR + key + ".png"),
				Vector2(slot % 5 * 45, 46 + (45 if slot == 5 else 0)), Vector2(40, 40), _choose.bind(i), "")
		hint.watch(btn, Temple.RITES[i][0], Temple.cost(i))
		cards.append(btn)
	add_child(roster)
	roster.size = Vector2(107, 124)
	roster.fixed_icon_size = Vector2i(14, 22)
	roster.add_theme_font_size_override("font_size", 13)
	roster.item_selected.connect(_select_person)
	var paper := StyleBoxTexture.new()
	paper.texture = preload("res://ui/assets/temple/roster.png")
	roster.add_theme_stylebox_override("panel", paper)
	roster.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	roster.add_theme_color_override("font_color", INK)
	roster.add_theme_color_override("font_selected_color", Color("#ffedbc"))
	var highlight := StyleBoxFlat.new()
	highlight.bg_color = Color("#863718")
	roster.add_theme_stylebox_override("selected", highlight)
	roster.add_theme_stylebox_override("selected_focus", highlight)
	for i in FIELDS.size():
		var icon := TextureRect.new()
		var path: String = DIR + FIELDS[i] + ".png"
		icon.texture = preload("res://ui/assets/academy/cost_gold.png") if i == 6 else load(path)
		icon.tooltip_text = ["等级", "经验", "智力", "武力", "统帅力", "忠诚度", "金钱", "香火数"][i]
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size = Vector2(20, 20)
		attributes.append(icon)
		add_child(icon)


func layout(at: Vector2) -> void:
	var anchor := at - position + Vector2(1, 0)
	size = Vector2(anchor.x - 10, 133)
	for i in attributes.size():
		var x := 133 if size.x >= 320 else 117
		attributes[i].position = Vector2(x + 60 * (i % 3), [3, 33, 83][floori(i / 3.0)])
	for i in commands.size():
		commands[i].position = anchor + Vector2(39 * (i % 2), 39 if i == 2 else 0)
	confirm.position = anchor
	back.position = anchor + Vector2(39, 0)
	stop.position = anchor
	demolish.position = Vector2(anchor.x - 36, 103)


func open(next: int) -> void:
	hint.clear()
	page = next
	selected = 6 if page == STATE else 0
	person = -1
	roster.deselect_all()
	sync(site)


func _choose(index: int) -> void:
	selected = index
	sync(site)


func _select_person(index: int) -> void:
	person = names[index]
	sync(site)


func _confirm() -> void:
	if not is_visible_in_tree() or game.paused or game.finished or confirm.disabled:
		return
	if page == REMOVE:
		game.destroy_structure(site)
		sync(null)
	elif page in [FOLK, STATE, REVIVAL]:
		if temple.start(site, Temple.REVIVE if page == REVIVAL else selected, person):
			open(MAIN)


func _stop() -> void:
	if temple.cancel(site):
		open(MAIN)


func sync(building: RtsStructure) -> void:
	if site != building:
		site = building
		page = MAIN
		person = -1
		hint.clear()
	visible = site != null
	if not visible:
		return
	var busy := temple.jobs.has(site)
	var overview := page == MAIN and not busy
	var choices := temple.candidates()
	var appointed := temple.has_officer()
	for i in commands.size():
		var b := commands[i]
		b.visible = overview
		b.disabled = (i == 1 and not appointed) or (i == 2 and choices.is_empty())
		b.material = Art.gray() if b.disabled else null
	demolish.visible = overview
	stop.visible = busy
	back.visible = not busy and page != MAIN
	confirm.visible = back.visible
	roster.visible = page == REVIVAL and not busy
	if roster.visible and names != choices:
		names = choices
		roster.clear()
		person = -1
		for id in names:
			var guest: Dictionary = game.config.generals[id]
			roster.add_item(guest.label, Portraits.texture(id, guest.model))
	for icon in attributes:
		icon.visible = roster.visible and person >= 0
	for i in cards.size():
		cards[i].visible = not busy and page == (FOLK if i < 6 else STATE)
		if cards[i].visible:
			cards[i].material = Art.gray() if not temple.block_reason(site, i).is_empty() else null
	if confirm.visible:
		confirm.disabled = page != REMOVE and not temple.block_reason(site,
				Temple.REVIVE if page == REVIVAL else selected, person).is_empty()
		confirm.material = Art.gray() if confirm.disabled else null
	queue_redraw()


func _line(value: String, x: int, y: int, color := INK) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, size.x - x, 12, color)


func _bar(at: Vector2, fraction: float) -> void:
	draw_rect(Rect2(at, Vector2(120, 10)), Color.BLACK)
	draw_rect(Rect2(at + Vector2.ONE, Vector2(118, 8)), Color("#00046b"))
	draw_rect(Rect2(at + Vector2.ONE, Vector2(floori(118 * fraction), 8)), Color("#087908"))


func _draw() -> void:
	if not is_instance_valid(site):
		return
	var job: Dictionary = temple.jobs.get(site, {})
	if not job.is_empty():
		var revive: bool = job.index == Temple.REVIVE
		draw_texture_rect(preload("res://ui/assets/temple/officer.png") if revive else cards[job.index].icon,
				Rect2(3, 0, 40, 40), false)
		_line("复活 " + str(game.config.generals[job.person].label) if revive else Temple.RITES[job.index][0], 49, 17)
		_bar(Vector2(3, 46), float(job.elapsed) / job.ticks)
		_line("等待出口腾空" if revive and job.elapsed == job.ticks else "香火数 %d" % site.incense, 3, 80)
	elif page == MAIN:
		draw_texture_rect(preload("res://ui/assets/temple/incense.png"), Rect2(3, 3, 20, 20), false)
		_line("香火数  %d / 100" % site.incense, 43, 17)
		_line("国运  %d" % temple.fortune, 163, 17)
		var x := 3
		for index in [7, 8]:
			var left: int = temple.bonuses.get(site.map_index, {}).get(index, 0)
			if left > 0:
				_line("%s  剩余 %d 期" % [Temple.RITES[index][0], left], x, 82)
				x += 120
		if temple.has_officer():
			draw_texture_rect(preload("res://ui/assets/academy/officer.png"), Rect2(3, 33, 20, 20), false)
			_line("祭祀官员  " + str(temple.officer.data.label), 26, 48)
		else:
			_line("进行国家祭祀必须任命祭祀官员！", 3, 48)
		var active := PackedStringArray()
		for key in temple.disasters.get(site.map_index, {}):
			active.append(preload("res://scripts/rts/economy/temple_disasters.gd").NAMES[key])
		if not active.is_empty():
			_line("灾情  " + "、".join(active), 3, 107, Color("#992316"))
	elif page == REMOVE:
		_line("确定拆除寺庙吗？", 3, 30)
	elif page == REVIVAL:
		if person >= 0:
			var stats := temple.revival_stats(person)
			for i in attributes.size():
				var value: int = stats.get(FIELDS[i], 0)
				if i == 6:
					value = temple.revive_price(person)
				elif i == 7:
					value = 50
				var at := attributes[i].position
				_line(str(value), int(at.x) + 23, int(at.y) + 15)
			_line(temple.block_reason(site, Temple.REVIVE, person), 117, 121)
		else:
			_line("请选择阵亡武将" if not names.is_empty() else "暂无阵亡武将", 117, 24)
	else:
		var row: Array = Temple.RITES[selected]
		_line("%s：%s。所需香火数：%d" % [row[0], row[1], row[6]], 0, 13)
		_line("粮食 %d　酒 %d　生肉 %d　香火 %d" % [row[3], row[4], row[5], site.incense], 0, 33)
		for card in cards:
			if card.visible:
				draw_rect(Rect2(card.position + Vector2(3, 3), card.size), Color.BLACK)
		draw_rect(Rect2(cards[selected].position, cards[selected].size).grow(2), Color("#ffda43"), false, 2)
		_line(temple.block_reason(site, selected), 50, 114, Color("#992316"))
