extends RefCounted
## Draw the imported mask and an independent, movable model study on top of the terrain.

const Placeholder := preload("res://scripts/rts/map/source_placeholder.gd")
const ConstructionArt := preload("res://scripts/rts/map/source_construction_art.gd")


static func make(region: RtsRegion, cell: Vector2i, profile: Dictionary, origin: Array,
		building: Dictionary, stage: int, fixture_seed: int = 1) -> Node3D:
	var root := Node3D.new()
	root.name = "ModelStudy"
	region.add_child(root)
	var anchor := region.cell_center(cell)
	var geometry: Variant = profile.geometry
	if geometry is Dictionary:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		surface.set_material(material)
		for y in int(geometry.height):
			for x in int(geometry.width):
				var mark: String = geometry.mask_rows[y][x]
				var color := Color("#bb9254") if mark == "J" else Color("#419588") if mark == "M" else Color("#47505b")
				var at := cell + Vector2i(int(origin[0]) + x, int(origin[1]) + y)
				for corner: Vector2 in [Vector2(0.07,0.07),Vector2(0.93,0.07),Vector2(0.93,0.93),
						Vector2(0.07,0.07),Vector2(0.93,0.93),Vector2(0.07,0.93)]:
					surface.set_color(color)
					surface.add_vertex(region.ground_position(Vector3(at.x + corner.x, 0, at.y + corner.y)) + Vector3.UP * 0.12)
		var mask := MeshInstance3D.new()
		mask.mesh = surface.commit()
		root.add_child(mask)
	if stage == -1:
		var visual := Placeholder.make(profile.label)
		if not building.is_empty() and geometry is Dictionary:
			var item := RtsStructure.new()
			item.configure("study", 0, 0, building, true)
			visual.free()
			visual = item
		elif profile.has("character_asset"):
			var unit := RtsUnit.new()
			unit.configure("study", 0, 0, {"model": profile.character_asset, "hp": profile.hp, "label": profile.label,
					"display_scale": profile.display_scale, "multi03_occlusion": true})
			visual.free()
			visual = unit
		root.add_child(visual)
		visual.position = anchor
		if visual is RtsStructure:
			visual.position = region.ground_position(anchor)
			visual.position += Vector3(float(origin[0]) + (int(geometry.width) - 1) * 0.5, 0,
					float(origin[1]) + (int(geometry.height) - 1) * 0.5)
	elif stage >= 0 and profile.slots is Array:
		var selected := ConstructionArt.initialize_slots(profile.slots, fixture_seed)
		for part: Dictionary in ConstructionArt.parts_for_stage(selected, stage):
			var offset: Array = part.delta
			var piece := ConstructionArt.make(int(part.frame))
			root.add_child(piece)
			piece.position = region.ground_position(region.cell_center(cell + Vector2i(int(offset[0]), int(offset[1]))))
	return root
