extends RefCounted
## Bake each training prop once. Individual bands, rope, planks and pegs all
## share a single surface so an empty yard needs only a few draw calls.

const HOOKS := {
	"sword_hall": [Vector3(-0.331, 0.135, -0.389), Vector3(-0.386, 0.143, -0.211),
			Vector3(-0.386, 0.143, 0.211), Vector3(-0.331, 0.135, 0.389)],
	"spear_hall": [Vector3(-0.403, 0.131, 0.092), Vector3(-0.222, 0.131, 0.092)],
	"bow_hall": [Vector3(-0.309, 0.145, 0.168), Vector3(-0.309, 0.145, 0.304)],
}
static var _meshes := {}
static var _grain: StandardMaterial3D
static var _glow: GradientTexture2D


static func attach(root: Node3D, active: Node3D, hall: String) -> Node3D:
	if _glow == null:
		_glow = GradientTexture2D.new()
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
		_glow.gradient = Gradient.new()
		_glow.gradient.offsets = PackedFloat32Array([0.0, 0.16, 0.31, 0.60, 1.0])
		_glow.gradient.colors = PackedColorArray([Color("fffcd8"), Color("ffe08f"),
				Color("ffad39cd"), Color("ff93254d"), Color("ff712000")])
	for hook: Vector3 in HOOKS[hall]:
		_place(root, "Lantern", hook)
		var lamp := Sprite3D.new()
		lamp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp.texture = _glow
		lamp.pixel_size = 0.085 / _glow.get_width()
		lamp.position = hook + Vector3(-0.015, 0.012, 0.015)
		active.add_child(lamp)
	match hall:
		"sword_hall":
			_place(root, "Platform", Vector3(-0.067, 0, -0.100))
			return _place(root, "WoodenMan", Vector3(-0.055, 0.057, -0.058), 23.0)
		"spear_hall":
			return _place(root, "StrawTarget", Vector3(0.207, 0.187, 0.192), 78.0)
	return null


static func _place(root: Node3D, id: String, at: Vector3, yaw := 0.0) -> MeshInstance3D:
	if not _meshes.has(id):
		_meshes[id] = _build(id)
	var instance := MeshInstance3D.new()
	instance.name = id
	instance.mesh = _meshes[id]
	instance.position = at
	instance.rotation_degrees.y = yaw
	root.add_child(instance)
	return instance


static func _build(id: String) -> ArrayMesh:
	if _grain == null:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.19
		_grain = StandardMaterial3D.new()
		_grain.vertex_color_use_as_albedo = true
		_grain.albedo_texture = ImageTexture.create_from_image(noise.get_image(64, 64))
		_grain.roughness = 0.88
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(_grain)
	match id:
		"Lantern":
			_band(surface, 0.038, 0.036, 0.0018, "824320")
			_band(surface, 0.000, 0.040, 0.015, "ffce8f")
			for i in [-1, 1]:
				_band(surface, i * 0.018, 0.006, 0.016, "9f562b")
				_band(surface, i * 0.011, 0.002, 0.016, "ce8d40")
			_band(surface, -0.023, 0.008, 0.006, "f7c058")
			_band(surface, -0.035, 0.019, 0.004, "df351a")
		"Platform":
			# Raise the swordsman above the front parapet.
			var timber := BoxMesh.new()
			timber.size = Vector3(0.124, 0.054, 0.196)
			_append(surface, timber, Vector3(0, 0.027, 0), "a1582d")
			timber.size = Vector3(0.132, 0.009, 0.024)
			for i in 8:
				_append(surface, timber, Vector3(0, 0.0525, (i - 3.5) * 0.025), "ca904f" if i % 2 else "b37b40")
		"WoodenMan", "StrawTarget":
			_band(surface, 0.012, 0.024, 0.022, "995e3c")
			_band(surface, 0.052, 0.100, 0.010, "e09556")
			var center := 0.087 if id == "WoodenMan" else 0.068
			if id == "WoodenMan":
				_band(surface, center, 0.098, 0.008, "ffbe7d", PI / 2.0)
				_band(surface, center + 0.024, 0.021, 0.013, "febb74")
				_band(surface, center + 0.036, 0.008, 0.015, "d94620")
			_band(surface, center - 0.010, 0.047, 0.016, "e5b672")
			for j in [-1, 1]:
				_band(surface, center - 0.010 + j * 0.016, 0.006, 0.017, "f9451e")
				_band(surface, center - 0.010 + j * 0.011, 0.003, 0.017, "dd8f41")
	surface.index()
	return surface.commit()


static func _band(surface: SurfaceTool, y: float, height: float, radius: float, color: String, roll := 0.0) -> void:
	var shape := CylinderMesh.new()
	shape.radial_segments = 10
	shape.rings = 0
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = height
	_append(surface, shape, Vector3.UP * y, color, roll)


static func _append(surface: SurfaceTool, mesh: PrimitiveMesh, at: Vector3, color: String, roll := 0.0) -> void:
	var arrays := mesh.get_mesh_arrays()
	var basis := Basis(Vector3.BACK, roll)
	surface.set_color(Color(color).srgb_to_linear())
	for i in arrays[Mesh.ARRAY_INDEX]:
		var vertex: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
		var uv := Vector2(vertex.x + vertex.z, vertex.y) * Vector2(12.0, 3.0)
		if mesh is BoxMesh:
			uv = Vector2(vertex.x * 1.5, (vertex.z + at.z + vertex.y) * 9.0)
		surface.set_uv(uv)
		surface.set_normal(basis * arrays[Mesh.ARRAY_NORMAL][i])
		surface.add_vertex(at + basis * vertex)
