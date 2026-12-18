extends Node
## Render eligible character surfaces together, with ordinary depth testing, before
## mixing them into a particular building's visible pixels.

const MATERIAL := preload("res://scenes/maps/multi03_occlusion.gdshader")
const MASKS_PATH := "res://data/mvp/multi03_occlusion.json"
var masks: Dictionary
var game: RtsMatch
var passes: Dictionary = {}
var enabled := true


static func covers_cell(mask: Dictionary, anchor: Vector2i, unit: Vector2i) -> bool:
	if mask.is_empty():
		return false
	var offset: Array = mask.origin_offset
	var at := unit - anchor - Vector2i(int(offset[0]), int(offset[1]))
	var rows: Array = mask.rows
	return at.y >= 0 and at.y < rows.size() and at.x >= 0 \
			and at.x < String(rows[at.y]).length() and String(rows[at.y])[at.x] == "#"


func _ready() -> void:
	game = get_parent() as RtsMatch
	masks = JSON.parse_string(FileAccess.get_file_as_string(MASKS_PATH))
	process_priority = 100
	set_process(DisplayServer.get_name() != "headless")


func _process(_delta: float) -> void:
	var region := game.maps[game.active_map]
	var camera := game.camera()
	var layer_masks := {}
	var listed := {}
	for id: int in passes.keys():
		var previous := instance_from_id(id) as RtsStructure
		if not is_instance_valid(previous) or previous.destroyed or not game.structures.has(previous):
			_release(id)
	for structure: RtsStructure in game.structures:
		if not is_instance_valid(structure):
			continue
		var id := structure.get_instance_id()
		var eligible := []
		if enabled and structure.is_visible_in_tree() and structure.map_index == game.active_map and structure.is_complete():
			var key := str(String(structure.data.model_id).trim_prefix("MODEL-").to_int())
			var mask: Dictionary = masks.get(key, {})
			var anchor := region.world_to_cell(structure.position)
			for unit in game.units:
				if is_instance_valid(unit) and unit.alive and not unit.indoors and unit.is_visible_in_tree() \
						and unit.map_index == structure.map_index \
						and ((unit.delivery_target == structure and structure.kind == "arch" and unit.position.distance_squared_to(structure.position) < 100.0) \
							or covers_cell(mask, anchor, region.world_to_cell(unit.position))) \
						and (listed.has(unit) or listed.size() < 49):
					eligible.append(unit)
					listed[unit] = true
		if eligible.is_empty():
			if passes.has(id):
				_disable(passes[id])
			continue
		if not passes.has(id):
			# Multi03 has two static buildings. Each capture gets a dedicated camera layer.
			var layer := _free_layer()
			if layer == 0:
				continue
			passes[id] = _make_pass(structure, layer, region)
		var capture: Dictionary = passes[id]
		_sync_camera(capture, camera)
		for unit: RtsUnit in eligible:
			layer_masks[unit] = int(layer_masks.get(unit, 0)) | int(capture.layer)
	for unit in game.units:
		if is_instance_valid(unit):
			unit.set_occlusion_capture_layers(int(layer_masks.get(unit, 0)))


func _free_layer() -> int:
	var occupied := 1
	for capture: Dictionary in passes.values():
		occupied |= int(capture.layer)
	for index in range(1, 20):
		if (occupied & (1 << index)) == 0:
			return 1 << index
	return 0


func _release(id: int) -> void:
	var capture: Dictionary = passes[id]
	if is_instance_valid(capture.view):
		_disable(capture)
		capture.view.queue_free()
	passes.erase(id)


func _exit_tree() -> void:
	for id: int in passes.keys():
		_release(id)


func _make_pass(building: RtsStructure, layer: int, region: Node3D) -> Dictionary:
	var view := SubViewport.new()
	view.transparent_bg = true
	view.handle_input_locally = false
	view.world_3d = region.get_world_3d()
	region.get_viewport().add_child(view)
	var camera := Camera3D.new()
	camera.cull_mask = layer
	view.add_child(camera)
	camera.current = true
	var material := ShaderMaterial.new()
	material.shader = MATERIAL
	material.render_priority = 1
	material.set_shader_parameter("units_image", view.get_texture())
	if building.kind == "arch":
		material.set_shader_parameter("unit_visibility", 0.78)
	var meshes := building._model.find_children("*", "MeshInstance3D", true, false)
	# Include a mesh used as the model root as well as all its descendants.
	if building._model is MeshInstance3D:
		meshes.append(building._model)
	return {"view": view, "camera": camera, "meshes": meshes, "material": material,
			"layer": layer, "active": false}


func _sync_camera(capture: Dictionary, main: Camera3D) -> void:
	var view: SubViewport = capture.view
	var camera: Camera3D = capture.camera
	var main_view := main.get_viewport()
	view.size = Vector2i(main_view.get_visible_rect().size)
	view.msaa_3d = main_view.msaa_3d
	camera.global_transform = main.global_transform
	camera.projection = main.projection
	camera.keep_aspect = main.keep_aspect
	camera.size = main.size
	camera.fov = main.fov
	camera.frustum_offset = main.frustum_offset
	camera.h_offset = main.h_offset
	camera.v_offset = main.v_offset
	camera.near = main.near
	camera.far = main.far
	if not capture.active:
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for mesh: MeshInstance3D in capture.meshes:
			mesh.material_overlay = capture.material
		capture.active = true


func _disable(capture: Dictionary) -> void:
	if capture.active:
		capture.view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		for mesh: MeshInstance3D in capture.meshes:
			if is_instance_valid(mesh):
				mesh.material_overlay = null
		capture.active = false
