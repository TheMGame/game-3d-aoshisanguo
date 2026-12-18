extends SceneTree
## Run with a graphical renderer, from the repository root:
## godot --path client --script <absolute path to this script>

const OUTPUT := "res://ui/assets"
const CAPTURE_SIZE := 512
const BUILDINGS := {
	"county_office": "government",
	"house": "house",
	"warehouse": "granary",
	"farm": "farm",
	"workshop": "workshop",
	"barracks": "barracks",
	"recruit_arch": "",
	"supply_camp": "",
	"city_gate": "",
}
const PORTRAITS := {
	"worker": "farmer_work_rig",
	"swordsman": "swordsman",
	"spearman": "spearman",
	"archer": "archer",
	"commander": "warrior",
}
const WOOD := Color("#725037")
const ROOF := Color("#564438")
const CLOTH := Color("#baa57b")
const STONE := Color("#837969")

var viewport: SubViewport
var stage: Node3D
var camera: Camera3D


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for category in ["buildings", "minimap", "portraits"]:
		var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.path_join(category)))
		if err != OK:
			push_error("Cannot create UI asset directory: %s" % category)
			quit(1)
			return

	_setup_stage()
	for icon: String in BUILDINGS:
		var source: String = BUILDINGS[icon]
		var building: Node3D
		if source.is_empty():
			building = _make_placeholder(icon)
		else:
			var scene := load("res://assets/buildings/%s/%s.glb" % [source, source]) as PackedScene
			if scene == null:
				quit(1)
				return
			building = scene.instantiate() as Node3D
		stage.add_child(building)
		_frame_building(building)
		if not await _save(viewport, "buildings", icon, 128):
			quit(1)
			return
		building.free()

	for icon: String in PORTRAITS:
		var model := CharacterModel.new()
		stage.add_child(model)
		if not model.setup("res://assets/characters/" + str(PORTRAITS[icon])):
			quit(1)
			return
		if icon == "worker":
			(model.props["HatBack"] as Node3D).hide()
			(model.props["Hat"] as Node3D).show()
		model.anim.advance(0)
		model.anim.pause()
		var head := model.skeleton.find_bone("Head")
		if head == -1:
			push_error("Missing Head bone for %s" % icon)
			quit(1)
			return
		var head_position := model.skeleton.to_global(model.skeleton.get_bone_global_pose(head).origin)
		var center := head_position + Vector3(0, -0.12, 0)
		camera.position = center + Vector3(-0.48, 0.16, 1.0).normalized() * 4.0
		camera.look_at(center)
		camera.size = 0.96
		if not await _save(viewport, "portraits", icon, 256):
			quit(1)
			return
		model.free()

	var marks := SubViewport.new()
	marks.transparent_bg = true
	marks.size = Vector2i(CAPTURE_SIZE, CAPTURE_SIZE)
	marks.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(marks)
	var glyph := MinimapGlyph.new()
	glyph.scale = Vector2.ONE * (float(CAPTURE_SIZE) / 64.0)
	marks.add_child(glyph)
	for icon: String in MinimapGlyph.NAMES:
		glyph.icon = icon
		glyph.queue_redraw()
		if not await _save(marks, "minimap", icon, 64):
			quit(1)
			return
	quit()


func _setup_stage() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(CAPTURE_SIZE, CAPTURE_SIZE)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_4X
	root.add_child(viewport)

	stage = Node3D.new()
	viewport.add_child(stage)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	stage.add_child(camera)
	camera.make_current()

	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#e7edf5")
	environment.environment.ambient_light_energy = 0.55
	stage.add_child(environment)
	_light(Vector3(-48, -28, 0), Color("#fff1da"), 1.02)
	_light(Vector3(-30, 133, 0), Color("#d2e1f3"), 0.36)


func _light(angles: Vector3, color: Color, energy: float) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = angles
	light.light_color = color
	light.light_energy = energy
	stage.add_child(light)


func _frame_building(building: Node3D) -> void:
	var direction := Vector3(0.78, 0.82, 1.0).normalized()
	camera.position = direction * 20.0
	camera.look_at(Vector3.ZERO)
	var low := Vector3.INF
	var high := -Vector3.INF
	var inverse := camera.global_basis.inverse()
	for node in building.find_children("*", "MeshInstance3D", true, false):
		var item := node as MeshInstance3D
		var bounds := item.get_aabb()
		for i in 8:
			var point := inverse * item.to_global(bounds.get_endpoint(i))
			low = low.min(point)
			high = high.max(point)
	var midpoint := camera.global_basis * ((low + high) * 0.5)
	var extent := high - low
	camera.position = midpoint + direction * maxf(extent.length() * 2.0, 5.0)
	camera.look_at(midpoint)
	camera.size = maxf(extent.x, extent.y) / 0.84
	camera.far = camera.position.distance_to(midpoint) * 2.0


func _save(source: SubViewport, category: String, icon: String, size: int) -> bool:
	await process_frame
	await RenderingServer.frame_post_draw
	var result := source.get_texture().get_image()
	if result == null or result.is_empty():
		push_error("No rendered image for %s. Run with a graphical renderer." % icon)
		return false
	var used := result.get_used_rect()
	if not used.has_area():
		push_error("Empty render for %s" % icon)
		return false
	if category == "buildings":
		result = result.get_region(used)
		var fitted := Vector2i((Vector2(used.size) * (0.84 * size / maxi(used.size.x, used.size.y))).round())
		result.resize(fitted.x, fitted.y, Image.INTERPOLATE_LANCZOS)
		var canvas := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
		canvas.blit_rect(result, Rect2i(Vector2i.ZERO, fitted), (Vector2i(size, size) - fitted) / 2)
		result = canvas
	else:
		result.resize(size, size, Image.INTERPOLATE_LANCZOS)
	var path := OUTPUT.path_join(category).path_join(icon + ".png")
	if result.save_png(path) != OK:
		push_error("Cannot save %s" % path)
		return false
	print(path)
	return true


func _make_placeholder(icon: String) -> Node3D:
	var piece := Node3D.new()
	match icon:
		"recruit_arch":
			for x in [-0.94, 0.94]:
				_box(piece, Vector3(x, 0.06, 0), Vector3(0.46, 0.12, 0.56), STONE)
				_box(piece, Vector3(x, 0.82, 0), Vector3(0.20, 1.53, 0.24), WOOD)
			_box(piece, Vector3(0, 1.45, 0), Vector3(2.31, 0.22, 0.28), WOOD)
			_gable(piece, Vector3(0, 1.56, 0), Vector3(2.67, 0.39, 0.83), ROOF)
		"supply_camp":
			_gable(piece, Vector3(0, 0.02, 0), Vector3(1.76, 1.28, 1.85), CLOTH)
			for x in [-1.01, 1.01]:
				for z in [-0.85, 0.85]:
					_box(piece, Vector3(x, 0.14, z), Vector3(0.09, 0.28, 0.09), WOOD)
			_box(piece, Vector3(0.72, 0.19, 1.02), Vector3(0.36, 0.36, 0.40), WOOD)
		"city_gate":
			for x in [-0.96, 0.96]:
				_box(piece, Vector3(x, 0.59, 0), Vector3(0.79, 1.18, 0.95), STONE)
				_box(piece, Vector3(x, 0.07, 0), Vector3(0.94, 0.14, 1.08), STONE.darkened(0.13))
			_box(piece, Vector3(0, 1.18, 0), Vector3(2.71, 0.34, 0.96), STONE)
			_box(piece, Vector3(0, 1.53, 0), Vector3(1.84, 0.39, 0.76), WOOD)
			_gable(piece, Vector3(0, 1.73, 0), Vector3(2.35, 0.40, 1.13), ROOF)
	return piece


func _box(parent: Node3D, center: Vector3, dimensions: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	_add_mesh(parent, center, mesh, color)


func _gable(parent: Node3D, center: Vector3, dimensions: Vector3, color: Color) -> void:
	var half := dimensions * 0.5
	var vertices := [
		Vector3(-half.x, 0, half.z), Vector3(half.x, 0, half.z),
		Vector3(-half.x, 0, -half.z), Vector3(half.x, 0, -half.z),
		Vector3(0, dimensions.y, half.z), Vector3(0, dimensions.y, -half.z),
	]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in [0, 1, 4, 3, 2, 5, 0, 4, 5, 0, 5, 2, 1, 3, 5, 1, 5, 4, 0, 2, 3, 0, 3, 1]:
		surface.add_vertex(vertices[index])
	surface.generate_normals(true)
	_add_mesh(parent, center, surface.commit(), color)


func _add_mesh(parent: Node3D, center: Vector3, mesh: Mesh, color: Color) -> void:
	var instance := MeshInstance3D.new()
	instance.position = center
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	instance.material_override = material
	parent.add_child(instance)


class MinimapGlyph extends Node2D:
	const NAMES := ["home_city", "enemy_city", "gate", "army", "supply_camp", "objective", "alert"]
	var icon: String

	func _draw() -> void:
		match icon:
			"home_city", "enemy_city":
				# The upturned eaves echo the county office roof.
				_poly([8, 33, 16, 27, 21, 16, 43, 16, 48, 27, 56, 33, 56, 39, 8, 39])
				if icon == "home_city":
					_rect(15, 36, 34, 14)
				else:
					_rect(13, 36, 13, 14)
					_rect(38, 36, 13, 14)
			"gate":
				_poly([8, 14, 17, 14, 17, 21, 27, 21, 27, 14, 37, 14, 37, 21, 47, 21, 47, 14, 56, 14, 56, 50, 43, 50, 43, 38, 38, 32, 26, 32, 21, 38, 21, 50, 8, 50])
			"army":
				_rect(14, 8, 7, 48)
				_poly([22, 10, 55, 24, 22, 39])
			"supply_camp":
				_poly([8, 50, 31, 13, 35, 13, 53, 50, 39, 50, 32, 33, 24, 50])
			"objective":
				draw_polyline(PackedVector2Array([Vector2(32, 9), Vector2(55, 32), Vector2(32, 55), Vector2(9, 32), Vector2(32, 9)]), Color.WHITE, 6, true)
			"alert":
				_poly([24, 8, 40, 8, 36, 39, 28, 39])
				draw_circle(Vector2(32, 50), 6, Color.WHITE, true, -1, true)

	func _rect(x: float, y: float, width: float, height: float) -> void:
		draw_rect(Rect2(x, y, width, height), Color.WHITE)

	func _poly(coordinates: Array) -> void:
		var points := PackedVector2Array()
		for i in range(0, coordinates.size(), 2):
			points.append(Vector2(coordinates[i], coordinates[i + 1]))
		draw_colored_polygon(points, Color.WHITE)
