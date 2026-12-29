extends RefCounted
## The command window reuses the carved frame from the town ledger.
const Look := preload("res://ui/rts/ui_skin.gd")
const Sheet := preload("res://ui/assets/opening/ledger.png")
const INK := Color("#461d0b")
const RED := Color("#7b170d")
const MUTED := Color("#67462b")


static func paper() -> StyleBox:
	var box := StyleBoxEmpty.new()
	box.set_content_margin_all(51)
	box.content_margin_top = 43
	box.content_margin_bottom = 48
	return box


static func draw(book: Control) -> void:
	# Keep the endcaps and medallion round even for a single learned skill.
	var w := book.size.x
	var h := book.size.y
	var scale := w / Sheet.get_width()
	var edge := roundf(135 * scale)
	var dst := [0.0, edge, h - edge, h]
	var src := [0, 135, Sheet.get_height() - 135, Sheet.get_height()]
	for i in 3:
		book.draw_texture_rect_region(Sheet, Rect2(0, dst[i], w, dst[i+1] - dst[i]),
				Rect2(0, src[i], Sheet.get_width(), src[i+1] - src[i]))
	book.draw_line(Vector2(51, 106), Vector2(w-51, 106), Color("#73421c99"))
	book.draw_line(Vector2(51, 107), Vector2(w-51, 107), Color("#ffe0a07f"))


static func seal(button: Button) -> void:
	button.custom_minimum_size.y = 28
	button.add_theme_font_override("font", Look.heading_font())
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_color", Color("#ffe7ae"))
	button.add_theme_color_override("font_disabled_color", Color("#735e43"))
	for state in ["normal", "hover", "pressed", "disabled"]:
		var colors := {"normal":"#852815", "hover":"#ad3218", "pressed":"#561006", "disabled":"#8157311a"}
		var border := Color("#80461670") if state == "disabled" else Color("#56200c")
		button.add_theme_stylebox_override(state, Look.flat(Color(colors[state]), border, 1, 1))


static func entry(button: Button) -> void:
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", RED)
	button.add_theme_color_override("font_pressed_color", RED)
	button.add_theme_color_override("font_disabled_color", MUTED)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var box := Look.flat(Color.TRANSPARENT, Color("#75401655"), 0, 2, 0)
		box.border_width_bottom = 1
		if state == "hover" or state == "pressed":
			box.bg_color = Color("#ffe7a380") if state == "hover" else Color("#aa612528")
		button.add_theme_stylebox_override(state, box)
