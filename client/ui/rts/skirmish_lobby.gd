extends Control

signal start_requested
signal back_requested

const Maps := preload("res://scripts/rts/map/skirmish_maps.gd")
const Art := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const ROWS := {
	"color": "选择颜色", "ai": "电脑数量", "difficulty": "难度等级", "cities": "城市数量",
	"city": "城市等级", "stock": "资源", "tech": "科技等级", "diplomacy": "外交关系",
	"statues": "佛像", "disasters": "灾祸", "fog": "黑雾",
}
const LEVELS := ["低", "中", "高"]
const DEFAULTS := {
	"map": 0, "portrait": 0, "color": 0, "ai": 1, "difficulty": 1, "cities": 2,
	"city": 0, "stock": 0, "tech": 0, "diplomacy": true, "statues": true, "disasters": true, "fog": true,
}
var options := DEFAULTS.duplicate()
var missions := Maps.missions()
var player := LineEdit.new()
var status: Label
var face: TextureRect
var highlight := ColorRect.new()
var swatch := TextureRect.new()
var values := {}
var buttons := {}
var _terrain_choices: Dictionary[int, bool] = {}


func restore(saved: ConfigFile) -> void:
	player.text = str(saved.get_value("match", "name", "Admin")).left(16)
	for key in DEFAULTS:
		var value: Variant = saved.get_value("match", key, DEFAULTS[key])
		if typeof(value) == typeof(DEFAULTS[key]):
			options[key] = value
	options.map = clampi(options.map, 0, missions.size() - 1)
	options.portrait = clampi(options.portrait, 0, 7)
	options.color = clampi(options.color, 0, Maps.COLORS.size() - 1)
	for key in ["difficulty", "tech", "stock", "city"]:
		options[key] = clampi(options[key], 0, 2)
	_terrain_choices.clear()
	for index in missions.size():
		if Maps.supports_terrain_3d(index):
			var choice: Variant = saved.get_value("terrain_3d", missions[index].field, index == 0)
			if choice is bool:
				_terrain_choices[index] = choice
	_clamp_counts()


func save(settings: ConfigFile) -> void:
	settings.set_value("match", "name", player.text.strip_edges())
	for key in options:
		settings.set_value("match", key, options[key])
	for index in _terrain_choices:
		settings.set_value("terrain_3d", missions[index].field, _terrain_choices[index])


func _ready() -> void:
	Art.picture(self, "board_hd", Rect2(0, 0, 800, 600))
	Art.caption(self, "选择地图", Rect2(110, 30, 160, 24), Look.GOLD_BRIGHT, true, 16).add_theme_font_override(
			"font", Look.heading_font(0.25))
	Art.caption(self, "设置", Rect2(452, 30, 100, 24), Look.GOLD_BRIGHT, false, 16).add_theme_font_override(
			"font", Look.heading_font(0.25))
	Art.caption(self, "地图", Rect2(40, 55, 90, 25), Look.MUTED)
	Art.caption(self, "最大城市数量", Rect2(292, 55, 110, 25), Look.GOLD, true)
	var divider := ColorRect.new()
	divider.color = Color(0.65, 0.51, 0.30, 0.35)
	divider.mouse_filter = MOUSE_FILTER_IGNORE
	Art.place(self, divider, Rect2(40, 452, 356, 1))
	Art.caption(self, "金色「可选 3D」表示此地图支持新版立体地形", Rect2(40, 460, 356, 22), Look.MUTED, false, 12)
	highlight.color = Color("#8a3b1cde")
	highlight.mouse_filter = MOUSE_FILTER_IGNORE
	Art.place(self, highlight, Rect2(34, 86, 368, 17))
	for i in missions.size():
		var row := Art.hit(self, Rect2(34, 84 + 21 * i, 368, 21), select_map.bind(i))
		row.name = missions[i].title
		Art.caption(row, missions[i].title, Rect2(2, 0, 220, 21), Look.INK, false, 13)
		if Maps.supports_terrain_3d(i):
			Art.caption(row, "可选 3D", Rect2(86, 0, 68, 21), Look.GOLD, false, 12)
		Art.caption(row, str(missions[i].cities.size()), Rect2(285, 0, 40, 21), Look.INK, true, 13)
		row.mouse_entered.connect(_hover_row.bind(row, true))
		row.mouse_exited.connect(_hover_row.bind(row, false))
	Art.caption(self, "玩家姓名", Rect2(452, 128, 100, 24), Look.MUTED)
	player.max_length = 16
	player.flat = false
	player.select_all_on_focus = true
	player.caret_blink = true
	player.add_theme_font_size_override("font_size", 13)
	player.add_theme_color_override("font_color", Look.GOLD_BRIGHT)
	player.add_theme_color_override("caret_color", Look.GOLD_BRIGHT)
	for state in ["normal", "focus", "read_only"]:
		var box := Look.flat(Color("#140d0ad9") if state == "normal" else Color("#21150eee"),
				Color("#7d6038") if state == "normal" else Look.GOLD_BRIGHT, 3, 0, 1, 0)
		box.content_margin_left = 8
		box.content_margin_right = 8
		player.add_theme_stylebox_override(state, box)
	player.text_changed.connect(func(_v): _validate())
	player.text_submitted.connect(func(_v): start_requested.emit())
	Art.place(self, player, Rect2(453, 155, 190, 23))
	_terrain_selector()
	face = Art.portrait(self, options.portrait, Rect2(666, 69, 90, 150))
	var prev := Art.hit(self, Rect2(647, 63, 19, 160), cycle.bind("portrait", -1))
	prev.name = "上一位"
	Art.caption(prev, "‹", Rect2(0, 0, 19, 160), Look.GOLD, true, 22)
	var nxt := Art.hit(self, Rect2(756, 63, 19, 160), cycle.bind("portrait", 1))
	nxt.name = "下一位"
	Art.caption(nxt, "›", Rect2(0, 0, 19, 160), Look.GOLD, true, 22)
	Art.hit(self, Rect2(666, 69, 90, 150), cycle.bind("portrait", 1))
	for i in ROWS.size():
		var key: String = ROWS.keys()[i]
		var y := 250 + 23 * i
		Art.caption(self, ROWS[key], Rect2(452, y - 1, 185, 20), Look.INK)
		var button := Art.hit(self, Rect2(670, y, 81, 18), cycle.bind(key, 1))
		button.name = ROWS[key]
		button.gui_input.connect(_reverse.bind(key))
		button.add_theme_stylebox_override("normal", _border(false))
		button.add_theme_stylebox_override("hover", _border(true))
		button.add_theme_stylebox_override("pressed", _border(true))
		buttons[key] = button
		if key == "color":
			swatch.mouse_filter = MOUSE_FILTER_IGNORE
			swatch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			Art.place(button, swatch, Rect2(19, 3, 43, 12))
		else:
			values[key] = Art.caption(button, "", Rect2(0, -1, 81, 20), Look.GOLD_BRIGHT, true, 12)
	Art.link(self, "开始", 602, 518, start_requested.emit)
	Art.link(self, "返回", 702, 518, back_requested.emit)
	status = Art.caption(self, "", Rect2(34, 540, 520, 24), Look.GOLD_BRIGHT, false, 13)
	Art.caption(self, "↑↓ 选择地图 · 回车开始 · 右键反向切换", Rect2(448, 541, 326, 22), Look.MUTED, false, 11)
	refresh()


func _terrain_selector() -> void:
	Art.caption(self, "地形", Rect2(452, 196, 40, 24), Look.MUTED)
	var group := ButtonGroup.new()
	var active := Look.flat(Color("#7c331ae8"), Look.GOLD, 4, 0, 1, 0)
	for i in 2:
		var button := Art.hit(self, Rect2(493 + 78 * i, 196, 72, 24), _select_terrain.bind(i == 1))
		button.text = "原版" if i == 0 else "新版 3D"
		button.name = button.text
		button.toggle_mode = true
		button.button_group = group
		button.add_theme_font_size_override("font_size", 12)
		button.add_theme_color_override("font_color", Look.INK)
		button.add_theme_color_override("font_hover_color", Look.GOLD_BRIGHT)
		button.add_theme_color_override("font_pressed_color", Look.GOLD_BRIGHT)
		button.add_theme_color_override("font_hover_pressed_color", Look.GOLD_BRIGHT)
		button.add_theme_color_override("font_disabled_color", Color("#80735f"))
		button.add_theme_stylebox_override("normal", _border(false))
		button.add_theme_stylebox_override("disabled", _border(false))
		button.add_theme_stylebox_override("hover", _border(true))
		button.add_theme_stylebox_override("pressed", active)
		button.add_theme_stylebox_override("hover_pressed", active)
		buttons["terrain_3d" if i == 1 else "classic"] = button


func uses_terrain_3d() -> bool:
	return Maps.supports_terrain_3d(options.map) and _terrain_choices.get(options.map, options.map == 0)


func _select_terrain(enabled: bool) -> void:
	if Maps.supports_terrain_3d(options.map):
		_terrain_choices[options.map] = enabled


func _border(hover: bool) -> StyleBoxFlat:
	return Look.flat(Color("#3d2115e6") if hover else Color("#1d130ec9"),
			Look.GOLD_BRIGHT if hover else Color("#8d6d3e"), 3, 0, 1, 2 if hover else 0)


func _hover_row(row: Button, on: bool) -> void:
	row.modulate = Color(1.22, 1.18, 1.08) if on else Color.WHITE


func _reverse(event: InputEvent, key: String) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		cycle(key, -1)
		accept_event()


func _capacity() -> int:
	return missions[options.map].cities.size()


func _clamp_counts() -> void:
	options.ai = clampi(options.ai, 1, _capacity() - 1)
	options.cities = clampi(options.cities, options.ai + 1, _capacity())


func select_map(index: int) -> void:
	options.map = wrapi(index, 0, missions.size())
	_clamp_counts()
	refresh()


func cycle(key: String, step: int) -> void:
	match key:
		"color", "portrait":
			options[key] = wrapi(options[key] + step, 0, 8)
		"ai":
			options.ai = wrapi(options.ai + step, 1, _capacity())
			_clamp_counts()
		"cities":
			options.cities = wrapi(options.cities + step, options.ai + 1, _capacity() + 1)
		"difficulty", "city", "stock", "tech":
			options[key] = wrapi(options[key] + step, 0, 3)
		_:
			options[key] = not options[key]
	refresh()


func _validate() -> bool:
	var valid := not player.text.strip_edges().is_empty()
	status.text = "整装待发" if valid else "请输入玩家姓名"
	return valid


func refresh() -> void:
	highlight.position.y = 86 + 21 * options.map
	buttons.terrain_3d.disabled = not Maps.supports_terrain_3d(options.map)
	buttons.terrain_3d.tooltip_text = "此地图仅支持原版地形" if buttons.terrain_3d.disabled else "使用立体地形和动态水面"
	buttons["terrain_3d" if uses_terrain_3d() else "classic"].button_pressed = true
	face.texture = Art.texture("face%d" % options.portrait)
	var color := Color(Maps.COLORS[options.color])
	var stripe := GradientTexture1D.new()
	stripe.gradient = Gradient.new()
	stripe.gradient.offsets = PackedFloat32Array([0, 0.5, 1])
	stripe.gradient.colors = PackedColorArray([color.darkened(0.44), color, color.darkened(0.44)])
	swatch.texture = stripe
	for key in values:
		var value: Variant = options[key]
		match key:
			"ai", "cities": values[key].text = str(value)
			"diplomacy": values[key].text = "可变" if value else "固定"
			"statues", "disasters", "fog": values[key].text = "有" if value else "无"
			_: values[key].text = LEVELS[value]
	_validate()
