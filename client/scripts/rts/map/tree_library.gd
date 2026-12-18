extends RefCounted
## Reuse one imported mesh per model number, not an entire GLB hierarchy per tree.

const LIBRARY := preload("res://assets/environment/vegetation/tree_library.glb")
const FOLIAGE := preload("res://scripts/rts/map/tree_library.gdshader")
static var _trees: Dictionary[int, Mesh] = {}
static var _culms: Dictionary[int, int] = {}
static var _material: ShaderMaterial


static func _prepare() -> void:
	var models := LIBRARY.instantiate()
	_material = ShaderMaterial.new()
	_material.shader = FOLIAGE
	for model: MeshInstance3D in models.get_children():
		var data: Dictionary = model.get_meta("extras")
		var id := int(data.model_id)
		_trees[id] = model.mesh
		_culms[id] = int(data.culms)
	var surface := models.get_child(0).mesh.surface_get_material(0) as StandardMaterial3D
	_material.set_shader_parameter("atlas", surface.albedo_texture)
	models.free()


static func make(id: int, index: int) -> Node3D:
	if _trees.is_empty():
		_prepare()
	if not _trees.has(id):
		return null
	var visual := Node3D.new()
	var model := MeshInstance3D.new()
	model.name = "Tree_%03d" % id
	model.mesh = _trees[id]
	model.material_override = _material
	# Only vary the visual. Leave the grid anchor, selection and harvest mask intact.
	model.rotation.y = fposmod(index * 2.39996323, TAU)
	model.scale = Vector3.ONE * lerpf(0.91, 1.08, posmod(index * 41, 29) / 28.0)
	model.lod_bias = 1.15
	visual.add_child(model)
	visual.set_meta("canopy_height", model.mesh.get_aabb().end.y * model.scale.y)
	if _culms[id]:
		visual.set_meta("culms", _culms[id])
	return visual
