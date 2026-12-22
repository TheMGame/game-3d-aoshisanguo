extends SceneTree
## Headless verification for the unified original data loader, appearance slots and map browser.

const BROWSER_SCENE := preload("res://scenes/original/map_browser.tscn")
const MapBrowser := preload("res://scripts/original/map_browser.gd")

var passed := 0
var failed := 0


func check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		push_error("FAIL: " + msg)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("res://data/original/catalog.json"):
		print("original_map_browser_test: SKIP — missing client/data/original (run tools/original/import_all.py <install>)")
		quit(0)
		return
	var browser := BROWSER_SCENE.instantiate() as MapBrowser
	root.add_child(browser)
	await process_frame

	check(browser.data.scenes_list.size() == 91, "expected 91 scenes, got %d" % browser.data.scenes_list.size())
	check(browser.data.missions_list.size() == 37, "expected 37 missions, got %d" % browser.data.missions_list.size())
	check(browser.data.models_by_id.size() == 273, "expected 273 models, got %d" % browser.data.models_by_id.size())

	# Default scene should be Langzhong (128x128, 380 objects, 13812 walkable cells).
	check(str(browser.current_scene.get("id", "")) == "small17_langzhong_128", "default scene is Langzhong")
	check(browser.current_objects.size() == 380, "Langzhong base objects == 380, got %d" % browser.current_objects.size())
	var stats: Dictionary = browser.current_scene.get("stats", {})
	check(int(stats.get("walkable_cells", 0)) == 13812, "Langzhong walkable == 13812")

	# Overlay Multi03(4) mission onto Langzhong (adds county office + recruitment arch).
	check(browser.open_scene("small17_langzhong_128", "Multi03(4)"), "open Langzhong with Multi03(4)")
	check(browser.current_objects.size() == 382, "Langzhong + Multi03(4) objects == 382, got %d" % browser.current_objects.size())

	# Inspect county office at (59, 30) and verify mask + inspector text.
	browser.inspect_cell(Vector2i(59, 30), Vector3(59.5, 0.0, 30.5))
	check(str(browser.selected_object.get("model", "")) == "MODEL-007", "selected office MODEL-007")
	check(browser._mask_mesh.mesh != null, "selection mask mesh built")
	check("MODEL-007" in browser._inspector.text and "县衙" in browser._inspector.text, "inspector shows MODEL-007 & 县衙")
	check("ORIGINAL" in browser._inspector.text, "inspector shows provenance tags")

	# Test force placeholder mode: every object becomes a labeled Placeholder cube.
	browser.force_placeholder = true
	browser._rebuild_objects()
	var ph_nodes := 0
	for child in browser._objects_root.get_children():
		if bool(child.get_meta("is_placeholder", false)):
			ph_nodes += 1
	check(ph_nodes == 382, "force_placeholder created 382 Placeholder nodes, got %d" % ph_nodes)
	browser.force_placeholder = false

	# Test a 256x256 campaign map.
	check(browser.open_scene("cao_lev5_256_256"), "open 256x256 scene cao_lev5_256_256")
	check(int(browser.current_scene.get("width", 0)) == 256 and int(browser.current_scene.get("height", 0)) == 256,
		"cao_lev5_256_256 dimensions 256x256")
	check(browser.current_objects.size() == 1942, "cao_lev5_256_256 objects == 1942, got %d" % browser.current_objects.size())

	# Test ground atlas texture exists and loads cleanly.
	var atlas := browser.data.get_atlas_texture()
	check(atlas != null and atlas.get_width() == 96 * 32, "ground atlas texture loaded (width=%d)" % (atlas.get_width() if atlas else 0))

	browser.queue_free()
	print("original_map_browser_test: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
