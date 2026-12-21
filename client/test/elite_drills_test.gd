extends SceneTree
## Godot --headless --path client --script res://test/elite_drills_test.gd

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json"))
	var definition: Dictionary = source.buildings.elite_barracks
	definition.staged_construction = true
	definition.seconds = 1.0
	var preview := RtsStructure.new()
	preview.configure("elite_barracks", 0, 0, definition, true, true)
	check(preview.elite_drills == null, "No actor or flags in the build preview")
	preview.free()
	var site := RtsStructure.new()
	root.add_child(site)
	site.configure("elite_barracks", 0, 0, definition, false)
	var fx := site.elite_drills
	fx.advance(0.25, "axeman")
	check(not fx.running and fx._soldier == null, "No actors during construction")
	site.advance_work(1.0)
	fx.advance(1.0, "")
	check(not fx.running and fx._soldier == null, "Empty and unpaid yards defer character loading")
	fx.advance(0.19, "axeman")
	check(fx._flags.size() == 2 and fx._flags[0].is_visible_in_tree(), "Both standards are raised")
	check(fx._flash.visible and fx._soldier.props.has("axe_1"), "First axe hit")
	fx.advance(0.20, "axeman")
	check(not fx._flash.visible, "Separate axe hits")
	fx.advance(0.05, "axeman")
	check(fx._flash.visible and fx._soldier.props.has("axe_2"), "Second axe hit")
	fx.advance(0.42, "gold_spearman")
	check(fx._flash.visible and fx._soldier.props.has("spear"), "Next recruit starts a new drill")
	fx.advance(0.49, "crossbowman")
	check(not fx._bolts[0].visible, "First bolt remains on the stock before frame 15")
	fx.advance(0.011, "crossbowman")
	check(fx._bolts[0].visible and not fx._bolts[1].visible, "First release")
	fx.advance(0.072, "crossbowman")
	check(fx._bolts[1].visible and not fx._bolts[2].visible, "Second release after three ticks")
	fx.advance(0.072, "crossbowman")
	check(fx._bolts[2].visible and not fx._flash.visible, "All three bolts in flight")
	var at := fx._soldier.anim.current_animation_position
	await process_frame
	check(fx._soldier.anim.current_animation_position == at, "A render frame alone cannot advance the drill")
	fx.advance(0.04, "crossbowman")
	check(fx._flash.visible, "The target reacts after the first bolt arrives")
	fx.advance(0.01, "gold_spearman")
	check(not fx._bolts[0].is_visible_in_tree() and not fx._flash.visible, "Role changes clear projectiles")
	fx.advance(0.0, "")
	check(not fx.running and not fx._flags[0].is_visible_in_tree(), "Cancelling clears the yard")
	site.hide()
	fx.advance(0.3, "axeman")
	check(not fx.running, "Hidden buildings do not animate")
	site.free()
	await process_frame
	print("Elite drills: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
