extends Control
## The rate is a draft until the player accepts it in the command palette.

const PORTRAIT := preload("res://ui/assets/portraits/office.png")
const MORALE := preload("res://ui/assets/opening/stat_city_morale.png")
const GUARD := preload("res://ui/assets/opening/stat_guard.png")
const TAX := preload("res://ui/assets/opening/stat_village_rate.png")
const KNOB := preload("res://ui/assets/hud/tax_knob.svg")
const INK := Color("#512416")

var slider := HSlider.new()
var controls := HBoxContainer.new()
var hp := ""
var morale := 0
var security := 0
var rate := 0


func _ready() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	custom_minimum_size = Vector2(200, 106)
	size_flags_vertical = SIZE_EXPAND_FILL
	add_child(controls)
	controls.hide()
	controls.add_theme_constant_override("separation", 1)
	_arrow("◀", -1)
	controls.add_child(slider)
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.max_value = 100
	slider.step = 1
	slider.tooltip_text = "拖动调整赋税，确认后生效"
	slider.add_theme_icon_override("grabber", KNOB)
	slider.add_theme_icon_override("grabber_highlight", KNOB)
	for part in ["slider", "grabber_area", "grabber_area_highlight"]:
		var track := StyleBoxFlat.new()
		track.bg_color = Color("#563c24") if part == "slider" else Color("#ad4124")
		track.set_border_width_all(1)
		track.border_color = Color("#392513")
		track.content_margin_top = 3
		track.content_margin_bottom = 3
		slider.add_theme_stylebox_override(part, track)
	slider.value_changed.connect(func(_value): queue_redraw())
	_arrow("▶", 1)
	resized.connect(_layout)


func _arrow(glyph: String, delta: int) -> void:
	var button := Button.new()
	button.text = glyph
	button.flat = true
	button.focus_mode = FOCUS_NONE
	button.add_theme_color_override("font_color", Color("#7f2617"))
	button.add_theme_color_override("font_hover_color", Color("#ce441a"))
	button.tooltip_text = "减少 1%" if delta < 0 else "增加 1%"
	button.pressed.connect(func(): slider.value += delta)
	controls.add_child(button)


func _layout() -> void:
	var compact := size.x < 345
	controls.position = Vector2(87, 49) if compact else Vector2(192, 6)
	controls.size = Vector2(minf(250, size.x - controls.position.x - 4), 32)
	queue_redraw()


func refresh(building: RtsStructure, city_morale: int, public_order: int, tax: int, editing: bool) -> void:
	var health := "%d/%d" % [int(building.health), int(building.data.hp)]
	if hp == health and morale == city_morale and security == public_order and rate == tax and controls.visible == editing:
		return
	hp = health
	morale = city_morale
	security = public_order
	rate = tax
	controls.visible = editing
	_layout()


func _draw() -> void:
	var portrait := Rect2(11, 1, 60, 88)
	draw_rect(portrait.grow(2), INK)
	draw_texture_rect(PORTRAIT, portrait, false)
	draw_string(get_theme_default_font(), Vector2(0, 105), hp, HORIZONTAL_ALIGNMENT_CENTER, 82, 13, INK)
	var tax_text := "%d%%" % [int(slider.value) if controls.visible else rate]
	if controls.visible:
		_stat(TAX, "赋税", tax_text, Vector2(88, 7))
		return
	var stride := minf(145, (size.x - 88) / 3.0)
	for i in 3:
		var point := Vector2(88 + stride * i, 7) if stride >= 95 else Vector2(88, 1 + 34 * i)
		_stat([MORALE, GUARD, TAX][i], ["民心", "治安", "赋税"][i], [str(morale), str(security), tax_text][i], point)


func _stat(icon: Texture2D, title: String, value: String, point: Vector2) -> void:
	draw_texture_rect(icon, Rect2(point, Vector2(29, 29)), false)
	draw_string(get_theme_default_font(), point + Vector2(31, 20), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#452711"))
	draw_string(get_theme_default_font(), point + Vector2(60, 21), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, INK)
