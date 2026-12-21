extends RefCounted
## Two stationary lantern strands hang from the eave above the inn sign.
## Positions are in inn.glb coordinates. Only the six light centres switch.

const HOOKS := [Vector3(-0.370, 0.207, -0.025), Vector3(-0.370, 0.207, 0.160)]
const DROPS := [0.021, 0.045, 0.069]
const LIGHT_COLORS := [Color("ffe5aa"), Color("daecff"), Color("ffd4d5")]
const GOLD := Color("e9a33b")
static var _strand: ArrayMesh
static var _glows: Array[GradientTexture2D] = []


static func attach(model: Node3D) -> Node3D:
	if _strand == null:
		_strand = _make_strand()
		for color: Color in LIGHT_COLORS:
			_glows.append(_make_glow(color))
	var lights := Node3D.new()
	lights.name = "InnLights"
	lights.hide()
	model.add_child(lights)
	for hook: Vector3 in HOOKS:
		var strand := MeshInstance3D.new()
		strand.mesh = _strand
		strand.position = hook
		strand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model.add_child(strand)
		for index in DROPS.size():
			var glow := Sprite3D.new()
			glow.texture = _glows[index]
			glow.pixel_size = 0.037 / glow.texture.get_width()
			glow.scale.y = 1.18
			glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Offset just beyond the shell toward the fixed city camera.
			glow.position = hook + Vector3(-0.006, 0.005 - DROPS[index], 0.006)
			lights.add_child(glow)
	return lights


static func _make_glow(color: Color) -> GradientTexture2D:
	var glow := GradientTexture2D.new()
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	glow.gradient = Gradient.new()
	glow.gradient.offsets = PackedFloat32Array([0.0, 0.15, 0.30, 0.57, 1.0])
	glow.gradient.colors = PackedColorArray([Color.WHITE, color.lerp(Color.WHITE, 0.65),
			Color(color, 0.85), Color("ffe2bd55"), Color("ffe2bd00")])
	return glow


static func _make_strand() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_band(surface, 0.0, 0.011, 0.0013, 0.0013, Color("714024"))
	for index in DROPS.size():
		var y: float = DROPS[index]
		var silk := Color("234879") if index == 1 else Color("8d1e19")
		_band(surface, y - 0.012, y - 0.009, 0.0025, 0.005, GOLD)
		_band(surface, y - 0.009, y, 0.005, 0.006, silk)
		_band(surface, y, y + 0.009, 0.006, 0.005, silk)
		_band(surface, y + 0.009, y + 0.012, 0.005, 0.0025, GOLD)
	_band(surface, 0.081, 0.087, 0.0025, 0.0018, Color("812418"))
	_band(surface, 0.087, 0.091, 0.0023, 0.0029, GOLD)
	# Narrow, uneven gold strands meet at the knot under the bottom lantern.
	for i in 10:
		var direction := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 10.0)
		var tip := direction * 0.004 + Vector3.DOWN * (0.111 + 0.001 * (i % 3))
		var edge := Vector3.UP.cross(direction) * 0.00145
		surface.set_color(Color("b96617" if i % 2 == 0 else "f6bb4c").srgb_to_linear())
		surface.set_normal(direction)
		var start := direction * 0.0024 + Vector3.DOWN * 0.090
		for vertex in [start - edge, start + edge, tip - edge, tip - edge, start + edge, tip + edge]:
			surface.add_vertex(vertex)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.9
	surface.set_material(material)
	return surface.commit()


static func _band(surface: SurfaceTool, top: float, bottom: float, r1: float, r2: float, color: Color) -> void:
	surface.set_color(color.srgb_to_linear())
	for i in 8:
		var a := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 8.0)
		var b := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i + 1) / 8.0)
		for corner in [0, 1, 2, 2, 1, 3]:
			var radial := a if corner % 2 == 0 else b
			surface.set_normal(radial)
			surface.add_vertex(radial * r1 + Vector3.DOWN * top if corner < 2 else radial * r2 + Vector3.DOWN * bottom)
