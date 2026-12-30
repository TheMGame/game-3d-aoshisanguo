extends SceneTree

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Maps := preload("res://scripts/rts/map/skirmish_maps.gd")
var failures := 0
var routes := 0
var added := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var missions := Maps.missions()
	for enabled in [true, false]:
		for i in missions.size():
			var cap: int = missions[i].cities.size()
			var game := Opening.new()
			game.mission_file = "res://data/mvp/multi03_buildings.json"
			game.skirmish = Lobby.DEFAULTS.duplicate()
			game.skirmish.merge({"map":i, "cities":cap, "ai":cap-1, "statues":enabled, "terrain_3d":false}, true)
			game.opening_seed = 794
			game.auto_economy = false
			root.add_child(game)
			game.set_physics_process(false)
			if game.loading:
				await game.initialized
			_check_world(game, i, enabled, cap)
			game.queue_free()
			await process_frame
			await process_frame
	print("Statue maps: %d worlds, %d added heads, %d routes, %d failures" % [missions.size()*2, added, routes, failures])
	quit(int(failures > 0))


func _check_world(game: Opening, index: int, enabled: bool, cap: int) -> void:
	var heads := game.statues.heads
	var field := game.maps[1]
	var exits := {}
	var problems := []
	for link in game.passages.links:
		if link.from == 1:
			exits[link.to] = link.entry
	if exits.size() != cap:
		problems.append("exits")
	var authored := 0
	for i in game.maps.size():
		var region := game.maps[i]
		if not enabled:
			for node in region.placements.get_children():
				if node.get_meta("model_id", "") in ["MODEL-141", "MODEL-142", "MODEL-143", "MODEL-144"]:
					problems.append("option off")
			continue
		var scene: String = region.layout.source_objects.map_id
		var original: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/skirmish/%s.json" % scene))
		for obj in original.objects:
			if obj[1] != 144:
				continue
			authored += 1
			var key := "%d/%d" % [i,obj[0]]
			if not heads.has(key) or not Vector2(heads[key].position.x, heads[key].position.z).is_equal_approx(Vector2(obj[2],obj[3])):
				problems.append("authored " + key)
	var seen := {}
	var extras := 0
	for key: String in heads:
		var head: Node3D = heads[key]
		if key.begins_with("field/"):
			extras += 1
		if head.get_meta("statue_map") != 1:
			continue
		var cell := field.world_to_cell(head.position)
		if not field.is_open(cell) or seen.has(cell):
			problems.append("invalid cell " + key)
		seen[cell] = true
		for city in exits:
			routes += 1
			if field.route(exits[city], cell).is_empty():
				problems.append("route %d to %s" % [city, key])
	added += extras
	if enabled and (extras != cap or heads.size() != cap + authored):
		problems.append("head count")
	if not enabled and (not game.statues.bodies.is_empty() or not heads.is_empty()):
		problems.append("registry")
	print("Map %d option %s authored %d extra %d issues %s" % [index, enabled, authored, extras, problems])
	if not problems.is_empty():
		failures += 1
