extends RefCounted
## Opaque surface so the exploration pass reads the river, not the bed below it.

const WATER := preload("res://scenes/maps/relief_water.gdshader")
const GRAVEL := preload("res://assets/environment/terrain/gravel_albedo_height.png")
static var _ripples: ImageTexture


# Each recorded splash has its own phase. Start and end below the surface
# so the crest breaks briefly and sinks back into the surrounding ripples.
static func splash(prop: Node3D, water_level: float) -> void:
	if prop.position.y >= water_level:
		prop.hide()
		return
	prop.position.y = water_level
	var plume := prop.get_child(0) as Node3D
	var scale := plume.scale * 0.78
	var phase := fposmod(prop.position.x * 1.31 + prop.position.z * 0.61, 3.7)
	plume.position.y = -0.11
	plume.scale = scale * 0.08
	var burst := plume.create_tween().set_loops()
	burst.tween_interval(1.9 + phase)
	burst.tween_property(plume, "position:y", -0.025, 0.19).set_trans(Tween.TRANS_SINE)
	burst.parallel().tween_property(plume, "scale", scale * Vector3(0.68, 0.74, 0.68), 0.19)
	burst.tween_property(plume, "scale", scale * Vector3(1.0, 0.05, 1.0), 0.44).set_trans(Tween.TRANS_SINE)
	burst.parallel().tween_property(plume, "position:y", -0.11, 0.44)
	burst.tween_property(plume, "scale", scale * 0.08, 0.01)


static func add_to(region: Node3D, heights: Image, water_level: float) -> void:
	# Emit one strip per wet span. The terrain itself intersects the outer
	# triangles, so the shoreline follows the mesh even on steep banks.
	var size := heights.get_size()
	var bed := heights.get_data().to_float32_array()
	var vertices := PackedVector3Array()
	for z in size.y:
		var row := z * size.x
		var below := mini(z + 1, size.y - 1) * size.x
		var start := -1
		for x in size.x:
			var right := mini(x + 1, size.x - 1)
			var wet := bed[row + x] < water_level or bed[below + x] < water_level \
					or bed[row + right] < water_level or bed[below + right] < water_level
			if wet and start < 0:
				start = x
			if start >= 0 and (not wet or x == size.x - 1):
				var end := x + int(wet)
				vertices.append_array([
					Vector3(start, water_level, z), Vector3(end, water_level, z), Vector3(start, water_level, z + 1),
					Vector3(end, water_level, z), Vector3(end, water_level, z + 1), Vector3(start, water_level, z + 1)])
				start = -1
	if vertices.is_empty():
		return

	if _ripples == null:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.097
		noise.fractal_octaves = 3
		var image := noise.get_seamless_image(256, 256)
		image.generate_mipmaps()
		_ripples = ImageTexture.create_from_image(image)
	var material := ShaderMaterial.new()
	material.shader = WATER
	material.set_shader_parameter("bed_height", ImageTexture.create_from_image(heights))
	material.set_shader_parameter("ripples", _ripples)
	material.set_shader_parameter("gravel", GRAVEL)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var surface := MeshInstance3D.new()
	surface.name = "ReliefWater"
	surface.mesh = mesh
	surface.material_override = material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	region.add_child(surface)
