extends SceneTree
## godot --path client --headless -s res://test/pig_yard_test.gd
const Structure := preload("res://scripts/rts/buildings/rts_structure.gd")

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var farm := Structure.new()
	root.add_child(farm)
	farm.position = Vector3(17, 0, 23)
	for side in [5, 7]:
		var center := farm.position + Vector3(side * 4, 0, side)
		farm.add_plot("meat", Rect2i(0, 0, side, side), center)
		var plot: Dictionary = farm.plots.back()
		var stall := plot.base.get_child(0) as Node3D
		var thatch := stall.get_node("Thatch") as MeshInstance3D
		var herd := stall.get_node("FeedingHogs") as MultiMeshInstance3D
		var pigs := herd.multimesh
		check(thatch.get_active_material(0).albedo_texture != null, "Missing original roof atlas")
		for part: MeshInstance3D in [thatch, stall.get_node("Stalls")]:
			var extent := 0.0
			for point: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var offset := part.global_transform * point - center
				extent = maxf(extent, maxf(absf(offset.x), absf(offset.z)))
			check(extent <= side * 0.5, "Shelter or trough crosses plot edge")
		var initial_size: float = plot.yard.hog_transform(0).basis.get_scale().x
		for growth in [0.0, 0.5, 1.0]:
			plot.yard.set_stock(growth, false, 0.0)
			check(pigs.visible_instance_count == 3, "A new litter should fill all three stalls")
			var size: float = plot.yard.hog_transform(0).basis.get_scale().x
			check(is_equal_approx(size, initial_size), "The three feeding tracks keep their positions during growth")
			for i in 3:
				# The headless renderer discards GPU instance transforms.
				var pose: Transform3D = plot.yard.hog_transform(i)
				if DisplayServer.get_name() != "headless":
					check(pigs.get_instance_transform(i).is_equal_approx(pose), "Herd transform mismatch")
				var bounds := AABB(pose.origin, Vector3.ZERO)
				for point: Vector3 in pigs.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					bounds = bounds.expand(pose * point)
				var middle := (i - 1) * 0.737
				check(bounds.position.z > middle - 0.32 and bounds.end.z < middle + 0.32,
						"Hog crosses a stall partition")
				check(bounds.position.x > -0.95 and bounds.position.x < -0.72 and bounds.end.x < 0.213,
						"Snout must reach the trough and rump must stay inside")
				check(absf(bounds.position.y - 0.057) < 0.003 and bounds.end.y < 0.68,
						"Hooves must rest on the boards and back stay under the eaves")
		for amount in [120, 96, 80, 40, 1]:
			plot.yard.set_stock(1.0, true, amount / 120.0)
			check(pigs.visible_instance_count == 3, "All three feeding tracks stay visible until the pen is empty")
		for i in 3:
			var repeat_at: int = [19, 58, 85][i]
			plot.yard.feed(repeat_at * plot.yard.STEP)
			var pose: Vector3 = herd.material_override.get_shader_parameter("feeding_phase")
			check(is_zero_approx(pose[i]), "Second feeding pass starts in the first pose")
		plot.yard.feed(side)
		check(is_equal_approx(herd.material_override.get_shader_parameter("feed_time"), side),
				"Feeding motion must use the simulation clock")
		plot.yard.set_stock(1.0, true, 0.0)
		check(pigs.visible_instance_count == 0, "Last portion empties the shed")
		for ticks_left in [997, 799, 798, 500, 499, 1]:
			plot.yard.retire(ticks_left)
			var stage := 1 if ticks_left > 798 else (2 if ticks_left > 499 else 3)
			check(plot.yard._decay == stage, "Empty shed stage at %d remaining" % ticks_left)
	var first := farm.plots[0].base.find_child("FeedingHogs", true, false) as MultiMeshInstance3D
	check(is_equal_approx(first.material_override.get_shader_parameter("feed_time"), 5.0),
			"Different sheds should not share a clock")
	farm.add_plot("grain", Rect2i(0, 0, 6, 3), farm.position)
	var crop := farm.plots.back() as Dictionary
	for points in [0, 11, 12, 23, 24, 35, 36, 47, 48, 60, 61]:
		farm.crop_progress(2, points / 61.0)
		var expected := 4 if points == 61 else (3 if points >= 36 else (2 if points >= 24 else (1 if points >= 12 else 0)))
		check(crop.growth.get_shader_parameter("stage") == expected, "Field stage at growth %d" % points)
		check(crop.grown.visible == (expected > 0) and crop.base.visible, "Visible rows at growth %d" % points)
	for remaining in [4000, 2000, 1999, 1]:
		farm.crop_progress(2, 1.0, remaining)
		check(crop.growth.get_shader_parameter("stage") == (5 if remaining >= 2000 else 6), "Fallow stage at %d remaining" % remaining)
	farm.free()
	print("Pig yard checks: ", failures, " failures")
	quit(1 if failures else 0)
