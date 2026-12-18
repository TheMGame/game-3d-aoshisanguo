extends Node3D
## The recorded anchor is at the mouth of the tunnel. Local +Z points
## downhill along the plank platform, independent of the cliff's handedness.

const ROCKS := preload("res://assets/environment/terrain/river_rocks.glb")
const MOUTH := AABB(Vector3(-1.45, 0, -1.2), Vector3(2.9, 1.9, 1.5))
const DECK := AABB(Vector3(-1.55, 0, 0), Vector3(3.1, 0.65, 2.95))
static var _plank: BoxMesh
static var _log: CylinderMesh
static var _rope: CylinderMesh
static var _rocks: Array[Mesh] = []
static var _cliff_material: ShaderMaterial
static var _ore_material: StandardMaterial3D

var rock_cells: Array[Vector2i] = []
var platform_cells: Array[Vector2i] = []
var _ore := Node3D.new()
var _lamp := OmniLight3D.new()
var _miners := 0
var _work_tick := 0
var _last_update := -1.0
const LIGHT := [0.70, 0.94, 1.16, 0.83, 0.75, 0.65]


func _init(model: Dictionary, faces_left: bool, terrain: Array = [], anchor := Vector2i.ZERO) -> void:
	name = "Canopy"
	rotation_degrees.y = -45 if faces_left else 45
	var side := -1 if faces_left else 1
	if model.is_empty():
		# The older, generated terrain has no source masks.
		for x in range(-2, 3):
			for z in range(-2, 3):
				if x + z < 0:
					rock_cells.append(Vector2i(x * side, z))
				elif x + z > 0 and absi(x - z) <= 2:
					platform_cells.append(Vector2i(x * side, z))
	else:
		var origin := Vector2i(int(model.mask_origin[0]) - int(model.anchor[0]),
				int(model.mask_origin[1]) - int(model.anchor[1]))
		for z in model.mask_rows.size():
			var row: String = model.mask_rows[z]
			for x in row.length():
				var offset := origin + Vector2i(x, z)
				if offset == Vector2i.ZERO:
					continue
				# Some J cells extend behind the downhill face of the 3D
				# gallery. Keep workers in front of the lintel and rails.
				var on_deck := offset.x * side + offset.y > 0 and absi(offset.x * side - offset.y) <= 2
				if row[x] == "M" or (row[x] == "J" and not on_deck):
					rock_cells.append(offset)
				elif row[x] == "J":
					platform_cells.append(offset)
	if _rocks.is_empty():
		_prepare_meshes()
	_cliff(terrain, anchor)
	_gallery()
	_platform()
	_ore.name = "Ore"
	add_child(_ore)
	# Ore is exposed inside the shaft, never piled across the walkable deck.
	for flank in [-1, 1]:
		for i in 4:
			var vein := MeshInstance3D.new()
			vein.mesh = _rocks[i]
			vein.material_override = _ore_material
			vein.transform = _stone(i, Vector3(flank * 0.95, 0.07 + 0.05 * i, -0.85 + i * 0.2),
					Vector3(0.24, 0.32, 0.28))
			_ore.add_child(vein)
	_lamp.position = Vector3(0, 0.32, -0.62)
	_lamp.light_color = Color("#ff7c35")
	_lamp.light_energy = 0.12
	_lamp.omni_range = 1.5
	_ore.add_child(_lamp)


func change_crew(delta: int) -> void:
	_miners = maxi(0, _miners + delta)
	if _miners == 0:
		_lamp.light_energy = 0.12


func advance_gallery(now: float) -> void:
	# Sprite 1538 group 4 has six frames of six updates. Multiple miners
	# activate the same gallery, so the lamp only advances once per tick.
	if _last_update == now or _miners == 0 or not _ore.visible:
		return
	_last_update = now
	_lamp.light_energy = LIGHT[_work_tick / 6]
	_work_tick = (_work_tick + 1) % 36


static func _prepare_meshes() -> void:
	var sample := ROCKS.instantiate()
	for child: MeshInstance3D in sample.find_children("*", "MeshInstance3D", true, false):
		_rocks.append(child.mesh)
	sample.free()
	_cliff_material = ShaderMaterial.new()
	_cliff_material.shader = preload("res://scripts/rts/map/mine_cliff.gdshader")
	_cliff_material.set_shader_parameter("rock", preload("res://assets/environment/terrain/river_rocks_rock_moss_set_02_diff_1k.jpg"))
	_cliff_material.set_shader_parameter("relief", preload("res://assets/environment/terrain/river_rocks_rock_moss_set_02_nor_gl_1k.jpg"))
	_cliff_material.set_shader_parameter("gravel", preload("res://assets/environment/terrain/gravel_albedo_height.png"))
	_ore_material = StandardMaterial3D.new()
	_ore_material.albedo_color = Color("#59626b")
	_ore_material.albedo_texture = preload("res://assets/environment/terrain/river_rocks_rock_moss_set_02_rough_1k.jpg")
	_ore_material.metallic = 0.38
	_ore_material.roughness = 0.48
	_ore_material.normal_enabled = true
	_ore_material.normal_texture = preload("res://assets/environment/terrain/river_rocks_rock_moss_set_02_nor_gl_1k.jpg")
	var grain := FastNoiseLite.new()
	grain.frequency = 0.12
	var image := Image.create_empty(256, 32, false, Image.FORMAT_RGB8)
	for y in image.get_height():
		for x in image.get_width():
			var t := 0.5 + grain.get_noise_2d(x * 0.35, y * 3.0) * 0.85
			image.set_pixel(x, y, Color("#4f3427").lerp(Color("#c18e58"), t))
	image.generate_mipmaps()
	var timber := StandardMaterial3D.new()
	timber.albedo_texture = ImageTexture.create_from_image(image)
	timber.roughness = 0.93
	timber.vertex_color_use_as_albedo = true
	_plank = BoxMesh.new()
	_plank.material = timber
	_log = CylinderMesh.new()
	_log.radial_segments = 8
	_log.rings = 0
	_log.height = 1.0
	_log.top_radius = 0.45
	_log.bottom_radius = 0.53
	_log.material = timber
	_rope = CylinderMesh.new()
	_rope.top_radius = 0.15
	_rope.bottom_radius = 0.15
	_rope.height = 0.038
	_rope.radial_segments = 9
	_rope.rings = 0
	var hemp := StandardMaterial3D.new()
	hemp.albedo_color = Color("#bc9f74")
	hemp.roughness = 1.0
	_rope.material = hemp


func _stone(index: int, at: Vector3, size: Vector3) -> Transform3D:
	var bounds := _rocks[index].get_aabb()
	var turn := Basis(Vector3.UP, at.x * 1.6 + at.z).scaled(size / bounds.size)
	return Transform3D(turn, at - turn * bounds.get_center())


func _cliff(terrain: Array, anchor: Vector2i) -> void:
	# Follow the blocked terrain out to both sides of the cut. The stone
	# tapers into the terrain texture without covering adjoining paths.
	var stone: Array[Array] = [[], [], [], []]
	var rng := RandomNumberGenerator.new()
	rng.seed = anchor.x * 257 + anchor.y
	for z in range(-6, 3):
		for x in range(-8, 9):
			var cell := anchor + Vector2i(x, z)
			if not terrain.is_empty() and (cell.y < 0 or cell.y >= terrain.size() or cell.x < 0
					or cell.x >= terrain[cell.y].length() or terrain[cell.y][cell.x] != "#"):
				continue
			var center := basis.inverse() * Vector3(x, 0, z)
			if center.z > 0.5 or (absf(center.x) < 1.95 and center.z > -2.2):
				continue
			var weight := 1.0 - smoothstep(2.5, 7.2, center.length())
			if weight <= 0.1:
				continue
			var height := weight * rng.randf_range(2.35, 4.1)
			var width := rng.randf_range(1.44, 2.35) * lerpf(0.46, 1.0, weight)
			var i := rng.randi_range(0, 3)
			center.y = height * 0.24
			stone[i].append(_stone(i, center, Vector3(width, height, width * 0.9)))
	stone[2].append(_stone(2, Vector3(0, 1.05, -2.12), Vector3(3.7, 3.15, 1.85)))
	stone[0].append(_stone(0, Vector3(0, 1.95, -1.18), Vector3(3.8, 0.78, 2.24)))
	for flank in [-1, 1]:
		stone[3].append(_stone(3, Vector3(flank * 1.81, 0.86, -0.89), Vector3(1.47, 2.68, 2.12)))
		stone[2].append(_stone(2, Vector3(flank * 1.7, 0.29, 0.28), Vector3(0.94, 1.16, 1.19)))
		for i in 7:
			var r := rng.randf_range(0.18, 0.62)
			var at := Vector3(flank * (1.64 + 0.45 * rng.randf()), 0.07, 0.5 + i * 0.28)
			stone[i % 4].append(_stone(i % 4, at, Vector3(r, r * 0.84, r * 1.16)))
	for i in stone.size():
		_batch("Cliff%d" % i, _rocks[i], stone[i]).material_override = _cliff_material


func _gallery() -> void:
	var beams: Array[Transform3D] = []
	var walls: Array[Transform3D] = []
	var bindings: Array[Transform3D] = []
	# A narrow trapezoid of lashed timber embedded below the overhang.
	for side in [-1, 1]:
		var lean := Basis(Vector3.BACK, side * 0.23)
		for z in [0.16, -0.53, -1.09]:
			var post := Vector3(side * 1.05, 0.8, z)
			beams.append(Transform3D(lean.scaled_local(Vector3(0.245, 1.9, 0.245)), post))
			if z > 0:
				for level in [-0.58, 0.62]:
					for turn in 3:
						bindings.append(Transform3D(lean, post + lean.y * (level + turn * 0.055)))
		for i in 6:
			var center := Vector3(side * (1.3 - i * 0.062), 0.12 + i * 0.28, -0.64)
			walls.append(Transform3D(lean.rotated(lean.y, PI / 2).scaled_local(Vector3(1.38, 0.26, 0.1)), center))
		beams.append(Transform3D(Basis(Vector3.RIGHT, PI / 2).scaled_local(Vector3(0.19, 1.69, 0.18)),
				Vector3(side * 0.67, 1.69, -0.55)))
	for z in [0.23, -0.48, -1.08]:
		beams.append(Transform3D(Basis(Vector3.BACK, PI / 2).scaled_local(Vector3(0.24, 2.28, 0.24)),
				Vector3(0, 1.61, z)))
	_batch("Tunnel", _log, beams, 0.72)
	_batch("Shoring", _plank, walls, 0.59)
	_batch("Lashings", _rope, bindings)
	_batch("Depth", _plank, [Transform3D(Basis().scaled(Vector3(2.48, 1.85, 0.16)),
			Vector3(0, 0.84, -1.08))], 0.06)


func _platform() -> void:
	var boards: Array[Transform3D] = []
	# Tops sit 0.02–0.03 above the ground, below the workers' selection rings.
	for i in 13:
		var span := 2.95 + 0.07 * (i % 3) - 0.5 * maxi(i - 10, 0)
		var turn := Basis(Vector3.UP, sin(i * 2.5) * 0.012)
		boards.append(Transform3D(turn.scaled_local(Vector3(span, 0.16, 0.306)),
				Vector3(0.07 * cos(i * 2.6), -0.05 - i * 0.001, -0.87 + i * 0.31)))
	for side in [-1, 1]:
		var high: bool = (side == 1) == (rotation.y > 0.0)
		for i in 3:
			boards.append(Transform3D(Basis(Vector3.RIGHT, i * 0.13 - 0.14).scaled_local(
					Vector3(0.12, 0.8 if high else 0.42, 0.13)),
					Vector3(side * 1.42, 0.38 if high else 0.18, 0.45 + i * 0.73)))
		for level in ([0.38, 0.63] if high else [0.22]):
			boards.append(Transform3D(Basis(Vector3.UP, PI / 2).scaled_local(Vector3(1.75, 0.085, 0.1)),
					Vector3(side * 1.43, level, 1.18)))
	_batch("Platform", _plank, boards, 1.0)


func _batch(label: String, mesh: Mesh, parts: Array, shade := 0.0) -> MultiMeshInstance3D:
	var pieces := MultiMesh.new()
	pieces.transform_format = MultiMesh.TRANSFORM_3D
	pieces.use_colors = shade > 0.0
	pieces.mesh = mesh
	pieces.instance_count = parts.size()
	for i in parts.size():
		pieces.set_instance_transform(i, parts[i])
		if pieces.use_colors:
			pieces.set_instance_color(i, Color.WHITE.darkened(1.0 - shade * (1.0 - 0.12 * ((i * 3) % 5))))
	var group := MultiMeshInstance3D.new()
	group.name = label
	group.multimesh = pieces
	add_child(group)
	return group


func work_position(platform: Vector3) -> Vector3:
	var slot := to_local(platform).x
	return to_global(Vector3(clampf(slot * 0.54, -0.54, 0.54), -0.06, -1.42))


func hit(origin: Vector3, direction: Vector3) -> bool:
	var ray := to_local(origin)
	var axis := global_basis.inverse() * direction
	return MOUTH.intersects_ray(ray, axis) != null or DECK.intersects_ray(ray, axis) != null


func exhaust() -> void:
	_ore.hide()
	var boards: Array[Transform3D] = []
	for side in [-1, 1]:
		boards.append(Transform3D(Basis(Vector3.BACK, side * 0.52).scaled_local(Vector3(2.68, 0.24, 0.11)),
				Vector3(0, 0.85, side * 0.07 + 0.21)))
	_batch("Barricade", _plank, boards, 0.92)
