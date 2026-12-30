extends SceneTree
## Compare the browser's fitted pivots to the meshes used in play.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const WallLine := preload("res://scripts/rts/map/source_wall_line.gd")
const Skirmish := preload("res://scripts/rts/map/skirmish_maps.gd")
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func detailed_material(model: Node3D) -> bool:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var mat := mesh.get_active_material(surface) as BaseMaterial3D
			if mat != null and mat.albedo_texture != null and mat.albedo_texture.get_width() >= 4096 \
					and mat.normal_enabled and mat.normal_texture != null and mat.roughness_texture != null:
				return true
	return false


func check_wheel(site: RtsStructure) -> void:
	# A rotating transform can still be completely hidden behind the thatch.
	# Compare the actual board vertices to the ridge at the city's 30° pitch.
	var up := Vector3(0, cos(PI / 6), -0.5)
	var house := site._model.find_child("Farmstead", true, false) as MeshInstance3D
	var roof := -INF
	for vertex: Vector3 in house.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if vertex.y > 1.8: # Exclude the stone bank behind the wheel.
			roof = maxf(roof, up.dot(house.global_transform * vertex))
	var water := site.farm_water
	var hub := water.wheel.position
	var start := water.wheel.basis
	var boards: PackedVector3Array = water.wheel.mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
	water.advance(5 * STEP, true, false)
	check(water.wheel.basis.is_equal_approx(start), "First pose lasts six ticks")
	water.advance(STEP, true, false)
	var clearance := INF
	for i in 10:
		var top := -INF
		for vertex in boards:
			top = maxf(top, up.dot(water.wheel.global_transform * vertex))
		clearance = minf(clearance, top - roof)
		if i < 9:
			water.advance(6 * STEP, true, false)
	check(clearance > 0.35, "Paddles clear the roof in every pose of the city view")
	check(water.wheel.basis.is_equal_approx(Basis(Vector3.RIGHT, PI / 4) * start)
			and water.spray.visible, "One board in 60 ticks with runoff")
	var paused := water.wheel.basis
	water.advance(10 * STEP, false, false)
	check(water.wheel.basis == paused and not water.spray.visible, "Explicit rest freezes the wheel")
	water.advance(420 * STEP, true, false)
	check(water.wheel.basis.is_equal_approx(start) and water.wheel.position == hub, "Full rotation has no axle drift")


func check_kiln(site: RtsStructure) -> void:
	var shader := site.chimney.material_override as ShaderMaterial
	site.advance_kiln(48 * STEP, true)
	var phase: Vector2 = shader.get_shader_parameter("phase")
	check(phase.x == 0 and phase.y != 0 and site.chimney.multimesh.instance_count == 3,
			"Smoke repeats at 48 ticks while the two fires continue")
	site.advance_kiln(18 * STEP, true)
	phase = shader.get_shader_parameter("phase")
	check(phase.x != 0 and phase.y == 0, "Fire repeats at 66 ticks")


func _run() -> void:
	var appearance := OriginalAppearance.new()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json"))
	for kind: String in data.buildings:
		var definition: Dictionary = data.buildings[kind]
		definition.staged_construction = kind in Opening.BUILD_KINDS
		var site := RtsStructure.new()
		site.configure(kind, 0, 0, definition, true, false)
		var tilt := Transform3D(Basis(Vector3.RIGHT, PI / 6.0), Vector3.ZERO)
		var bounds := site._vertex_bounds(site._model, tilt)
		var height: float = data.profiles[definition.model_id].sprite_reference_size[1]
		check(absf(bounds.size.y * 32 - height) < 1.0, kind + " matches the reference height at city pitch")
		var axes := tilt.basis * site._model.basis
		check(is_equal_approx(axes.x.y / axes.x.x, 0.5) and is_equal_approx(axes.z.y / axes.z.x, -0.5),
				kind + " has the two diagonal wall directions of the original city")
		if kind == "farm":
			root.add_child(site)
			check_wheel(site)
		elif kind == "workshop":
			check_kiln(site)
		# Exercise the browser with the tracked model facts on a clean checkout.
		var model: Dictionary = data.profiles[definition.model_id].duplicate()
		model.id = definition.model_id
		model.name = model.label
		var visual := appearance.create_visual(model, {})
		var preview := visual.get_child(0) as Node3D
		check(not visual.has_meta("is_placeholder") and not site._model.scene_file_path.is_empty()
				and preview.scene_file_path == site._model.scene_file_path, kind + " uses the same GLB in both views")
		var fitted := site._model.transform
		fitted.origin += OriginalAppearance.mask_center_offset(model)
		check(preview.position.distance_to(fitted.origin) < 0.001 and preview.basis.is_equal_approx(fitted.basis),
				kind + " uses the city orientation, scale and footprint center")
		if definition.staged_construction:
			check(detailed_material(site._model), kind + " retains the finished colour, normal and roughness maps")
		visual.free()
		site.free()

	var models: Dictionary = Skirmish._read("models")
	for stem in ["small07_guiyang_128", "small33_yiling_128", "small18_lingling_128", "small05_fuchen_128"]:
		var layout := Skirmish._region(stem, models, {}, false)
		var wall := WallLine.build(layout.source_objects, layout.ground)
		var towers := 0
		for row: Dictionary in layout.source_objects.objects:
			if row.model_id == "MODEL-131" and wall[int(row.source_index)].has_node("Tower"):
				towers += 1
		check(towers == 1, "Left tower on " + stem)
		for item: Node3D in wall.values():
			item.free()
	for stem in ["small08_hefei_128", "small00_changsha_128"]:
		var layout := Skirmish._region(stem, models, {}, false)
		var wall := WallLine.build(layout.source_objects, layout.ground)
		var end: Dictionary = layout.source_objects.objects.filter(
				func(row): return int(row.class_index) == 37).reduce(
				func(a, b): return a if a.at[0] > b.at[0] else b)
		var last: Node3D = wall[int(end.source_index)]
		var span := last.get_node_or_null("Wall") as MeshInstance3D
		if stem == "small08_hefei_128":
			check(span != null and is_equal_approx(end.at[0] + span.position.x, layout.ground.size()),
					"Hefei's final tower connects to the eastern map edge")
		else:
			check(span == null, "Changsha's wall stops at the riverside tower")
		for item: Node3D in wall.values():
			item.free()
	print("Building visuals: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
