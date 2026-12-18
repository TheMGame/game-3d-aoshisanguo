extends SceneTree
## Run a graphical Godot build with --path client --script ../tools/map/preview_tree_library.gd.
## Keep the game shader, actual scale and a 30-degree orthographic view on every page.

const Trees := preload("res://scripts/rts/map/tree_library.gd")
const FIRST_PAGE := [187, 189, 190, 212, 192, 224, 227, 228, 231, 233, 195, 197, 199, 201, 205]
const NAMES := {
	"elm": "榆朴类", "oak": "栎树类", "broadleaf": "阔叶树", "red": "红叶树",
	"snag": "枯树", "gold": "黄叶树", "ochre": "秋树", "willow": "垂柳",
	"bamboo": "小竹", "canes": "大竹", "brush": "灌木",
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1500, 1050)
	root.msaa_3d = Viewport.MSAA_4X
	var lighting := WorldEnvironment.new()
	lighting.environment = Environment.new()
	lighting.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.environment.ambient_light_color = Color(0.77, 0.84, 0.96)
	lighting.environment.ambient_light_energy = 0.64
	lighting.environment.ssao_enabled = true
	root.add_child(lighting)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1, 0.93, 0.82)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 58
	sun.rotation_degrees = Vector3(-49, -58, 0)
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 0.5
	sun.shadow_blur = 0.45
	root.add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 19.5
	camera.rotation_degrees.x = -30
	camera.position = camera.basis.z * 28 + Vector3.UP * 2.15
	root.add_child(camera)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(120, 120)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#fcf2e2")
	mat.roughness = 1.0
	ground.mesh.material = mat
	root.add_child(ground)
	var font := SystemFont.new()
	font.font_names = ["Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC"]
	var names := {}
	var codes := FIRST_PAGE.duplicate()
	var library := Trees.LIBRARY.instantiate()
	for model: MeshInstance3D in library.get_children():
		var id := int(model.get_meta("extras").model_id)
		names[id] = NAMES[model.name.get_slice("_", 2)]
		if not FIRST_PAGE.has(id):
			codes.append(id)
	library.free()
	var folder := ProjectSettings.globalize_path("res://../temp")
	DirAccess.make_dir_recursive_absolute(folder)
	for page in ceili(codes.size() / 15.0):
		var group := Node3D.new()
		root.add_child(group)
		for i in mini(15, codes.size() - page * 15):
			var id: int = codes[page * 15 + i]
			var tree := Trees.make(id, 0)
			tree.position = Vector3((i % 5 - 2) * 5.4, 0, (floori(i / 5.0) - 1) * 12.9)
			group.add_child(tree)
			var label := Label.new()
			label.text = "%03d   %s" % [id, names[id]]
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.size.x = 260
			label.add_theme_font_override("font", font)
			label.add_theme_font_size_override("font_size", 19)
			label.add_theme_color_override("font_color", Color("#564630"))
			label.position = camera.unproject_position(tree.position) + Vector2(-130, 15)
			group.add_child(label)
		for frame in 5:
			await RenderingServer.frame_post_draw
		var path := folder.path_join("tree_catalog_%d.png" % (page + 1))
		if root.get_texture().get_image().save_png(path) != OK:
			quit(1)
			return
		print(path)
		group.free()
	quit()
