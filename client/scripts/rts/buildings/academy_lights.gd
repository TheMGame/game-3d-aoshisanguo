extends RefCounted
## Three windows beneath the front eave to the right of the academy entrance.
## The centres and outward normal are in academy.glb coordinates.

const WINDOWS := [Vector3(-0.350, 0.106, 0.237), Vector3(-0.275, 0.106, 0.281),
		Vector3(-0.203, 0.106, 0.324)]
const OUTWARD := Vector3(-0.51, 0.0, 0.86)
static var _glow: GradientTexture2D


static func attach(model: Node3D) -> Node3D:
	var lights := Node3D.new()
	lights.name = "AcademyLights"
	lights.hide()
	model.add_child(lights)
	if _glow == null:
		_glow = GradientTexture2D.new()
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
		_glow.gradient = Gradient.new()
		_glow.gradient.offsets = PackedFloat32Array([0.0, 0.14, 0.36, 0.65, 1.0])
		_glow.gradient.colors = PackedColorArray([Color("ffe699ca"), Color("ffcd6990"),
				Color("ffb24149"), Color("ff92201c"), Color("ff921000")])
	for i in WINDOWS.size():
		var window: Vector3 = WINDOWS[i]
		# The narrower outer bay receives less light than the two main windows.
		var brightness := 0.68 if i == 2 else 1.0
		var light := OmniLight3D.new()
		light.position = window + OUTWARD * 0.021
		light.light_color = Color("ffcd76")
		light.light_energy = 0.52 * brightness
		light.omni_range = model.scale.x * 0.061
		light.omni_attenuation = 1.0
		lights.add_child(light)
		var bloom := Sprite3D.new()
		bloom.texture = _glow
		bloom.modulate.a = brightness
		bloom.position = window + Vector3(-0.008, 0.006, 0.008)
		bloom.pixel_size = 0.085 / _glow.width
		bloom.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bloom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lights.add_child(bloom)
	return lights
