extends RefCounted

const DIR := "res://ui/assets/skirmish/"
const GOLD := Color("#e8e523")
const IVORY := Color("#efdda4")
const SILVER := Color("#d3cbb0")


static func texture(id: String) -> Texture2D:
	return load(DIR + id + ".png") as Texture2D


static func place(parent: Node, item: Control, rect: Rect2) -> void:
	parent.add_child(item)
	item.position = rect.position
	item.size = rect.size


static func picture(parent: Node, id: String, rect: Rect2) -> TextureRect:
	var image := TextureRect.new()
	image.texture = texture(id)
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	place(parent, image, rect)
	return image


static func portrait(parent: Node, id: int, rect: Rect2) -> TextureRect:
	picture(parent, "sky", rect)
	return picture(parent, "face%d" % id, rect)


static func caption(parent: Node, value: String, rect: Rect2, color := GOLD, center := false, pt := 13) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = value
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if center:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", pt)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.88))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	place(parent, label, rect)
	return label


static func hit(parent: Node, rect: Rect2, action: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state, empty)
	button.pressed.connect(action)
	place(parent, button, rect)
	return button


static func glow(parent: Node, rect: Rect2) -> TextureRect:
	var light := TextureRect.new()
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.colors = PackedColorArray([Color(1, 0.98, 0.89, 0.72), Color(0.93, 0.95, 1, 0)])
	gradient.fill = GradientTexture2D.FILL_RADIAL
	gradient.fill_from = Vector2(0.5, 0.5)
	gradient.fill_to = Vector2(1, 0.5)
	gradient.width = 144
	gradient.height = 36
	light.texture = gradient
	light.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	light.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(parent, light, rect)
	return light


static func flame(parent: Node, x: float) -> void:
	var emblem := picture(parent, "seal", Rect2(x - 21, 1, 42, 43))
	emblem.self_modulate = Color(1.45, 1, 0.63)
	var fire := ColorRect.new()
	fire.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = preload("res://ui/rts/menu_flame.gdshader")
	material.set_shader_parameter("offset", x * 0.17)
	fire.material = material
	place(parent, fire, Rect2(x - 23, -51, 46, 81))


static func link(parent: Node, text: String, x: int, y: int, action: Callable, title := false) -> Button:
	var width := 160 if title else 94
	var button := hit(parent, Rect2(x - width * 0.5, y - 15, width, 30), action)
	if not text.is_empty():
		button.name = text
	var light := glow(button, Rect2(0, 1 if title else 5, width, 28 if title else 20))
	if title:
		flame(light, 0)
		flame(light, width)
	light.hide()
	button.mouse_entered.connect(light.show)
	button.mouse_exited.connect(light.hide)
	var label := caption(button, text, Rect2(0, 0, width, 30), SILVER if title else GOLD, true, 15 if title else 13)
	if title:
		var font := FontVariation.new()
		font.base_font = ThemeDB.get_project_theme().default_font
		font.variation_embolden = 0.65
		label.add_theme_font_override("font", font)
	return button
