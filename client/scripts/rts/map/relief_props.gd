extends Node3D
## Visual detail lives outside Placements and WoodSources. No extra path-grid
## occupants, collision shapes, pick targets or calls to the match RNG.

const ROCKS := preload("res://assets/environment/terrain/river_rocks.glb")
const Trees := preload("res://scripts/rts/map/tree_library.gd")
const SECTOR := 32
enum Cover { GRASS, STONE, BRUSH }
static var _models: Dictionary[int, Array] = {}
static var _leaves: ShaderMaterial
static var _sprays: Material
var _sectors: Dictionary[Vector2i, Dictionary] = {}
var _covered: Dictionary[Vector2i, int] = {}


func setup(region: RtsRegion, layout: Dictionary, masks: Image, water_level: float) -> void:
	if _models.is_empty():
		_models[Cover.GRASS] = [_tuft(41), _tuft(55), _tuft(86)]
		_models[Cover.STONE] = _meshes(ROCKS)
		_models[Cover.BRUSH] = []
		# The library's three low shrubs use the same wind shader as the trees.
		for id in [208, 209, 210]:
			var sample := Trees.make(id, 0)
			var brush := sample.get_child(0) as MeshInstance3D
			_models[Cover.BRUSH].append(brush.mesh)
			_sprays = brush.material_override
			sample.free()
		_leaves = ShaderMaterial.new()
		_leaves.shader = preload("res://scenes/maps/relief_grass.gdshader")
	_scatter(region, masks, layout, water_level)


# Tapered, bent blades retain their silhouettes when the camera zooms out.
# Use the same geometry for low verge grass and taller rushes near the water.
static func _tuft(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 39:
		var angle := rng.randf_range(0, TAU)
		var outwards := Vector3(cos(angle), 0, sin(angle))
		var r := rng.randf()
		var root := outwards * (r * 0.28)
		var side := outwards.cross(Vector3.UP) * rng.randf_range(0.013, 0.031)
		var height := rng.randf_range(0.52, 1.0) * (1.0 - 0.45 * r)
		var bend := outwards * rng.randf_range(0.09, 0.25)
		var mid := root + Vector3.UP * (height * 0.62) + bend * 0.28
		var tip := root + Vector3.UP * height + bend
		var tint := rng.randf()
		for v: Vector3 in [root-side, root+side, mid-side*0.67, mid-side*0.67,
				root+side, mid+side*0.67, mid-side*0.67, mid+side*0.67, tip]:
			st.set_color(Color(v.y / height, tint, r))
			st.set_normal((Vector3.UP + outwards * 0.45).normalized())
			st.add_vertex(v)
	st.index()
	return st.commit()


static func _meshes(scene: PackedScene) -> Array[Mesh]:
	var model := scene.instantiate()
	var meshes: Array[Mesh] = []
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		meshes.append(part.mesh)
	model.free()
	return meshes


static func _exclusions(layout: Dictionary, bounds: Rect2i) -> Image:
	var excluded := Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_L8)
	for item: Dictionary in layout.source_objects.objects:
		var center := Vector2i(item.at[0], item.at[1])
		var radius := 1
		match int(item.class_index):
			30, 31: radius = 0  # Trees have a single root cell.
			9: radius = 5  # Mine approach and working platform.
			37: radius = 5  # Wall joints span the gaps between anchors.
			38: radius = 8  # City gate.
			39: radius = 10  # Exterior city.
		excluded.fill_rect(Rect2i(center, Vector2i.ONE).grow(radius).intersection(bounds), Color.WHITE)
	return excluded


func _scatter(region: RtsRegion, masks: Image, layout: Dictionary, water_level: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = String(layout.source_objects.map_id).hash()
	var excluded := _exclusions(layout, region.playable_cells)
	var interior := region.playable_cells.grow(-1)
	var groups: Dictionary[Vector4i, Array] = {}
	for z in range(interior.position.y, interior.end.y):
		for x in range(interior.position.x, interior.end.x):
			var ink := masks.get_pixel(x, z)
			# RGBA are dirt, woodland, shoreline and rock weights.
			var density := 0.047 + 0.09 * ink.g + 0.31 * ink.b + 0.04 * ink.a
			if rng.randf() >= density * (1.0 - ink.r) or excluded.get_pixel(x, z).r > 0:
				continue
			var stone := rng.randf() < 0.035 + 0.4 * ink.b + 0.73 * ink.a
			var center := Vector2(x + rng.randf(), z + rng.randf())
			var count := rng.randi_range(2, 4) if stone else rng.randi_range(4, 9)
			for i in count:
				var spread := float(i) / count
				var spot := center + Vector2.from_angle(rng.randf() * TAU) * spread * 1.24
				var cell := Vector2i(spot)
				if not interior.has_point(cell) or excluded.get_pixelv(cell).r > 0:
					continue
				var weights := masks.get_pixelv(cell)
				if weights.r > 0.58 or (not stone and weights.a > 0.56):
					continue
				var at := region.ground_position(Vector3(spot.x, 0, spot.y))
				if at.y < water_level - 0.16:
					continue
				var kind := Cover.STONE if stone else Cover.GRASS
				if not stone and i == 0 and rng.randf() < 0.42 * maxf(weights.b, weights.g):
					kind = Cover.BRUSH
				var variant := rng.randi_range(0, _models[kind].size() - 1)
				var base: AABB = _models[kind][variant].get_aabb()
				var size := rng.randf_range(0.8, 1.2) * (1.0 - 0.52 * spread)
				var scale_3d: Vector3
				if stone:
					# Keep pebbles low on playable land. Only inaccessible outcrops
					# can support boulders big enough to obscure a unit.
					size *= 0.34 if region.is_open(cell) else 0.62 + weights.a * 0.95
					scale_3d = Vector3(size, size * rng.randf_range(0.68, 1.1), size)
				elif kind == Cover.BRUSH:
					scale_3d = Vector3.ONE * size * 0.69
				else:
					var height := 0.29 + 0.13 * weights.g + 0.62 * weights.b
					scale_3d = Vector3(0.93, height / base.size.y, 0.93) * size
				var pivot := base.get_center()
				pivot.y = base.position.y + base.size.y * (0.39 + 0.12 * weights.a if stone else 0.12)
				var axes := Basis(Vector3.UP, rng.randf() * TAU).scaled_local(scale_3d)
				var key := Vector4i(cell.x / SECTOR, cell.y / SECTOR, kind, variant)
				if not groups.has(key):
					groups[key] = []
				groups[key].append(Transform3D(axes, at - axes * pivot))
	for key in groups:
		_batch(key, groups[key])


func _batch(key: Vector4i, parts: Array) -> void:
	# Group by sector so a close-up submits only the nearby geometry.
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = _models[key.z][key.w]
	batch.instance_count = parts.size()
	for i in parts.size():
		batch.set_instance_transform(i, parts[i])
	var sector := Vector2i(key.x, key.y)
	if not _sectors.has(sector):
		_sectors[sector] = {}
	_sectors[sector][batch] = parts
	var group := MultiMeshInstance3D.new()
	group.name = "%s_%d_%d_%d" % [Cover.find_key(key.z).capitalize(), key.x, key.y, key.w]
	group.multimesh = batch
	if key.z == Cover.GRASS:
		group.material_override = _leaves
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif key.z == Cover.BRUSH:
		group.material_override = _sprays
	add_child(group)


# Keep the original scattering so retired fields and demolished buildings
# reveal the same foliage. Neighbouring foundations can overlap at the rim.
func cover(area: Rect2i, change: int) -> void:
	var touched := {}
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var cell := Vector2i(x, z)
			var count: int = _covered.get(cell, 0) + change
			if count > 0:
				_covered[cell] = count
			else:
				_covered.erase(cell)
			touched[cell / SECTOR] = true
	for sector in touched:
		var batches: Dictionary = _sectors.get(sector, {})
		for batch: MultiMesh in batches:
			var n := 0
			for part: Transform3D in batches[batch]:
				if not _covered.has(Vector2i(part.origin.x, part.origin.z)):
					batch.set_instance_transform(n, part)
					n += 1
			batch.visible_instance_count = n
