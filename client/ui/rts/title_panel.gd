extends ColorRect
## The selected general can receive a higher title, a gold reward, or both.

const Titles := preload("res://scripts/rts/units/general_titles.gd")
const Portraits := preload("res://ui/rts/officer_portraits.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const SHEET := Vector2(604, 428)
var game: RtsMatch
var hero: RtsUnit
var tabs: Array[Button] = []
var choices: Array[Button] = []
var gold := SpinBox.new()
var confirm := Button.new()
var _sheet := Panel.new()
var _portrait := TextureRect.new()
var _current := Label.new()
var _preview := Label.new()
var _balance := Label.new()
var _rank := -1
var _title := -1


static func open(controller: Control, unit: RtsUnit) -> Control:
	var owner_game: RtsMatch = controller.match_game
	if not Titles.eligible(owner_game, unit) or controller.has_node("TitlePanel"):
		return null
	var panel := new()
	panel.name = "TitlePanel"
	panel.game = owner_game
	panel.hero = unit
	controller.add_child(panel)
	return panel


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(0.035, 0.02, 0.01, 0.62)
	add_child(_sheet)
	_sheet.size = SHEET
	_sheet.pivot_offset = SHEET * 0.5
	_sheet.add_theme_stylebox_override("panel", Look.flat(Look.LACQUER, Look.BRASS, 7, 0, 2, 8))
	resized.connect(_fit)
	_fit()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_portrait.texture = Portraits.for_unit(hero)
	_place(_portrait, Rect2(24, 8, 31, 49))
	var heading := Label.new()
	_place(heading, Rect2(66, 12, 194, 40))
	heading.text = "封赏  ·  " + str(hero.data.label)
	Look.style_heading(heading)
	heading.add_theme_font_size_override("font_size", 27)
	_place(_current, Rect2(260, 15, 320, 34))
	_current.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var available := Titles.available(game, hero)
	for rank in Titles.GRADES.size():
		var tab := Button.new()
		_button(tab, Titles.GRADES[rank], Rect2(24 + rank * 94, 63, 86, 36), _show_rank.bind(rank))
		tab.toggle_mode = true
		tab.disabled = not available.any(func(t): return Titles.grade(t) == rank)
		if not tab.disabled:
			_rank = rank
		tabs.append(tab)
	var keep := Button.new()
	_button(keep, "不授衔", Rect2(494, 63, 86, 36), _select.bind(-1))
	keep.tooltip_text = "保留现有官衔，只赏金。"
	for i in 20:
		var item := Button.new()
		_button(item, "", Rect2(24 + i % 5 * 112, 112 + floori(i / 5.0) * 38, 108, 33), _choose.bind(i))
		item.toggle_mode = true
		choices.append(item)
	_place(_balance, Rect2(24, 275, 218, 36))
	_place(gold, Rect2(458, 275, 122, 36))
	gold.step = 1
	gold.max_value = mini(Titles.MAX_GOLD, game.treasury)
	gold.suffix = "金"
	gold.value_changed.connect(func(_v): _refresh())
	var slider := HSlider.new()
	_place(slider, Rect2(230, 279, 212, 28))
	gold.share(slider)
	_place(_preview, Rect2(24, 319, 556, 34))
	_preview.add_theme_color_override("font_color", Look.GOLD_BRIGHT)
	var cancel := Button.new()
	_button(cancel, "取消", Rect2(320, 366, 120, 40), queue_free)
	_button(confirm, "确认封赏", Rect2(450, 366, 130, 40), _commit, true)
	var hint := Label.new()
	_place(hint, Rect2(24, 370, 284, 32))
	hint.text = "同一官衔限一人，授衔后只可晋升。"
	hint.add_theme_color_override("font_color", Look.MUTED)
	hint.add_theme_font_size_override("font_size", 14)
	_show_rank(_rank)


func _fit() -> void:
	_sheet.position = (size - SHEET) * 0.5
	_sheet.scale = Vector2.ONE * minf(1.0, minf(size.x / SHEET.x, size.y / SHEET.y))


func _place(control: Control, rect: Rect2) -> void:
	_sheet.add_child(control)
	control.position = rect.position
	control.size = rect.size
	if control is Label:
		control.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		control.add_theme_color_override("font_color", Look.INK)


func _button(button: Button, text: String, rect: Rect2, action: Callable, primary := false) -> void:
	Look.style_button(button, primary, 3, 2)
	button.text = text
	button.pressed.connect(action)
	_place(button, rect)


func _show_rank(rank: int) -> void:
	_rank = rank
	var available := Titles.available(game, hero)
	for i in tabs.size():
		tabs[i].set_pressed_no_signal(i == rank)
	for i in choices.size():
		var title: int = Titles.FIRST[rank] + i if rank >= 0 else -1
		var item := choices[i]
		item.visible = rank >= 0 and Titles.grade(title) == rank
		if item.visible:
			item.text = Titles.label(title)
			item.disabled = title not in available
			item.tooltip_text = "已有武将受封此衔" if item.disabled else item.text
	_select(-1)


func _choose(index: int) -> void:
	var title: int = Titles.FIRST[_rank] + index
	_select(-1 if title == _title else title)


func _select(title: int) -> void:
	_title = title
	for i in choices.size():
		choices[i].set_pressed_no_signal(_rank >= 0 and Titles.FIRST[_rank] + i == title)
	_refresh()


func _process(_delta: float) -> void:
	if not is_instance_valid(hero) or not hero.alive or hero.side != 0 or game.finished:
		queue_free()
		return
	_refresh()


func _refresh() -> void:
	var loyalty := int(hero.data.get("loyalty", 100))
	_current.text = "现任  %s     忠诚  %d" % [Titles.label(hero.military_title), loyalty]
	_balance.text = "赏金     国库  %d 金" % game.treasury
	var payment := int(gold.value)
	confirm.disabled = game.paused or payment > game.treasury or (_title < 0 and payment == 0)
	var result := hero.military_title if _title == -1 else _title
	var low := mini(100, loyalty + Titles.base_gain(hero.military_title, _title, payment))
	var high := mini(100, low + 4)
	var forecast := str(low) if high == low else "%d～%d" % [low, high]
	if _title < 0 and payment == 0:
		forecast = str(loyalty)
	var change := Titles.weekly_change(hero.combat_level, result)
	_preview.text = "%s     忠诚将至 %s     此等级每周 %+d" % [Titles.label(result), forecast, change]
	if payment > game.treasury:
		_preview.text = "金钱不足，请调低赏金。"


func _commit() -> void:
	if is_queued_for_deletion():
		return
	# Only parse text while editing. The shared slider can change the current
	# value before the SpinBox refreshes its text on the following frame.
	if gold.get_line_edit().has_focus():
		gold.apply()
	if Titles.reward(game, hero, _title, int(gold.value)):
		game.notice.emit("%s  %s　忠诚 %d" % [hero.data.label, Titles.label(hero.military_title), hero.data.loyalty])
		queue_free()
	else:
		_show_rank(_rank)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed
			and event.button_index == MOUSE_BUTTON_RIGHT):
		queue_free()
	get_viewport().set_input_as_handled()
