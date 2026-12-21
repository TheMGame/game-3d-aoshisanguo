extends Node
## Render eligible character surfaces together, with ordinary depth testing, before
## mixing them into a particular building's visible pixels.

const MATERIAL := preload("res://scenes/maps/multi03_occlusion.gdshader")
const MASKS_PATH := "res://data/mvp/multi03_occlusion.json"
const CAPTURE_TILE := 64
const RAMP_OPACITY := 0.56
var masks: Dictionary
var game: RtsMatch
var passes: Dictionary = {}
var _ramp := {}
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
	if not enabled and passes.is_empty() and _ramp.is_empty():
		return
	var region := game.maps[game.active_map]
	var camera := game.camera()
	var screen := Vector2i(camera.get_viewport().get_visible_rect().size)
	if screen.x < 2 or screen.y < 2:
		return
	var pixels_per_unit := (screen.y if camera.keep_aspect == Camera3D.KEEP_HEIGHT else screen.x) / camera.size
	var cells: Dictionary[RtsUnit, Vector2i] = {}
	var layer_masks := {}
	var ramp_rect := Rect2()
	if enabled:
		for unit in game.units:
			if is_instance_valid(unit) and unit.map_index == game.active_map and unit.alive and not unit.indoors and unit.is_visible_in_tree():
				if unit.wall_lane >= 0 and not unit.on_wall():
					# Include the horse, carried weapon and cart bow as they turn.
					var center := camera.unproject_position(unit.global_position + Vector3.UP * unit.display_scale)
					var radius := 2.4 * unit.display_scale * pixels_per_unit
					var bounds := Rect2(center, Vector2.ZERO).grow(radius)
					if bounds.intersects(Rect2(Vector2.ZERO, Vector2(screen))):
						ramp_rect = ramp_rect.merge(bounds) if ramp_rect.has_area() else bounds
						layer_masks[unit] = RtsUnit.RAMP_LAYER
					continue
				cells[unit] = region.world_to_cell(unit.position)
	_sync_ramp(region, camera, screen, ramp_rect, pixels_per_unit)
	var targets := {}
	var listed: Dictionary[RtsUnit, bool] = {}
	for structure in game.structures:
		if cells.is_empty():
			break
		if not is_instance_valid(structure) or structure.map_index != game.active_map \
				or not structure.is_complete() or not structure.is_visible_in_tree():
			continue
		var rect := _capture_rect(structure, camera, screen, pixels_per_unit)
		if not rect.has_area():
			continue
		var key := str(String(structure.data.model_id).trim_prefix("MODEL-").to_int())
		var mask: Dictionary = masks.get(key, {})
		var anchor := region.world_to_cell(structure.position)
		var eligible: Array[RtsUnit] = []
		for unit in cells:
			if listed.size() >= 49 and not listed.has(unit):
				continue
			if (structure.kind == "arch" and unit.delivery_target == structure and unit.position.distance_squared_to(structure.position) < 100.0) \
					or covers_cell(mask, anchor, cells[unit]):
				eligible.append(unit)
				listed[unit] = true
		if not eligible.is_empty():
			targets[structure.get_instance_id()] = {"building": structure, "rect": rect, "units": eligible}
	# Free unused render buffers and layers before assigning any new ones.
	for id: int in passes.keys():
		if not targets.has(id):
			_release(id)
	for id: int in targets:
		var target: Dictionary = targets[id]
		if not passes.has(id):
			var layer := _free_layer()
			if layer == 0:
				continue
			passes[id] = _make_pass(target.building, layer, region)
		var capture: Dictionary = passes[id]
		_sync_camera(capture, camera, screen, target.rect, pixels_per_unit)
		for unit: RtsUnit in target.units:
			layer_masks[unit] = int(layer_masks.get(unit, 0)) | int(capture.layer)
	for unit in game.units:
		if is_instance_valid(unit):
			unit.set_occlusion_capture_layers(int(layer_masks.get(unit, 0)))


# Match the main camera's pixel grid. Size the texture from the whole building
# so that panning it across the edge of the screen never resizes the viewport.
static func _capture_rect(building: RtsStructure, camera: Camera3D, screen: Vector2i, pixels_per_unit: float) -> Rect2i:
	var frame := Rect2i(Vector2i.ZERO, screen)
	if camera.projection != Camera3D.PROJECTION_ORTHOGONAL or not building.model_bounds.has_surface():
		return frame
	var world := building.global_transform * building.model_bounds
	var bounds := camera.get_camera_transform().affine_inverse() * world
	var center := camera.unproject_position(world.get_center())
	var size := Vector2(bounds.size.x, bounds.size.y) * pixels_per_unit + Vector2.ONE * 4.0
	if not Rect2(center - size * 0.5, size).intersects(Rect2(frame)):
		return Rect2i()
	return _crop(center, size, screen)


static func _crop(center: Vector2, size: Vector2, screen: Vector2i) -> Rect2i:
	var extent := (Vector2i((size / CAPTURE_TILE).ceil()) * CAPTURE_TILE).min(screen)
	var origin := Vector2i((center - Vector2(extent) * 0.5).round()).clamp(Vector2i.ZERO, screen - extent)
	return Rect2i(origin, extent)


func _free_layer() -> int:
	var occupied := 1 | RtsUnit.RAMP_LAYER
	for capture: Dictionary in passes.values():
		occupied |= int(capture.layer)
	for index in range(1, 20):
		if (occupied & (1 << index)) == 0:
			return 1 << index
	return 0


func _release(id: int) -> void:
	var capture: Dictionary = passes[id]
	for mesh in capture.overlays:
		if is_instance_valid(mesh) and mesh.material_overlay == capture.material:
			mesh.material_overlay = capture.overlays[mesh]
	if is_instance_valid(capture.view):
		capture.view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		capture.view.queue_free()
	passes.erase(id)


func _exit_tree() -> void:
	_release_ramp()
	for id: int in passes.keys():
		_release(id)


func _make_capture(layer: int, region: Node3D) -> Dictionary:
	var view := SubViewport.new()
	view.transparent_bg = true
	view.handle_input_locally = false
	view.world_3d = region.get_world_3d()
	region.get_viewport().add_child(view)
	var camera := Camera3D.new()
	camera.cull_mask = layer
	view.add_child(camera)
	camera.current = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	return {"view": view, "camera": camera, "layer": layer}


# A shared depth-tested image keeps armour and weapons from showing through
# each other. Blend it once over the world, under selection bars and the HUD.
func _sync_ramp(region: Node3D, main: Camera3D, screen: Vector2i, bounds: Rect2, scale: float) -> void:
	if not _ramp.is_empty() and (not bounds.has_area() or _ramp.main != main):
		_release_ramp()
	if not bounds.has_area():
		return
	if _ramp.is_empty():
		_ramp = _make_capture(RtsUnit.RAMP_LAYER, region)
		_ramp.main = main
		_ramp.previous = main.cull_mask & RtsUnit.RAMP_LAYER
		main.cull_mask &= ~RtsUnit.RAMP_LAYER
		var image := TextureRect.new()
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.texture = _ramp.view.get_texture()
		image.self_modulate.a = RAMP_OPACITY
		region.get_viewport().add_child(image)
		_ramp.image = image
	var rect := _crop(bounds.get_center(), bounds.size, screen)
	_sync_camera(_ramp, main, screen, rect, scale)
	_ramp.image.position = rect.position
	_ramp.image.size = rect.size


func _release_ramp() -> void:
	if _ramp.is_empty():
		return
	if is_instance_valid(_ramp.main):
		_ramp.main.cull_mask |= _ramp.previous
	if is_instance_valid(_ramp.image):
		_ramp.image.hide()
		_ramp.image.queue_free()
	if is_instance_valid(_ramp.view):
		_ramp.view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_ramp.view.queue_free()
	_ramp.clear()


func _make_pass(building: RtsStructure, layer: int, region: Node3D) -> Dictionary:
	var capture := _make_capture(layer, region)
	var material := ShaderMaterial.new()
	material.shader = MATERIAL
	material.render_priority = 1
	material.set_shader_parameter("units_image", capture.view.get_texture())
	if building.kind == "arch":
		material.set_shader_parameter("unit_visibility", 0.78)
	var meshes := building._model.find_children("*", "MeshInstance3D", true, false)
	# Include a mesh used as the model root as well as all its descendants.
	if building._model is MeshInstance3D:
		meshes.append(building._model)
	var overlays := {}
	for mesh: MeshInstance3D in meshes:
		overlays[mesh] = mesh.material_overlay
		mesh.material_overlay = material
	capture.overlays = overlays
	capture.material = material
	return capture


func _sync_camera(capture: Dictionary, main: Camera3D, screen: Vector2i, rect: Rect2i, pixels_per_unit: float) -> void:
	var view: SubViewport = capture.view
	var camera: Camera3D = capture.camera
	view.size = rect.size
	view.msaa_3d = main.get_viewport().msaa_3d
	var offset := Vector2(rect.position) + Vector2(rect.size - screen) * 0.5
	camera.global_transform = main.get_camera_transform().translated_local(Vector3(offset.x, -offset.y, 0) / pixels_per_unit)
	if main.projection == Camera3D.PROJECTION_ORTHOGONAL:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.set_orthogonal(rect.size.y / pixels_per_unit, main.near, main.far)
	else:
		camera.keep_aspect = main.keep_aspect
		camera.projection = main.projection
		camera.size = main.size
		camera.fov = main.fov
		camera.frustum_offset = main.frustum_offset
		camera.near = main.near
		camera.far = main.far
	if capture.has("material"):
		var scale := Vector2(screen) / Vector2(rect.size)
		var shift := -Vector2(rect.position) / Vector2(rect.size)
		capture.material.set_shader_parameter("capture_uv", Vector4(scale.x, scale.y, shift.x, shift.y))
