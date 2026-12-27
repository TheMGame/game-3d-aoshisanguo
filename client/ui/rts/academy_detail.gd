extends Control
## Completed research opens a separate scroll. Its arrows page through the text
## without changing the current page in the academy (0x59FA20, 0x59FC50).
signal closed

const Art := preload("res://ui/rts/skirmish_art.gd")
const Look := preload("res://ui/rts/ui_skin.gd")
const PAPER := preload("res://ui/assets/opening/ledger.png")
const BORDER := preload("res://ui/assets/worker/edge.png")
const INK := Color("#59230e")
const RED := Color("#8c2310")
const LINE_GAP := 3

var heading: Label
var effect: Label
var body: Label
var back: Button
var previous_page: Button
var next_page: Button
var _counter: Label
var _icon: Texture2D
var _rows := 1
var _page := 0
var _pages := 1


func configure() -> void:
	hide()
	name = "AcademyDetail"
	set_anchors_preset(PRESET_CENTER)
	# The ledger art is authored at 3x; keep the original 416x384 layout.
	size = Vector2(416, 384)
	# At 800 × 600 the original frame starts at (192, 45).
	position = ((get_parent_control().size - size) * 0.5).round() - Vector2(0, 63)
	heading = _text("Heading", Rect2(95, 36, 270, 26), 19, RED)
	heading.add_theme_font_override("font", Look.heading_font(0.25))
	effect = _text("Effect", Rect2(95, 60, 270, 50), 13, INK)
	body = _text("Body", Rect2(58, 120, 316, 204), 13, INK)
	_counter = _text("Page", Rect2(58, 327, 300, 18), 12, RED)
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	previous_page = Art.hit(self, Rect2(18, 346, 36, 34), _turn.bind(-1))
	next_page = Art.hit(self, Rect2(362, 346, 36, 34), _turn.bind(1))
	previous_page.tooltip_text = "上一页"
	next_page.tooltip_text = "下一页"
	back = Art.link(self, "返回", 208, 363, hide)
	visibility_changed.connect(_visibility_changed)
	set_process_input(false)


func _text(id: String, rect: Rect2, points: int, ink: Color) -> Label:
	var label := Label.new()
	label.name = id
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = true
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", ink)
	label.add_theme_constant_override("line_spacing", LINE_GAP)
	Art.place(self, label, rect)
	return label


func open(item: Dictionary, icon: Texture2D) -> void:
	_icon = icon
	heading.text = item.name
	effect.text = item.effect
	body.text = str(item.description).strip_edges()
	body.lines_skipped = 0
	show()
	# Let Godot wrap the actual Chinese typeface before counting pages.
	_rows = maxi(1, floori((body.size.y + LINE_GAP) / (body.get_line_height() + LINE_GAP)))
	body.max_lines_visible = _rows
	_pages = maxi(1, ceili(body.get_line_count() / float(_rows)))
	_page = 0
	_turn(0)


func _turn(step: int) -> void:
	_page = clampi(_page + step, 0, _pages - 1)
	body.lines_skipped = _page * _rows
	previous_page.disabled = _page == 0
	next_page.disabled = _page + 1 >= _pages
	_counter.visible = _pages > 1
	_counter.text = "%d / %d" % [_page + 1, _pages]
	queue_redraw()


func _visibility_changed() -> void:
	set_process_input(is_visible_in_tree())
	if not visible:
		closed.emit()


func _input(event: InputEvent) -> void:
	if not event.is_pressed():
		return
	if event is InputEventKey and not event.echo:
		match event.keycode if event.keycode != KEY_NONE else event.physical_keycode:
			KEY_ESCAPE: hide()
			KEY_PAGEUP: _turn(-1)
			KEY_PAGEDOWN: _turn(1)
			_: return
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT: hide()
			MOUSE_BUTTON_WHEEL_UP: _turn(-1)
			MOUSE_BUTTON_WHEEL_DOWN: _turn(1)
			_: return
	else:
		return
	get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_texture_rect(PAPER, Rect2(Vector2.ZERO, size), false)
	draw_texture_rect(BORDER, Rect2(38, 38, 44, 44), false)
	draw_texture_rect(_icon, Rect2(40, 40, 40, 40), false)
	for button in [previous_page, next_page]:
		if button.disabled:
			draw_circle(button.position + Vector2(18, 15), 12, Color("#180e0977"))
