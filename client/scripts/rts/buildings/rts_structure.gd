class_name RtsStructure
extends Node3D

const FarmWater := preload("res://scripts/rts/buildings/farm_water.gd")
const Kiln := preload("res://scripts/rts/buildings/workshop_kiln.gd")
const Occlusion := preload("res://scripts/rts/map/structure_occlusion.gd")
const SimRules := preload("res://scripts/sim/sim_rules.gd")

var kind: String
var side: int
var map_index: int
var data: Dictionary
var occupied: Rect2i
var areas: Array[Rect2i] = []
var progress := 0.0
var health := 1.0
var destroyed := false
var queue: Array[Dictionary] = []
var repeat_recruit := false
var rally := Vector3.INF
var default_rally := Vector3.INF
var rally_target: Node3D
var food_stock := 0
var reserved_jobs: Dictionary = {}
var facility_started := false
var capture := 0.0
var villagers := 500
var tax_rate := 30
var plots: Array[Dictionary] = []
var entrance: RtsBuildingAccess
var preview_access_bounds := Rect2i()
var _attack_edges: Array[Rect2] = []
var _village_flag: MeshInstance3D
var farm_water: FarmWater
var chimney: Kiln
var _model: Node3D
var _foundation: Node3D
var _frame: Node3D
var _shown_stage := -1
static var _fitted_bounds := {}


func configure(building_kind: String, team: int, region: int, definition: Dictionary, complete: bool, preview := false) -> void:
	kind = building_kind
	side = team
	map_index = region
	data = definition
	health = float(data.hp)
	progress = 1.0 if complete else 0.0
	var asset: String = data.asset
	var path: String = definition.get("scene", "res://assets/buildings/%s/%s.glb" % [asset, asset])
	if definition.has("model_id") and (asset.is_empty() or not ResourceLoader.exists(path)):
		_model = preload("res://scripts/rts/map/source_placeholder.gd").make(data.label)
	elif asset.is_empty():
		_model = _placeholder_model()
	else:
		_model = (load(path) as PackedScene).instantiate() as Node3D
		var yaw := float(data.get("yaw_degrees", 45.0 if asset == "farm" else -45.0))
		_fit_visual(_model, yaw, asset == "farm")
		if asset == "farm" and not preview:
			farm_water = FarmWater.new(_model)
		if asset == "workshop_yard" and not preview:
			_chimney_smoke()
		if kind == "village":
			var pennant := preload("res://scripts/rts/map/skirmish_props.gd").make(252)
			# The mission and skirmish maps fit the same village to different footprints.
			pennant.position = _model.transform * Vector3(-3.5, 0, 3.5)
			pennant.scale = _model.scale
			_village_flag = pennant.get_node("Cloth")
			_village_flag.material_override = _material(Color.WHITE)
			pennant.hide()
			add_child(pennant)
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
		Occlusion.mark_structure(self)
	_update_visuals()


func apply_faction(color: Color) -> void:
	if kind == "village":
		if _village_flag != null:
			if _village_flag.material_override == null:
				_village_flag.material_override = _material(color)
			else:
				_village_flag.material_override.albedo_color = color
		return
	# Normalized eave heights are specific to these GLBs. Do not recolor the
	# entire texture atlas or mutate a shared surface used by another city.
	var levels := {"arch": Vector3(0.34, 0.48, 0.77), "office": Vector3(0.61, -1.0, -1.0),
			"house": Vector3(0.476, -1.0, -1.0), "warehouse": Vector3(0.27, 0.57, -1.0),
			"workshop": Vector3.ZERO}
	if not levels.has(kind):
		return
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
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
		mesh.material_overlay = trim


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


func _fit_visual(model: Node3D, yaw: float, submerged_wheel := false, width_limit := INF) -> void:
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
	factor = minf(factor, width_limit / bounds.size.x)
	var bottom := 0.0 if submerged_wheel else bounds.position.y
	model.rotation.y = angle
	model.scale = Vector3.ONE * factor
	model.position = -Vector3(bounds.get_center().x, bottom, bounds.get_center().z) * factor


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
	for row in 15:
		var x := -0.638 + row * 0.033
		for column in 6:
			var z := -0.12 + column * 0.041 + (0.010 if row % 2 == 0 else 0.0)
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


func covers(area: Rect2i) -> bool:
	if areas.is_empty():
		return occupied.intersects(area)
	for run in areas:
		if run.intersects(area):
			return true
	return false


func is_complete() -> bool:
	return progress >= 1.0 and not destroyed


func attack_point(origin: Vector3) -> Vector3:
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


func ray_hit_distance(origin: Vector3, direction: Vector3) -> float:
	var best := INF
	for child in find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if not mesh.is_visible_in_tree():
			continue
		var inverse := mesh.global_transform.affine_inverse()
		var hit: Variant = mesh.get_aabb().intersects_ray(inverse * origin, inverse.basis * direction)
		if hit is Vector3:
			best = minf(best, origin.distance_to(mesh.to_global(hit)))
	return best


func advance_work(seconds: float) -> bool:
	if is_complete():
		return false
	progress = minf(1.0, progress + seconds / float(data.seconds))
	_update_visuals()
	return progress >= 1.0


func construction_stage() -> int:
	var max_hp := maxi(1, int(data.get("hp", 100)))
	var cur_hp := int(round(progress * float(max_hp)))
	return SimRules.building_construction_stage(not is_complete(), cur_hp, max_hp, 2)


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
	var path := "res://assets/buildings/%s/%s_stage_%d.glb" % [data.asset, data.asset, stage]
	if ResourceLoader.exists(path, "PackedScene"):
		_frame = (load(path) as PackedScene).instantiate() as Node3D
		# Independently authored stages have different depths. Keep their projected
		# widths consistent without stretching the mesh or moving the site center.
		var width := float(data.stage_widths[stage]) if data.has("stage_widths") else INF
		_fit_visual(_frame, 45.0, false, width)
	else:
		_frame = Node3D.new()
		_frame.name = "ConstructionCube"
		var edge := minf(data.footprint[0], data.footprint[1]) * (0.23 + stage * 0.09)
		_box(_frame, Vector3.UP * edge * 0.5, Vector3.ONE * edge, Color("#ae8052"))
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
			_box(root, Vector3(-2.2, 1.55, 1.4), Vector3(0.13, 3.1, 0.13), Color("#614c32"))
			_village_flag = MeshInstance3D.new()
			var flag_mesh := BoxMesh.new()
			flag_mesh.size = Vector3(0.95, 0.55, 0.08)
			_village_flag.mesh = flag_mesh
			_village_flag.position = Vector3(-1.72, 2.74, 1.4)
			root.add_child(_village_flag)
			_village_flag.hide()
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


func occupy_village(team: int) -> void:
	side = team
	if _village_flag != null:
		_village_flag.get_parent().show()
		apply_faction(Color("#4b9fbc") if team == 0 else Color("#ab5744"))
		_village_flag.show()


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
		grown.hide()
		record.grown = grown
		record.growth = growth
	else:
		record.yard = preload("res://scripts/rts/buildings/pig_yard.gd").new(plot)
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
