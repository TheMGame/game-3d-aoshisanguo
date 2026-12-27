extends RefCounted
## Shared "gilded lacquer" skin for menu pages, dialogs and in-game HUD chrome.
## Style recipes only: callers keep owning layout, node names and behaviour.

const INK := Color("#f4e8cf")
const MUTED := Color("#c2b79f")
const GOLD := Color("#f0cf86")
const GOLD_BRIGHT := Color("#ffe9b0")
const GOLD_DIM := Color("#a5834c")
const BRASS := Color("#b08a4f")
const BRASS_DARK := Color("#5f4a2a")
const LACQUER := Color("#17100d")
const LACQUER_MID := Color("#251a13")
const LACQUER_LIGHT := Color("#3a2a1e")
const RED := Color("#8e2a1c")
const PARCHMENT := Color("#efdfb9")
const PARCHMENT_INK := Color("#4a2a14")

## Bundled fonts: 霞鹜文楷 (body, clear kai/song-style glyphs) and 马善政毛笔楷书
## (display, brush-calligraphy headings). Missing glyphs fall back to the body face.
const BODY_FILE := preload("res://ui/fonts/LXGWWenKai-Medium.ttf")
const DISPLAY_FILE := preload("res://ui/fonts/MaShanZheng-Regular.ttf")

static var _fonts := {}


static func body_font(embolden := 0.0) -> Font:
	if embolden <= 0.0:
		var theme := ThemeDB.get_project_theme()
		if theme != null and theme.default_font != null:
			return theme.default_font
		return BODY_FILE
	var key := snappedf(embolden, 0.01)
	if not _fonts.has(key):
		var font := FontVariation.new()
		font.base_font = BODY_FILE
		var theme := ThemeDB.get_project_theme()
		if theme != null and theme.default_font != null:
			font.fallbacks = [theme.default_font]
		font.variation_embolden = embolden
		_fonts[key] = font
	return _fonts[key]


static func heading_font(embolden := 0.25) -> Font:
	var key := snappedf(embolden, 0.01)
	if not _fonts.has(key):
		var font := FontVariation.new()
		font.base_font = DISPLAY_FILE
		font.fallbacks = [body_font()]
		font.variation_embolden = embolden
		font.spacing_glyph = 1
		_fonts[key] = font
	return _fonts[key]


static func style_heading(label: Label, color := GOLD, embolden := 0.25) -> void:
	label.add_theme_font_override("font", heading_font(embolden))
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 2)


static func flat(bg: Color, border: Color, radius := 6, pad := 10, border_width := 1, shadow := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(pad)
	if shadow > 0:
		style.shadow_color = Color(0, 0, 0, 0.42)
		style.shadow_size = shadow
		style.shadow_offset = Vector2(0, 2)
	return style


static func _button_box(bg: Color, border: Color, pad_h: float, pad_v: float, shadow := 0) -> StyleBoxFlat:
	var style := flat(bg, border, 5, 0, 1, shadow)
	style.content_margin_left = pad_h
	style.content_margin_right = pad_h
	style.content_margin_top = pad_v
	style.content_margin_bottom = pad_v
	return style


static func style_button(button: Button, primary := false, pad_h := 14.0, pad_v := 8.0) -> void:
	var base := Color("#7d2f1c") if primary else Color("#2b1c14")
	var hover := Color("#a33d22") if primary else Color("#432b1b")
	var pressed := Color("#571e11") if primary else Color("#1b110b")
	var rim := GOLD if primary else Color("#8d6d3e")
	button.add_theme_stylebox_override("normal", _button_box(base, rim, pad_h, pad_v, 3))
	button.add_theme_stylebox_override("hover", _button_box(hover, GOLD_BRIGHT, pad_h, pad_v, 4))
	button.add_theme_stylebox_override("pressed", _button_box(pressed, GOLD, pad_h, pad_v, 1))
	button.add_theme_stylebox_override("focus", _button_box(hover, GOLD_BRIGHT, pad_h, pad_v, 3))
	button.add_theme_stylebox_override("disabled", _button_box(Color("#201711"), Color("#4a3b2a"), pad_h, pad_v, 0))
	button.add_theme_color_override("font_color", INK if not primary else GOLD_BRIGHT)
	button.add_theme_color_override("font_hover_color", GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_color_override("font_focus_color", GOLD_BRIGHT)
	button.add_theme_color_override("font_disabled_color", Color("#8f8371"))


static func apply_heading(label: Label) -> void:
	label.add_theme_font_override("font", heading_font(0.55))


## Crisp text at any resolution: scaled UI roots (menu canvas, HUD, dialogs) are
## drawn through a canvas transform, so ask Godot to re-rasterize fonts at the
## effective on-screen scale for every CanvasItem below them. Also hooks newly
## added children so dynamically built panels inherit the setting.
static func crisp_text(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	if root is CanvasItem and "oversampling_with_scale" in root:
		# Enum: 0 = inherit, 1 = disabled, 2 = enabled (a plain bool `true` maps to 1!).
		root.set("oversampling_with_scale", CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED)
		if not root.has_meta("_crisp_vis_hook") and root.has_signal("visibility_changed"):
			root.set_meta("_crisp_vis_hook", true)
			root.visibility_changed.connect(_refresh_crisp.bind(root))
	if root.has_signal("child_entered_tree") and not root.has_meta("_crisp_text_hook"):
		root.set_meta("_crisp_text_hook", true)
		root.child_entered_tree.connect(_on_crisp_child)
	for child in root.get_children():
		crisp_text(child)


static func _on_crisp_child(node: Node) -> void:
	crisp_text(node)


## Godot skips the oversampling refresh for nodes that are hidden when the flag
## is set (e.g. lobby rows, tooltips and sub-panels shown later), so re-apply
## the flag the first time they become visible.
static func _refresh_crisp(node: CanvasItem) -> void:
	if not is_instance_valid(node) or not node.is_visible_in_tree():
		return
	if "oversampling_with_scale" not in node:
		return
	node.set("oversampling_with_scale", CanvasItem.OVERSAMPLING_WITH_SCALE_DISABLED)
	node.set("oversampling_with_scale", CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED)


static func vignette(strength := 0.62) -> TextureRect:
	var rect := TextureRect.new()
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	gradient.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.04), Color(0, 0, 0, strength)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 1.0)
	texture.width = 256
	texture.height = 256
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func shade(alpha := 0.55, top := 0.0, bottom := 0.0) -> TextureRect:
	# Vertical darkening overlay: stronger toward the bottom (or top) for text legibility.
	var rect := TextureRect.new()
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gradient.colors = PackedColorArray([Color(0, 0, 0, top), Color(0, 0, 0, alpha * 0.35), Color(0, 0, 0, bottom)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_LINEAR
	texture.fill_from = Vector2(0.5, 0.0)
	texture.fill_to = Vector2(0.5, 1.0)
	texture.width = 8
	texture.height = 256
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func knob(size := 22) -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 0.8, 1.0])
	gradient.colors = PackedColorArray([Color("#fff1c4"), Color("#d9a854"), Color("#7c5526"), Color(0.12, 0.08, 0.05, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.42, 0.38)
	texture.fill_to = Vector2(0.95, 0.95)
	texture.width = size
	texture.height = size
	return texture


static func frame(parent: Node, rect: Rect2, title := "") -> GildedFrame:
	var plate := GildedFrame.new()
	parent.add_child(plate)
	plate.position = rect.position
	plate.size = rect.size
	return plate


class GildedFrame extends Control:
	## Dark lacquer plate with a bronze rim and gilded corner brackets.
	var fill := Color(0.086, 0.055, 0.039, 0.90)
	var edge := Color("#7d6038")
	var accent := Color("#e6c27c")
	var corner := 17.0
	var radius := 6
	var shadow := 12
	var inner_rim := true
	var brackets := true

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 6.0 or h < 6.0:
			return
		var body := StyleBoxFlat.new()
		body.bg_color = fill
		body.border_color = edge
		body.set_border_width_all(1)
		body.set_corner_radius_all(radius)
		if shadow > 0:
			body.shadow_color = Color(0, 0, 0, 0.5)
			body.shadow_size = shadow
			body.shadow_offset = Vector2(0, 3)
		draw_style_box(body, Rect2(0, 0, w, h))
		if inner_rim:
			var trim := StyleBoxFlat.new()
			trim.bg_color = Color(0, 0, 0, 0)
			trim.border_color = Color(accent.r, accent.g, accent.b, 0.20)
			trim.set_border_width_all(1)
			trim.set_corner_radius_all(maxi(radius - 2, 0))
			draw_style_box(trim, Rect2(4, 4, w - 8, h - 8))
		if not brackets:
			return
		var c := minf(corner, minf(w, h) * 0.2)
		var limbs := [
			[Vector2(1.5, 1.5), Vector2(1, 0), Vector2(0, 1)],
			[Vector2(w - 1.5, 1.5), Vector2(-1, 0), Vector2(0, 1)],
			[Vector2(1.5, h - 1.5), Vector2(1, 0), Vector2(0, -1)],
			[Vector2(w - 1.5, h - 1.5), Vector2(-1, 0), Vector2(0, -1)],
		]
		var dim := Color(accent.r, accent.g, accent.b, 0.50)
		for entry in limbs:
			var o: Vector2 = entry[0]
			var dx: Vector2 = entry[1]
			var dy: Vector2 = entry[2]
			draw_line(o + dx * 3.0, o + dx * c, accent, 2.0, true)
			draw_line(o + dy * 3.0, o + dy * c, accent, 2.0, true)
			var inner := o + dx * 6.0 + dy * 6.0
			draw_line(inner + dx * 3.0, inner + dx * c * 0.55, dim, 1.0, true)
			draw_line(inner + dy * 3.0, inner + dy * c * 0.55, dim, 1.0, true)
			var tip := o + (dx + dy) * 1.0
			var r := 3.2
			draw_colored_polygon(PackedVector2Array([
				tip + Vector2(0, -r), tip + Vector2(r, 0), tip + Vector2(0, r), tip + Vector2(-r, 0)]), accent)
