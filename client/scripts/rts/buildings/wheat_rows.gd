extends RefCounted
## One shared upright layer above field_bare.glb. Every blade belonging
## to a stalk keeps its root X in UV.y and its furrow index in UV2.x.
static var _rows: ArrayMesh


static func make(material: ShaderMaterial) -> MeshInstance3D:
	if _rows == null:
		_rows = _build()
	var wheat := MeshInstance3D.new()
	wheat.name = "Wheat"
	wheat.mesh = _rows
	wheat.material_override = material
	return wheat


static func _build() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 863
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Keep all six patches on their original ridges as the heads ripen.
	var rows := [-1.22, -0.79, -0.32, 0.17, 0.60, 1.05]
	for line in rows.size():
		var row: float = rows[line]
		surface.set_uv2(Vector2(line, 0))
		for i in 116:
			var x := lerpf(-1.41, 1.54, (i + rng.randf()) / 116.0) + row * 0.13
			var root := Vector3(x, 0.118, row + rng.randf_range(-0.083, 0.083))
			var tip := root + Vector3(rng.randf_range(-0.079, 0.056), rng.randf_range(0.214, 0.335), rng.randf_range(-0.07, 0.07))
			var width := Vector3(cos(i * 2.4), 0, sin(i * 2.4))
			var tint := rng.randf_range(0.67, 1.18)
			# Negative U identifies the stalk detail in crop_growth.gdshader.
			surface.set_uv(Vector2(-1, x))
			surface.set_normal((Vector3.UP + width * 0.41).normalized())
			surface.set_color(Color(0.43, 0.214, 0.029) * tint)
			_strip(surface, root, tip, width, 0.007, 0.003)
			for s in [-1.0, 1.0]:
				var base := root.lerp(tip, rng.randf_range(0.18, 0.58))
				var side := Vector3(-width.z, 0, width.x) * float(s)
				var knee := base + side * 0.063 + Vector3.UP * 0.076
				_strip(surface, base, knee, width, 0.004, 0.015)
				surface.add_vertex(knee - width * 0.015)
				surface.add_vertex(knee + width * 0.015)
				surface.add_vertex(knee + side * 0.076 + Vector3.DOWN * 0.034)
			# Two tilted faces share a ridge along the head. The fine top
			# awns keep the silhouette broken up when looking across a row.
			var up := (tip - root).normalized() + Vector3.LEFT * rng.randf_range(0.08, 0.6)
			var end := tip + up * rng.randf_range(0.078, 0.106)
			var side := up.cross(width).normalized()
			var spine := tip.lerp(end, 0.49)
			# Only mature plants display a head and awns.
			surface.set_uv(Vector2(-2, x))
			for axis: Vector3 in [width, side]:
				surface.set_color(Color(0.78, 0.363, 0.027) * tint)
				_strip(surface, tip, spine, axis, 0.006, 0.019)
				surface.set_color(Color(0.88, 0.497, 0.078) * tint)
				_strip(surface, spine, end, axis, 0.019, 0.005)
				surface.add_vertex(end - axis * 0.005)
				surface.add_vertex(end + axis * 0.005)
				surface.add_vertex(end + up * 0.049 + axis * 0.019)
	surface.index()
	return surface.commit()


static func _strip(surface: SurfaceTool, start: Vector3, end: Vector3, across: Vector3, a: float, b: float) -> void:
	surface.add_vertex(start - across * a)
	surface.add_vertex(start + across * a)
	surface.add_vertex(end - across * b)
	surface.add_vertex(end - across * b)
	surface.add_vertex(start + across * a)
	surface.add_vertex(end + across * b)
