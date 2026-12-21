extends SceneTree
## godot --headless --path client --script ../tools/map/bake_building_footprints.gd [-- --check]
## Keep GLB reads out of the build menu and placement loop.

const SOURCE := "res://data/mvp/multi03_buildings.json"
const OUTPUT := "res://data/mvp/building_footprints.json"


func _initialize() -> void:
	var buildings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SOURCE)).buildings
	var masks := {}
	for kind: String in buildings:
		var definition: Dictionary = buildings[kind]
		definition.staged_construction = kind not in ["arch", "office"]
		var site := RtsStructure.new()
		site.configure(kind, 0, 0, definition, true, true)
		masks[kind] = _measure(site)
		site.free()
		if masks[kind].is_empty():
			push_error("No ground contacts for " + kind)
			quit(1)
			return
	var json := JSON.stringify(masks, "\t")
	if OS.get_cmdline_user_args().has("--check"):
		if FileAccess.get_file_as_string(OUTPUT).replace("\r", "").strip_edges() != json:
			push_error("Rebuild " + OUTPUT + " after modifying city meshes or their transforms.")
			quit(1)
			return
	else:
		var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
		file.store_line(json)
	print("Measured %d city foundations" % masks.size())
	quit()


func _measure(site: RtsStructure) -> Dictionary:
	var size := Vector2(site.data.footprint[0], site.data.footprint[1])
	var centered := Transform3D(Basis.IDENTITY, Vector3(size.x, 0, size.y) * 0.5)
	var base := PackedVector2Array()
	_collect(site._model, centered, base)
	if base.is_empty():
		return {}
	# Use the low walls, fences and yards, excluding high eaves and banners.
	# Enclose courtyards so a second building cannot grow inside a fence.
	var hull := Geometry2D.convex_hull(base)
	var bounds := Rect2(hull[0], Vector2.ZERO)
	for p in hull:
		bounds = bounds.expand(p)
	var access: RtsBuildingAccess
	if site.kind in ["arch", "office"]:
		access = RtsBuildingAccess.new(site.kind, centered * site._model.transform)
		bounds = bounds.merge(Rect2(Vector2.ZERO, size))
	var start := Vector2i(bounds.position.floor())
	var end := Vector2i(bounds.end.ceil())
	var rows := []
	for z in range(start.y, end.y):
		var row := ""
		for x in range(start.x, end.x):
			var p := Vector2(x + 0.5, z + 0.5)
			var inside := Geometry2D.is_point_in_polygon(p, hull)
			if access != null:
				# The arch has detached pillars. Don't fill the gaps beside its paved approach.
				var point := Vector3(p.x, 0, p.y)
				var local := access.world_to_model * point
				var paved := site.kind == "arch" and RtsBuildingAccess.ARCH_PAVING.has_point(Vector2(local.x, local.z))
				inside = (inside and site.kind == "office") or access.blocks_ground(point) or is_finite(access.walking_height(point)) or paved
			row += "#" if inside else "."
		rows.append(row)
	return {"offset": [start.x, start.y], "rows": rows}


func _collect(node: Node3D, parent: Transform3D, base: PackedVector2Array) -> void:
	var fitted := parent * node.transform
	if node is MeshInstance3D and node.mesh != null:
		for surface in node.mesh.get_surface_count():
			var vertices: PackedVector3Array = node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				var point := fitted * vertex
				if point.y <= 1.0:
					base.append(Vector2(point.x, point.z))
	for child in node.get_children():
		if child is Node3D:
			_collect(child, fitted, base)
