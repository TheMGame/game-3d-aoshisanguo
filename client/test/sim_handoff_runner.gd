extends SceneTree
## Headless runner invoked by tools/original/godot_sim_adapter.py.
## Usage: godot --headless --path client --script res://test/sim_handoff_runner.gd -- <in.json> <out.json>

const SimWorld := preload("res://scripts/sim/sim_world.gd")


static func _normalize_ints(v: Variant) -> Variant:
	if v is float:
		if is_finite(v) and v == floor(v):
			return int(v)
		return v
	if v is Array:
		var out: Array = []
		for item in v:
			out.append(_normalize_ints(item))
		return out
	if v is Dictionary:
		var out: Dictionary = {}
		for k in v.keys():
			out[k] = _normalize_ints(v[k])
		return out
	return v


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("Expected <input_json> <output_json> after --")
		quit(2)
		return
	var in_path := args[0]
	var out_path := args[1]
	var raw_text := FileAccess.get_file_as_string(in_path)
	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Array):
		push_error("Input JSON must be an array of scenario dicts")
		quit(2)
		return
	var world := SimWorld.new()
	if not world.rules.load_tables("res://data/original/handoff"):
		push_error("Failed to load handoff data tables from res://data/original/handoff")
		quit(2)
		return
	var results: Dictionary = {}
	for raw_scene in parsed:
		var scene: Dictionary = _normalize_ints(raw_scene)
		var sid := str(scene.get("id", ""))
		results[sid] = _normalize_ints(world.evaluate_handoff_scenario(scene))
	var out_file := FileAccess.open(out_path, FileAccess.WRITE)
	if out_file == null:
		push_error("Failed to open output file: " + out_path)
		quit(2)
		return
	out_file.store_string(JSON.stringify(results))
	out_file.close()
	quit(0)
