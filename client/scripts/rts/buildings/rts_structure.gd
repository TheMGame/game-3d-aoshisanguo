class_name RtsStructure
extends Node3D

const FarmWater := preload("res://scripts/rts/buildings/farm_water.gd")
const Kiln := preload("res://scripts/rts/buildings/workshop_kiln.gd")
const Occlusion := preload("res://scripts/rts/map/structure_occlusion.gd")
const SimRules := preload("res://scripts/sim/sim_rules.gd")
const InnLanterns := preload("res://scripts/rts/buildings/inn_lanterns.gd")
const AcademyLights := preload("res://scripts/rts/buildings/academy_lights.gd")
const Drills := preload("res://scripts/rts/buildings/barracks_drills.gd")
const EliteDrills := preload("res://scripts/rts/buildings/elite_drills.gd")
const STAGE_COUNT := 3

var kind: String
var side: int
var map_index: int
var data: Dictionary
# The fit box preserves asset scale and pivot. Non-rectangular foundations use areas.
var occupied: Rect2i
var model_bounds: AABB
var areas: Array[Rect2i] = []
var progress := 0.0
var health := 1.0
var destroyed := false
var queue: Array[Dictionary] = []
var repeat_recruit := false
var inn_guests: Array[int] = []
var inn_hired := false
var incense := 90
var dock_cell := Vector2i(-1, -1)
var pier: Node3D
var rally := Vector3.INF
var default_rally := Vector3.INF
var rally_target: Node3D
var food_stock := 0
var wine_stock := 0
var reserved_jobs: Dictionary = {}
var facility_started := false
var capture := 0.0
var villagers := 500
var local_morale := 90
var merchant_block_until := 0
var local_order := 77
var village_hits := 0
var tax_rate := 30
var plots: Array[Dictionary] = []
var entrance: RtsBuildingAccess
var preview_access_bounds := Rect2i()
var _attack_edges: Array[Rect2] = []
var _village_aims: Dictionary[Vector2i, Vector3] = {}
var _inn_lights: Node3D
var _academy_lights: Node3D
var _temple_lights: Array[OmniLight3D] = []
var farm_water: FarmWater
var chimney: Kiln
var drills: Drills
var elite_drills: EliteDrills
var _model: Node3D
var _foundation: Node3D
var _frame: Node3D
var _model_size := Vector3.ZERO
var _frame_size := Vector3.ZERO
var _shown_stage := -1
static var _fitted_bounds := {}


static func scene_path(definition: Dictionary, stage := -1) -> String:
	var asset: String = definition.asset
	if stage < 0:
		return definition.get("scene", "res://assets/buildings/%s/%s.glb" % [asset, asset])
	return "res://assets/buildings/%s/%s_stage_%d.glb" % [asset, asset, stage]


static func preview_material(original: BaseMaterial3D) -> StandardMaterial3D:
	# Keep the authored surface texture. Only the preview owns this tint.
	var ghost := StandardMaterial3D.new()
	if original != null:
		ghost.albedo_texture = original.albedo_texture
		ghost.cull_mode = original.cull_mode
	ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	ghost.roughness = 0.9
	return ghost


static func prepare_construction(building_kind: String, definition: Dictionary) -> Array[Material]:
	# Run the same fit and picking steps as a placed site, off the scene tree.
	# Bounds are cached by path and the shared meshes own their picking indices.
	var site := RtsStructure.new()
	site.configure(building_kind, 0, 0, definition, false)
	# Keep the stencil and translucent shader variants alive after freeing the site.
	var materials: Array[Material] = []
	if DisplayServer.get_name() != "headless":
		for mesh: MeshInstance3D in site.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh == null:
				continue
			for surface in mesh.mesh.get_surface_count():
				var material := mesh.get_active_material(surface)
				materials.append(material)
				var ghost := preview_material(material as BaseMaterial3D)
				# The renderer otherwise creates this variant on the first mesh override.
				ghost.get_rid()
				materials.append(ghost)
	for stage in range(1, STAGE_COUNT):
		site._show_stage(stage)
	if building_kind == "farm":
		# Build the shared wheat mesh and the picking indices for both plots.
		# This detached site never reserves land or charges the player's stock.
		site.add_plot("grain", Rect2i(Vector2i.ZERO, RtsRegion.FIELD_SIZE), Vector3.ZERO)
		site.add_plot("meat", Rect2i(0, 0, 7, 7), Vector3.ZERO)
	site.queue_free()
	return materials


func configure(building_kind: String, team: int, region: int, definition: Dictionary, complete: bool, preview := false) -> void:
	kind = building_kind
	side = team
	map_index = region
	data = definition
	health = float(data.hp)
	progress = 1.0 if complete else 0.0
	var asset: String = data.asset
	var path := scene_path(definition)
	if definition.has("model_id") and (asset.is_empty() or not ResourceLoader.exists(path)):
		_model = preload("res://scripts/rts/map/source_placeholder.gd").make(data.label)
	elif asset.is_empty():
		_model = _placeholder_model()
	else:
		_model = (load(path) as PackedScene).instantiate() as Node3D
		var yaw := float(data.get("yaw_degrees", 45.0 if asset == "farm" else -45.0))
		_model_size = _fit_visual(_model, yaw, asset == "farm")
		if asset == "farm" and not preview:
			farm_water = FarmWater.new(_model)
		if asset == "workshop_yard" and not preview:
			_chimney_smoke()
		if asset == "inn" and not preview:
			_inn_lights = InnLanterns.attach(_model)
		if asset == "academy" and not preview:
			_academy_lights = AcademyLights.attach(_model)
		if asset in Drills.TROOPS and not preview:
			drills = Drills.new(asset)
			_model.add_child(drills)
		if asset == "elite_barracks" and not preview:
			elite_drills = EliteDrills.new()
			_model.add_child(elite_drills)
	add_child(_model)
	if asset == "barracks" and kind in ["spear_barracks", "bow_barracks"]:
		var rack := Node3D.new()
		_model.add_child(rack)
		rack.transform = _model.transform.affine_inverse() * Transform3D(Basis.IDENTITY, Vector3(0, 0, 3.7))
		if kind == "spear_barracks":
			for n in 5:
				var x := n * 0.45 - 0.9
				_box(rack, Vector3(x, 1.05, 0), Vector3(0.12, 2.1, 0.12), Color("#95734b"))
				_box(rack, Vector3(x, 2.18, 0), Vector3(0.18, 0.42, 0.12), Color("#aab3b2"))
		else:
			for x: float in [-1.1, 1.1]:
				_box(rack, Vector3(x, 0.6, 0), Vector3(0.16, 1.2, 0.16), Color("#6f573a"))
				_box(rack, Vector3(x, 1.3, 0), Vector3(1.1, 1.1, 0.23), Color("#b29b67"))
				_box(rack, Vector3(x, 1.3, 0.16), Vector3(0.38, 0.38, 0.1), Color("#864f3d"))
	if not complete:
		_make_construction()
	if not preview:
		Occlusion.prepare_picking(_model)
		Occlusion.mark_structure(self)
	_update_visuals()


# Unit reveal temporarily owns material_overlay. Keep faction trim on the
# building's own surface, reusing the stencil override when one exists.
static func _set_faction_trim(mesh: MeshInstance3D, surface: int, trim: ShaderMaterial) -> void:
	var base := mesh.get_surface_override_material(surface)
	if base == null:
		var source := mesh.get_active_material(surface)
		base = source.duplicate() as Material if source != null else StandardMaterial3D.new()
		mesh.set_surface_override_material(surface, base)
	base.next_pass = trim


func apply_faction(color: Color) -> void:
	if kind == "village":
		for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
			var cloth := mesh.get_active_material(0) as BaseMaterial3D
			if cloth == null or cloth.albedo_texture == null:
				continue
			if side < 0:
				_set_faction_trim(mesh, 0, null)
				continue
			var border := ShaderMaterial.new()
			border.shader = preload("res://scripts/rts/buildings/village_trim.gdshader")
			border.set_shader_parameter("fabric", cloth.albedo_texture)
			border.set_shader_parameter("faction", color)
			_set_faction_trim(mesh, 0, border)
		return
	# Normalized eave heights are specific to these GLBs. Do not recolor the
	# entire texture atlas or mutate a shared surface used by another city.
	var levels := {"arch": Vector3(0.34, 0.48, 0.77), "office": Vector3(0.61, -1.0, -1.0),
			"house": Vector3(0.476, -1.0, -1.0), "warehouse": Vector3(0.27, 0.57, -1.0),
			"workshop": Vector3.ZERO}
	if not levels.has(kind):
		return
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		var trim := ShaderMaterial.new()
		trim.shader = preload("res://scripts/rts/buildings/faction_trim.gdshader")
		trim.set_shader_parameter("height_limits", Vector2(mesh.get_aabb().position.y, mesh.get_aabb().size.y))
		trim.set_shader_parameter("trim", levels[kind])
		trim.set_shader_parameter("faction", color)
		if kind == "workshop":
			var cloth := mesh.get_active_material(0) as BaseMaterial3D
			if cloth == null or cloth.albedo_texture == null:
				continue
			trim.set_shader_parameter("workshop", true)
			trim.set_shader_parameter("fabric", cloth.albedo_texture)
		for surface in mesh.mesh.get_surface_count():
			_set_faction_trim(mesh, surface, trim)


const WORKSHOP_STATIONS := [Vector3(-0.197, 0, -0.303), Vector3(0.067, 0, -0.002),
		Vector3(-0.115, 0, -0.398), Vector3(0.054, 0, -0.40), Vector3(0.163, 0, -0.293)]


func facility_running() -> bool:
	# 43af00 / 44d220 activate the building when the first worker reaches
	# its door. A blank job is garrisoned, explicit rest is a local pause.
	if facility_started:
		for worker: RtsUnit in reserved_jobs:
			if not worker.resting or reserved_jobs[worker] == "":
				return true
	return false


func workshop_spot(slot: int) -> Vector3:
	return _model.to_global(WORKSHOP_STATIONS[slot])


func _chimney_smoke() -> void:
	chimney = Kiln.new()
	_model.add_child(chimney)


func advance_kiln(delta: float, running: bool) -> void:
	if chimney != null:
		chimney.advance(delta, running)


func set_inn_lit(lit: bool) -> void:
	if _inn_lights != null:
		_inn_lights.visible = lit and is_complete()


func set_temple_stage(stage: int) -> void:
	# 4239E0 adds one illuminated storey per quarter. Local positions follow temple.glb.
	if stage > 0 and _temple_lights.is_empty() and is_instance_valid(_model):
		for i in 4:
			var light := OmniLight3D.new()
			light.position = Vector3(-0.025 + 0.006 * i, 0.19 + 0.093 * i, 0.062 - 0.007 * i)
			light.light_color = Color("#ffbe53")
			light.light_energy = 1.4
			light.omni_range = _model.scale.x * 0.125
			light.omni_attenuation = 0.65
			_model.add_child(light)
			_temple_lights.append(light)
	for i in _temple_lights.size():
		_temple_lights[i].visible = i < stage and is_complete()


func set_academy_working(working: bool) -> void:
	if _academy_lights != null:
		_academy_lights.visible = working and is_complete()


func _fit_visual(model: Node3D, yaw: float, submerged_wheel := false, width_limit := INF) -> Vector3:
	var angle := deg_to_rad(yaw)
	var rotation_transform := Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)
	var bounds: AABB
	var margin := float(data.get("display_scale", 1.0))
	if data.get("staged_construction", false):
		# Rotating a mesh AABB includes empty corners. Fit the actual rotated vertices once per GLB.
		var key := "%s/%s" % [model.scene_file_path, yaw]
		if not _fitted_bounds.has(key):
			_fitted_bounds[key] = _vertex_bounds(model, rotation_transform)
		bounds = _fitted_bounds[key]
		margin = 0.98
	else:
		bounds = _mesh_bounds(model, rotation_transform)
	var factor := margin * minf(float(data.footprint[0]) / bounds.size.x, float(data.footprint[1]) / bounds.size.z)
	# The farm and workshop include a deep yard. Fitting the entire model
	# inside the short side of the grid box made the workers tower over it.
	# Use the frontal silhouette at the city camera's 30 degree pitch.
	if model == _model and data.has("city_height"):
		var key := "%s/%s/city" % [model.scene_file_path, yaw]
		if not _fitted_bounds.has(key):
			var tilt := Transform3D(Basis(Vector3.RIGHT, PI / 6.0), Vector3.ZERO)
			_fitted_bounds[key] = _vertex_bounds(model, tilt * rotation_transform)
		factor = float(data.city_height) / _fitted_bounds[key].size.y
	factor = minf(factor, width_limit / bounds.size.x)
	var bottom := 0.0 if submerged_wheel else bounds.position.y
	model.rotation.y = angle
	model.scale = Vector3.ONE * factor
	model.position = -Vector3(bounds.get_center().x, bottom, bounds.get_center().z) * factor
	return bounds.size * factor


func _vertex_bounds(node: Node3D, parent_transform: Transform3D) -> AABB:
	var local := parent_transform * node.transform
	var bounds := AABB()
	if node is MeshInstance3D and node.mesh != null:
		for i in node.mesh.get_surface_count():
			var points: PackedVector3Array = node.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			if not points.is_empty():
				var surface := AABB(local * points[0], Vector3.ZERO)
				for point in points:
					surface = surface.expand(local * point)
				bounds = bounds.merge(surface) if bounds.has_surface() else surface
	for child in node.get_children():
		if child is Node3D:
			var part := _vertex_bounds(child, local)
			if part.has_surface():
				bounds = bounds.merge(part) if bounds.has_surface() else part
	return bounds


func _mesh_bounds(node: Node3D, parent_transform: Transform3D) -> AABB:
	var transform_3d := parent_transform * node.transform
	var bounds := AABB()
	if node is MeshInstance3D and node.mesh != null:
		bounds = transform_3d * node.get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var child_bounds := _mesh_bounds(child, transform_3d)
			if child_bounds.has_surface():
				bounds = bounds.merge(child_bounds) if bounds.has_surface() else child_bounds
	return bounds


func open_entrance(add_paving := true) -> void:
	entrance = RtsBuildingAccess.new(kind, transform * _model.transform)
	_attack_edges.clear()
	for z in range(occupied.position.y, occupied.end.y):
		for x in range(occupied.position.x, occupied.end.x):
			var sample := Vector3(x + 0.5, position.y, z + 0.5)
			if not entrance.blocks_ground(sample):
				continue
			for step in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
				if not entrance.blocks_ground(sample + step):
					_attack_edges.append(Rect2(x, z, 1, 1))
					break
	if kind == "arch" and add_paving:
		_add_entry_paving()


func _add_entry_paving() -> void:
	var region := get_parent() as RtsRegion
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stone := _material(Color("#a39c89"))
	stone.albedo_texture = preload("res://assets/environment/terrain/gravel_albedo_height.png")
	stone.vertex_color_use_as_albedo = true
	surface.set_material(stone)
	var pattern := RandomNumberGenerator.new()
	pattern.seed = 1025
	var paving_origin := RtsBuildingAccess.ARCH_PAVING.position
	for row in 15:
		var x := paving_origin.x + row * 0.033
		for column in 6:
			var z := paving_origin.y + column * 0.041 + (0.010 if row % 2 == 0 else 0.0)
			var tone := pattern.randf_range(0.84, 1.09)
			var corners: Array[Vector2] = [
				Vector2(x, z), Vector2(x + 0.030, z), Vector2(x + 0.030, z + 0.038), Vector2(x, z + 0.038)
			]
			for vertex in [0, 1, 2, 0, 2, 3]:
				var point := corners[vertex]
				var local := Vector3(point.x, 0, point.y)
				var floor_point := region.ground_position(entrance.model_to_world * local)
				surface.set_color(Color(tone, tone, tone))
				surface.set_uv(point * 8.0)
				surface.set_normal(Vector3.UP)
				surface.add_vertex(to_local(floor_point + Vector3.UP * 0.045))
	var paving := MeshInstance3D.new()
	paving.name = "EntryPaving"
	paving.mesh = surface.commit()
	paving.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(paving)


static func footprint_count(runs: Array[Rect2i]) -> int:
	var count := 0
	for run in runs:
		count += run.get_area()
	return count


func foundation_bounds() -> Rect2i:
	if areas.is_empty():
		return occupied
	var bounds := areas[0]
	for run in areas:
		bounds = bounds.merge(run)
	return bounds


func covers(area: Rect2i) -> bool:
	if areas.is_empty():
		return occupied.intersects(area)
	for run in areas:
		if run.intersects(area):
			return true
	return false


func is_complete() -> bool:
	return progress >= 1.0 and not destroyed


func is_barracks() -> bool:
	return kind == "elite_barracks" or data.has("trains")


func attack_point(origin: Vector3) -> Vector3:
	if kind == "village" and not areas.is_empty():
		# MODEL-145's 14 x 10 box includes roads and several rows of empty
		# ground. Even the solid movement mask extends past the stalls.
		var cell := Vector2i(floori(origin.x), floori(origin.z))
		if origin.x == cell.x + 0.5 and origin.z == cell.y + 0.5 and occupied.grow(1).has_point(cell):
			if not _village_aims.has(cell):
				_village_aims[cell] = _village_surface(origin)
			return _village_aims[cell]
		return _village_surface(origin)
	var flat := Vector2(origin.x, origin.z)
	var edge := Rect2(occupied).grow(-0.06)
	var closest := flat.clamp(edge.position, edge.end)
	var best := INF
	for cell in _attack_edges:
		var inner := cell.grow(-0.06)
		var candidate := flat.clamp(inner.position, inner.end)
		var distance := flat.distance_squared_to(candidate)
		if distance < best:
			best = distance
			closest = candidate
	return Vector3(closest.x, position.y + 0.95, closest.y)


func _village_surface(origin: Vector3) -> Vector3:
	# Trace at weapon height towards the houses, including from the open
	# street. Use the mesh index even when the player is on a different map.
	var start := Vector3(origin.x, position.y + 0.8, origin.z)
	var inward := (position + model_bounds.get_center() - start).slide(Vector3.UP).normalized()
	if inward.is_zero_approx():
		inward = Vector3.FORWARD
	var point := Vector3.INF
	var best := INF
	for angle in [0.0, PI / 6, -PI / 6, PI / 3, -PI / 3]:
		var ray := inward.rotated(Vector3.UP, angle)
		var distance := Occlusion.surface_distance(_model, start, ray, false)
		if distance > 0.15 and distance < best:
			best = distance
			point = start + ray * distance
	return point


func ray_hit_distance(origin: Vector3, direction: Vector3) -> float:
	return Occlusion.surface_distance(self, origin, direction)


## Fill gaps between the current stage's scaffolds or the workshop's buildings.
## This is a mouse target only. The irregular path and placement mask stays intact.
func work_hit_distance(origin: Vector3, direction: Vector3, ground: Vector3) -> float:
	if is_complete() and kind != "workshop":
		return INF
	# The model sits at the centre of the fit box, offset from the order anchor.
	var center := Rect2(occupied).get_center()
	var extent := _model_size if is_complete() else _frame_size
	var low := Vector3(center.x - extent.x * 0.5, global_position.y, center.y - extent.z * 0.5)
	var hit: Variant = AABB(low, extent).grow(0.02).intersects_ray(origin, direction)
	if hit is Vector3:
		return origin.distance_to(hit)
	# Include the entire ground plot, even when only a few posts are visible.
	if Rect2(occupied).has_point(Vector2(ground.x, ground.z)):
		return origin.distance_to(ground)
	return INF


func advance_work(seconds: float) -> bool:
	if is_complete():
		return false
	progress = minf(1.0, progress + seconds / float(data.seconds))
	_update_visuals()
	return progress >= 1.0


func sync_construction_damage() -> void:
	if is_complete() or destroyed or not data.get("staged_construction", false):
		return
	progress = clampf(health / float(data.hp), 0.0, 1.0)
	_update_visuals()


func construction_stage() -> int:
	var max_hp := maxi(1, int(data.get("hp", 100)))
	var cur_hp := int(round(progress * float(max_hp)))
	return SimRules.building_construction_stage(not is_complete(), cur_hp, max_hp, STAGE_COUNT - 1)


func _update_visuals() -> void:
	var stage := construction_stage()
	if data.get("staged_construction", false):
		_model.visible = is_complete()
		if _foundation != null:
			_foundation.visible = not destroyed and not is_complete()
			_show_stage(stage if _foundation.visible else -1)
		return
	_model.visible = (stage >= 2 or is_complete()) and not destroyed
	if _foundation != null:
		_foundation.visible = progress < 1.0 and not destroyed
		_frame.visible = stage >= 1


func _make_construction() -> void:
	var size: Array = data.footprint
	var half := Vector2(float(size[0]), float(size[1])) * 0.43
	_foundation = Node3D.new()
	add_child(_foundation)
	if data.get("staged_construction", false):
		return
	_box(_foundation, Vector3(0, 0.07, 0), Vector3(2 * half.x, 0.14, 2 * half.y), Color("#917550"))
	_box(_foundation, Vector3(-half.x * 0.55, 0.27, half.y * 0.57), Vector3(1.25, 0.42, 0.75), Color("#60442e"))
	_frame = Node3D.new()
	_foundation.add_child(_frame)
	for x: float in [-half.x, half.x]:
		for z: float in [-half.y, half.y]:
			_box(_frame, Vector3(x, 1.35, z), Vector3(0.18, 2.7, 0.18), Color("#a98255"))
		_box(_frame, Vector3(x, 2.25, 0), Vector3(0.15, 0.17, 2 * half.y), Color("#c29b69"))
	for z: float in [-half.y, half.y]:
		_box(_frame, Vector3(0, 2.25, z), Vector3(2 * half.x, 0.17, 0.15), Color("#c29b69"))


func _show_stage(stage: int) -> void:
	if stage == _shown_stage:
		return
	_shown_stage = stage
	if _frame != null:
		# Detach now, but keep materials alive until the renderer finishes this frame.
		_foundation.remove_child(_frame)
		_frame.queue_free()
		_frame = null
	if stage < 0:
		return
	var path := scene_path(data, stage)
	if ResourceLoader.exists(path, "PackedScene"):
		_frame = (load(path) as PackedScene).instantiate() as Node3D
		# Independently authored stages have different depths. Keep their projected
		# widths consistent without stretching the mesh or moving the site center.
		var width := float(data.stage_widths[stage]) if data.has("stage_widths") else INF
		_frame_size = _fit_visual(_frame, 45.0, false, width)
	else:
		_frame = Node3D.new()
		_frame.name = "ConstructionCube"
		var edge := minf(data.footprint[0], data.footprint[1]) * (0.23 + stage * 0.09)
		_frame_size = Vector3.ONE * edge
		_box(_frame, Vector3.UP * edge * 0.5, _frame_size, Color("#ae8052"))
	Occlusion.prepare_picking(_frame)
	Occlusion.mark_structure(_frame)
	_foundation.add_child(_frame)


func _placeholder_model() -> Node3D:
	var root := Node3D.new()
	match kind:
		"gate":
			for z in range(-2, 3):
				_box(root, Vector3(0, 1.64, z * 0.91), Vector3(0.7, 3.28, 0.88), Color("#73472b"))
			for y: float in [0.7, 2.6]:
				_box(root, Vector3(0.44, y, 0), Vector3(0.19, 0.27, 4.55), Color("#3d322a"))
		"village":
			for at: Vector3 in [Vector3(-1.25, 0, 0), Vector3(1.3, 0, -1), Vector3(0.9, 0, 1.5)]:
				_box(root, at + Vector3.UP * 0.65, Vector3(2.0, 1.3, 1.6), Color("#b29866"))
				var roof := MeshInstance3D.new()
				var thatch := PrismMesh.new()
				thatch.size = Vector3(2.5, 1.1, 2.1)
				roof.mesh = thatch
				roof.position = at + Vector3.UP * 1.82
				roof.material_override = _material(Color("#816b41"))
				root.add_child(roof)
		"camp":
			var tent := MeshInstance3D.new()
			var profile := PrismMesh.new()
			profile.size = Vector3(4.7, 2.4, 4.4)
			tent.mesh = profile
			tent.position.y = 1.2
			tent.material_override = _material(Color("#ccb586"))
			root.add_child(tent)
			_box(root, Vector3(2, 0.39, 2.18), Vector3(1.04, 0.78, 0.84), Color("#735335"))
		_:
			_box(root, Vector3(0, 0.95, -1.7), Vector3(4.2, 1.9, 2.6), Color("#956f51"))
			for tier in 2:
				var width := 4.8 - tier * 1.7
				var y := 1.95 + tier * 0.95
				_box(root, Vector3(0, y, -1.7), Vector3(width, 0.4, width * 0.67), Color("#424845"))
				_box(root, Vector3(0, y + 0.35, -1.7), Vector3(width * 0.55, 0.5, width * 0.42), Color("#79634e"))
			for x: float in [-1.9, 1.9]:
				_box(root, Vector3(x, 1.8, 1.5), Vector3(0.42, 3.6, 0.45), Color("#7f5438"))
			_box(root, Vector3(0, 3.5, 1.5), Vector3(4.8, 0.5, 1.3), Color("#61372a"))
			_box(root, Vector3(0, 3.96, 1.5), Vector3(5.7, 0.5, 2.0), Color("#4a3b32"))
	return root


func add_plot(job: String, cells: Rect2i, center: Vector3) -> void:
	var plot := preload("res://assets/buildings/farm/plots/field_bare.glb").instantiate() as Node3D if job == "grain" else Node3D.new()
	add_child(plot)
	plot.position = center - position
	plot.rotation_degrees.y = 45.0 if job == "grain" else 135.0
	plot.scale = Vector3.ONE * cells.size.x * (0.208 if job == "grain" else 0.20)
	if job == "grain" and cells.size == RtsRegion.FIELD_SIZE:
		# Fit the diagonal ridges to the long field, keeping the stalks upright.
		plot.basis = plot.basis.scaled(Vector3(1.0, 0.85, 0.62))
	var record := {"job": job, "cells": cells, "base": plot}
	preload("res://scripts/rts/economy/production_step.gd").initialize(record)
	if job == "grain":
		var grown := preload("res://assets/buildings/farm/plots/field_mature.glb").instantiate() as Node3D
		add_child(grown)
		grown.transform = plot.transform
		var tops := grown.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var straw := tops.get_active_material(0) as StandardMaterial3D
		var growth := ShaderMaterial.new()
		growth.shader = preload("res://scripts/rts/buildings/crop_growth.gdshader")
		growth.set_shader_parameter("straw", straw.albedo_texture)
		tops.material_override = growth
		tops.add_child(preload("res://scripts/rts/buildings/wheat_rows.gd").make(growth))
		Occlusion.prepare_picking(grown)
		grown.hide()
		record.grown = grown
		record.growth = growth
	else:
		record.yard = preload("res://scripts/rts/buildings/pig_yard.gd").new(plot)
	Occlusion.prepare_picking(plot)
	plots.append(record)


func crop_progress(index: int, progress: float, fallow_steps_left := -1) -> void:
	if index < 0 or index >= plots.size() or not plots[index].has("grown"):
		return
	var plot := plots[index]
	# 428a60 retains the third green stage from growth 36 through 60.
	# Mature rows stay intact until the last grain is collected.
	var stage := 4 if progress >= 1.0 else clampi(floori(progress * 61.0 / 12.0), 0, 3)
	if fallow_steps_left >= 0:
		stage = 5 if fallow_steps_left >= 2000 else 6
	if plot.get("crop_stage", -1) == stage:
		return
	plot.crop_stage = stage
	plot.base.visible = stage <= 4
	plot.grown.visible = stage > 0
	plot.growth.set_shader_parameter("stage", stage)
	plot.growth.set_shader_parameter("patch_seed", float(plot.cells.position.x * 11 + plot.cells.position.y * 7))


func _box(parent: Node3D, point: Vector3, dimensions: Vector3, color: Color) -> void:
	var shape := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	shape.mesh = mesh
	shape.position = point
	shape.material_override = _material(color)
	parent.add_child(shape)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material
