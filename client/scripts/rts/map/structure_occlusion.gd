extends RefCounted

const SILHOUETTE := preload("res://scenes/maps/character_behind_structure.gdshader")
const BUILDING_STENCIL := 42


static func mark_structure(root: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for model: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if model.mesh == null:
			continue
		if model.material_override != null:
			model.material_override = _stencil_material(model.material_override)
			continue
		for index in model.mesh.get_surface_count():
			model.set_surface_override_material(index, _stencil_material(model.get_active_material(index)))


static func reveal_character(model: Node3D) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or mesh.mesh.get_surface_count() == 0:
			continue
		var source := mesh.get_active_material(0) as BaseMaterial3D
		var overlay := ShaderMaterial.new()
		overlay.shader = SILHOUETTE
		overlay.render_priority = 1
		if source != null:
			if source.albedo_texture != null:
				overlay.set_shader_parameter("character_texture", source.albedo_texture)
			overlay.set_shader_parameter("character_color", source.albedo_color)
			if source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
				overlay.set_shader_parameter("alpha_cutoff", source.alpha_scissor_threshold)
		mesh.material_overlay = overlay


static func _stencil_material(source: Material) -> Material:
	if source != null and not source is BaseMaterial3D:
		return source
	var material := StandardMaterial3D.new() if source == null else source.duplicate() as BaseMaterial3D
	material.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
	material.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
	material.stencil_reference = BUILDING_STENCIL
	return material
