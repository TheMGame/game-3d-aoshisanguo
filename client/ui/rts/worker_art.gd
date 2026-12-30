extends RefCounted

const DIR := "res://ui/assets/worker/"
static var _gray: ShaderMaterial


static func texture(id: String) -> Texture2D:
	var path := DIR + id + ".png"
	if id in ["arsenal", "shipyard", "house_alt"]:
		path = "res://ui/assets/construction/%s.png" % id
	return load(path) as Texture2D


static func gray() -> ShaderMaterial:
	if _gray == null:
		_gray = ShaderMaterial.new()
		_gray.shader = Shader.new()
		_gray.shader.code = """
			shader_type canvas_item;
			void fragment() {
				COLOR.rgb = vec3(dot(COLOR.rgb, vec3(0.299, 0.587, 0.114)) * 0.9);
			}
		"""
	return _gray


static func picture(parent: Node, id: String, at: Vector2, extent: Vector2) -> TextureRect:
	var visual := TextureRect.new()
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.texture = texture(id)
	visual.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	parent.add_child(visual)
	visual.position = at
	visual.size = extent
	return visual


static func button(parent: Node, id: String, at: Vector2, extent: Vector2, action: Callable, tip: String, framed := false) -> Button:
	return icon_button(parent, id, texture(id), at, extent, action, tip, framed)


static func icon_button(parent: Node, id: String, icon: Texture2D, at: Vector2, extent: Vector2,
		action: Callable, tip: String, framed := false) -> Button:
	var btn := Button.new()
	btn.name = id
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = tip
	btn.icon = icon
	btn.expand_icon = true
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.custom_minimum_size = extent
	btn.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var style: StyleBox
		if framed:
			var surround := StyleBoxTexture.new()
			surround.texture = texture("edge")
			for side in 4:
				surround.set_texture_margin(side, 2)
			style = surround
		else:
			style = StyleBoxEmpty.new()
		btn.add_theme_stylebox_override(state, style)
	btn.add_theme_color_override("icon_hover_color", Color(1.35, 1.35, 1.35))
	btn.add_theme_color_override("icon_pressed_color", Color(0.78, 0.78, 0.78))
	btn.add_theme_color_override("icon_disabled_color", Color.WHITE)
	btn.pressed.connect(action)
	parent.add_child(btn)
	btn.position = at
	btn.size = extent
	return btn
