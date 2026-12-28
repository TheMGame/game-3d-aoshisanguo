extends SceneTree
## Godot --headless --path client --script res://test/occlusion_capture_test.gd
## Manually drive the render controller even when the renderer is headless.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const MATCH := preload("res://scenes/mvp/multi03_opening.tscn")
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
	return ok


func _run() -> void:
	root.size = Vector2i(1601, 901)
	var ui := MATCH.instantiate()
	var game := ui.get_node("Match") as Opening
	root.add_child(ui)
	game.set_physics_process(false)
	var reveal := game._occlusion
	reveal.set_process(false)
	await process_frame
	var arch := game.first_building("arch", 0, 0)
	var worker := game.units[0]
	for unit in game.units:
		unit.visible = unit == worker
	worker.delivery_target = arch
	worker.position = arch.position + Vector3.LEFT
	var mesh := arch._model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var original_overlay := StandardMaterial3D.new()
	mesh.material_overlay = original_overlay
	var main := game.camera()
	var screen := main.get_viewport().get_visible_rect().size
	for zoom in [22.0, 42.0]:
		main.size = zoom
		for pan in [0.0, 0.4, 0.85]:
			game.center_camera(arch.position + Vector3.LEFT * zoom * pan)
			reveal._process(0.0)
			if not check(reveal.passes.has(arch.get_instance_id()), "An on-screen delivery needs a capture"):
				continue
			var capture: Dictionary = reveal.passes[arch.get_instance_id()]
			var extent := Vector2(capture.view.size)
			var uv: Vector4 = capture.material.get_shader_parameter("capture_uv")
			check(extent.x * extent.y < screen.x * screen.y * 0.5, "A small arch must not allocate a full-screen buffer")
			check(worker._capture_layers == capture.layer, "Only the worker's target layer is active")
			for point in [worker.position, worker.position + Vector3.UP * 2, arch.position + Vector3.RIGHT]:
				var pixel := main.unproject_position(point) / screen
				var sample := (pixel * Vector2(uv.x, uv.y) + Vector2(uv.z, uv.w)) * extent
				check(sample.distance_to(capture.camera.unproject_position(point)) < 0.01, "Crop matches screen pixels while panning and zooming")
	var previous: SubViewport = reveal.passes[arch.get_instance_id()].view
	main.size = 18.0
	game.center_camera(Vector3(12, 0, 12))
	reveal._process(0.0)
	check(reveal.passes.is_empty() and worker._capture_layers == 0, "Off-screen buildings release their layers")
	check(previous.is_queued_for_deletion() and mesh.material_overlay == original_overlay, "Free the buffer and restore the original overlay")
	arch.apply_faction(game.team_color)
	game.center_camera(arch.position)
	reveal._process(0.0)
	check(reveal.passes.size() == 1, "Returning to town resumes the capture")
	var trim := mesh.get_active_material(0).next_pass as ShaderMaterial
	check(trim != null and trim.get_shader_parameter("faction") == game.team_color, "Keep the arch trim during delivery")
	check(mesh.mesh.surface_get_material(0).next_pass == null, "Leave the shared arch material uncolored")
	arch.apply_faction(game.faction_color(1))
	check(reveal.passes.has(arch.get_instance_id()) and mesh.material_overlay == reveal.passes[arch.get_instance_id()].material,
			"Changing ownership keeps the worker visible")
	game.set_occlusion_reveal_enabled(false)
	reveal._process(0.0)
	check(reveal.passes.is_empty() and worker._capture_layers == 0 and mesh.material_overlay == original_overlay, "Turning reveal off releases the capture")
	trim = mesh.get_active_material(0).next_pass as ShaderMaterial
	check(trim != null and trim.get_shader_parameter("faction") == game.faction_color(1), "Keep the new owner's trim after release")
	ui.queue_free()
	await process_frame
	await process_frame
	print("Occlusion capture: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
