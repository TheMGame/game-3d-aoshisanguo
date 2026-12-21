extends SceneTree
## Left-hip jian scabbard. The mouth is at the origin, the chape points down -Y.
## godot --headless --path client --script ../tools/animation/build_strategist_scabbard.gd

const IVORY := Color("#ebd4a0")
const LACQUER := Color("#652b20")
const BRONZE := Color("#975728")
const GOLD := Color("#d59a40")
const EDGE := Color("#ffd87f")
const LINING := Color("#291815")

const OUTPUT := "res://assets/characters/strategist/scabbard.glb"


func _initialize() -> void:
	var sheath := MeshInstance3D.new()
	sheath.name = "Scabbard"
	sheath.mesh = _build()
	var doc := GLTFDocument.new()
	doc.root_node_mode = GLTFDocument.ROOT_NODE_MODE_KEEP_ROOT
	var state := GLTFState.new()
	var result := doc.append_from_scene(sheath, state)
	if result == OK:
		result = doc.write_to_filesystem(state, ProjectSettings.globalize_path(OUTPUT))
	sheath.free()
	if result != OK:
		printerr("Could not export scabbard: ", error_string(result))
	quit(result)


static func _build() -> ArrayMesh:
	# Named PBR finishes work even when an importer disables vertex colors.
	var surfaces: Dictionary[Color, SurfaceTool] = {}
	var finishes := {IVORY: "Ivory", LACQUER: "Lacquer", BRONZE: "Bronze",
		GOLD: "Gold", EDGE: "Gilt", LINING: "Lining"}
	for color: Color in finishes:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		var mat := StandardMaterial3D.new()
		mat.resource_name = "Scabbard" + finishes[color]
		mat.albedo_color = color
		mat.metallic = 0.24
		mat.roughness = 0.46
		st.set_material(mat)
		surfaces[color] = st
	# Depth below the mouth, half thickness, half width (mm), finish of the preceding strip.
	# Start inside the socket and turn out over the lip. The blade is 0.88 times sword.glb.
	_loft(surfaces, [
		[686, 12, 26.5, LINING], [0, 12, 26.5, LINING],
		[0, 19, 34, EDGE], [3, 21, 36, GOLD], [14, 21, 36, GOLD],
		[18, 18, 33, BRONZE], [34, 18, 33, LACQUER], [37, 19, 34, EDGE],
		[42, 19, 34, GOLD], [45, 16, 31, BRONZE],
		[88, 16, 31, IVORY], [91, 18, 33, EDGE], [100, 18, 33, BRONZE],
		[103, 16, 31, GOLD], [175, 16, 31, IVORY], [178, 18, 33, EDGE],
		[187, 18, 33, BRONZE], [190, 16, 31, GOLD],
		[623, 16, 31, IVORY], [626, 18, 33, EDGE], [635, 18, 33, BRONZE],
		[638, 16, 31, GOLD], [651, 16, 31, LACQUER], [654, 18, 33, GOLD],
		[688, 18, 32, BRONZE], [697, 20, 34, EDGE], [709, 20, 34, GOLD],
		[720, 12, 24, BRONZE],
	])
	# A raised belt slide (剑璏) bridges the upper bands on the robe side.
	_loft(surfaces, [
		[91, 5, 14, BRONZE, -18], [99, 6, 15, GOLD, -29],
		[110, 5, 13, EDGE, -33], [168, 5, 13, LACQUER, -33],
		[179, 6, 15, GOLD, -29], [187, 5, 14, BRONZE, -18],
	])
	_lozenge(surfaces[LACQUER], 16, 139, 31, 18)
	_lozenge(surfaces[GOLD], 16.8, 139, 18, 10)
	_lozenge(surfaces[GOLD], 16, 239, 47, 10)
	_lozenge(surfaces[GOLD], 16, 574, 47, 10)
	var mesh := ArrayMesh.new()
	for st: SurfaceTool in surfaces.values():
		st.generate_normals()
		st.index()
		st.commit(mesh)
	return mesh


static func _loft(surfaces: Dictionary[Color, SurfaceTool], sections: Array) -> void:
	var last := PackedVector3Array()
	for row: Array in sections:
		var x: float = row[1]
		var z: float = row[2]
		var center := Vector3(row[4] if row.size() > 4 else 0, -row[0], 0)
		var ring := PackedVector3Array()
		for corner in [Vector2(1, -0.72), Vector2(1, 0.72), Vector2(0.5, 1), Vector2(-0.5, 1),
				Vector2(-1, 0.72), Vector2(-1, -0.72), Vector2(-0.5, -1), Vector2(0.5, -1)]:
			ring.append((center + Vector3(x * corner.x, 0, z * corner.y)) * 0.001)
		for i in 8:
			var j := (i + 1) % 8
			var color: Color = LACQUER if row[3] == IVORY and i % 4 != 0 else row[3]
			var st := surfaces[color]
			if last.is_empty():
				for p in [center * 0.001, ring[i], ring[j]]:
					st.add_vertex(p)
			else:
				for p in [last[i], ring[i], ring[j], ring[j], last[j], last[i]]:
					st.add_vertex(p)
		last = ring
	var cap := surfaces[sections.back()[3]]
	var end := (last[0] + last[4]) * 0.5
	for i in 8:
		for p in [end, last[(i + 1) % 8], last[i]]:
			cap.add_vertex(p)


static func _lozenge(st: SurfaceTool, x: float, depth: float, length: float, width: float) -> void:
	var center := Vector3(x, -depth, 0)
	var corners := [Vector3.UP * length, Vector3.FORWARD * width, Vector3.DOWN * length, Vector3.BACK * width]
	for i in 4:
		for v in [Vector3.RIGHT * 2, corners[i], corners[(i + 1) % 4]]:
			st.add_vertex((center + v) * 0.001)
