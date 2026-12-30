extends RefCounted
## Shared hotkey badge and caption overlays for HUD icon buttons.
## Badges sit in the top-left corner of a button; captions sit on a dark strip
## across the bottom of the icon so neighbouring rows never cover them.
## Both ignore the mouse so clicks and tooltips keep reaching the button itself.

const BADGE_BG := Color("#160d08e8")
const BADGE_EDGE := Color("#d9a441")
const BADGE_TEXT := Color("#ffe680")
const CAPTION_DARK := Color("#2a1409")
const CAPTION_LIGHT := Color("#fff0c8")
const CAPTION_GLOW := Color("#f4e0a8")
const OUTLINE_DARK := Color("#1a100b")
const BAND_BG := Color("#120b078f")
const BAND_EDGE := Color("#c9973f60")
const OVERLAY := Rect2(1, 21, 33, 13)


static func badge(button: Button, key: String, at := Vector2(1, 1), height := 12.0, font_size := 9) -> Control:
	if key.is_empty():
		return null
	var font := button.get_theme_default_font()
	var size := font_size if key.length() <= 2 else 7
	var width := maxf(height, ceilf(font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x) + 5.0)
	var item := button.get_node_or_null("HotkeyBadge") as Control
	if item == null:
		item = Control.new()
		item.name = "HotkeyBadge"
		item.layout_direction = Control.LAYOUT_DIRECTION_LTR
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(item)
		item.draw.connect(_draw_badge.bind(item, font, key, size))
	item.position = at
	item.size = Vector2(width, height)
	item.set_meta("key", key)
	item.set_meta("font_size", size)
	item.queue_redraw()
	return item


static func _draw_badge(item: Control, font: Font, key: String, font_size: int) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = BADGE_BG
	box.border_color = BADGE_EDGE
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	item.draw_style_box(box, Rect2(Vector2.ZERO, item.size))
	var baseline := (item.size.y - font.get_height(font_size)) * 0.5 + font.get_ascent(font_size)
	item.draw_string(font, Vector2(0, baseline), key, HORIZONTAL_ALIGNMENT_CENTER, item.size.x, font_size, BADGE_TEXT)


static func caption(button: Button, text: String, rect := Rect2(0, 35, 35, 11), font_size := 9,
		color := CAPTION_DARK, outline := CAPTION_GLOW, band := false) -> Label:
	if text.is_empty():
		return null
	var item := button.get_node_or_null("NameLabel") as Label
	if item == null:
		item = Label.new()
		item.name = "NameLabel"
		item.layout_direction = Control.LAYOUT_DIRECTION_LTR
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		item.clip_text = true
	var font := button.get_theme_default_font()
	while font_size > 7 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > rect.size.x:
		font_size -= 1
	item.add_theme_font_size_override("font_size", font_size)
	item.text = text
	item.add_theme_color_override("font_color", color)
	item.add_theme_color_override("font_outline_color", outline)
	item.add_theme_constant_override("outline_size", 1 if band else 2)
	if band:
		var box := StyleBoxFlat.new()
		box.bg_color = BAND_BG
		box.border_color = BAND_EDGE
		box.border_width_top = 1
		box.set_corner_radius_all(2)
		box.content_margin_left = 0
		box.content_margin_right = 0
		box.content_margin_top = 0
		box.content_margin_bottom = 0
		item.add_theme_stylebox_override("normal", box)
	else:
		item.remove_theme_stylebox_override("normal")
	# Let the label measure the final font before it gets its first minimum size.
	if item.get_parent() == null:
		button.add_child(item)
	item.size = rect.size
	item.position = rect.position
	if band:
		item.position.y = rect.end.y - item.size.y
	return item


static func decorate(button: Button, key: String, text: String, label_rect := OVERLAY,
		font_size := 9, band := true) -> void:
	button.set_meta("hotkey", key)
	button.set_meta("short_label", text)
	badge(button, key, Vector2(1, 1), 10.0, 8)
	if text.is_empty():
		return
	var item := caption(button, text, label_rect, font_size, CAPTION_LIGHT, OUTLINE_DARK, band)
	item.set_meta("light", true)


static func key_name(event: InputEventKey) -> String:
	var code := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	match code:
		KEY_ESCAPE:
			return "Esc"
		KEY_ENTER, KEY_KP_ENTER:
			return "Enter"
		KEY_TAB:
			return "Tab"
		KEY_PERIOD:
			return "."
	return OS.get_keycode_string(code)
