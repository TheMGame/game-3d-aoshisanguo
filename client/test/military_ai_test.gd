extends SceneTree
## Godot --headless --path client --script res://test/military_ai_test.gd

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const AI := preload("res://scripts/rts/match/military_ai.gd")
var game: Opening
var ui: Control
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1
	return ok


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 3, "ai": 2, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	_test_groups()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Military AI: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _men(side: int) -> Array[RtsUnit]:
	return game.units.filter(func(u): return u.side == side and u.kind in RtsUnit.SOLDIERS)


func _test_groups() -> void:
	var soldiers := _men(1)
	var small := _men(2)
	if not check(soldiers.size() == 6 and small.size() == 6, "Opening armies"):
		return
	var captain: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 1).front()
	var city := captain.map_index
	var ballista := game.spawn_unit("ballista", 1, city, captain.position)
	var stones := game.spawn_unit("catapult", 1, city, captain.position + Vector3(7, 0, 0))
	var fire := game.spawn_unit("thunder_cart", 1, city, captain.position)
	AI.advance(game, 1)
	check(soldiers.all(func(u): return u.commander == null), "Appointment does not form a squad")
	small[0].in_training = true
	small[1].in_training = true
	soldiers[5].in_training = true
	AI.advance(game, 1248)
	for soldier in soldiers + small:
		soldier.in_training = false
	check(soldiers.filter(func(u): return u.has_meta("muster_city")).size() == 5, "Only ground soldiers enrolled")
	var data := Snapshot.new().capture(ui)
	var objects := [captain, ballista, stones, fire].map(func(u): return game.units.find(u))
	if not check(Snapshot.valid(data) and Snapshot.new().restore(ui, data), "Restore while list is pending"):
		return
	captain = game.units[objects[0]]
	ballista = game.units[objects[1]]
	stones = game.units[objects[2]]
	fire = game.units[objects[3]]
	soldiers = _men(1)
	small = _men(2)
	check(soldiers[0].get_meta("muster_city", -1) == city and not soldiers[5].has_meta("muster_city"), "Restore list membership")
	AI.advance(game, 1491)
	check(soldiers[0].commander == null, "No early formation")
	AI.advance(game, 1492)
	check(small.all(func(u): return u.commander == null), "Four enrolled soldiers cannot form a squad")
	check(soldiers[0].commander == captain and soldiers[4].commander == captain and soldiers[5].commander == null,
			"Five enrolled soldiers join, a late arrival waits")
	check(stones.commander == captain and ballista.commander == null and fire.commander == null,
			"Class 108 is preferred over a closer ballista, no class 109 in this request")
	check(game.units.all(func(u): return not u.has_meta("muster_city")), "Consume reserve list")
	_test_regroup(soldiers, captain, stones)
	var other: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 2).front()
	other.in_training = true
	AI.advance(game, 1248 + 2184)
	AI.advance(game, 1492 + 2184)
	check(small[0].commander == null and small[1].commander == small[0] and small[5].commander == small[0],
			"First available soldier heads a squad without a general")
	check(soldiers[5].commander == null and soldiers[0].commander == captain, "Existing squads not broken up to reassign one reserve")


func _test_regroup(soldiers: Array[RtsUnit], captain: RtsUnit, stones: RtsUnit) -> void:
	var city := captain.map_index
	var region := game.maps[city]
	var start := region.cell_center(region.world_to_cell(captain.position))
	soldiers[0].position = start + Vector3(6, 0, 6)
	soldiers[1].position = start + Vector3(6, 0, 7)
	soldiers[2].position = start + Vector3(7, 0, 8)
	var independent := RtsOrder.new(RtsOrder.Kind.MOVE, city, start + Vector3(2, 0, 0))
	game.command(soldiers[2], independent, false, 1)
	var field := game.spawn_unit("archer", 1, 1, game.maps[1].cell_center(Vector2i(60, 60)))
	field.commander = captain
	stones.position = start + Vector3(6, 0, 7)
	AI.advance(game, 2184 + 111)
	check(soldiers[1].orders.is_empty() and field.orders.is_empty(), "Wait for the idle check")
	AI.advance(game, 2184 + 112)
	check(soldiers[0].orders.is_empty(), "A twelve-cell Manhattan gap is accepted")
	check(soldiers[1].orders.size() == 1 and soldiers[1].orders[0].point == start, "A thirteen-cell gap triggers regrouping")
	check(soldiers[2].orders[0] == independent, "Existing orders survive")
	check(field.orders.size() == 1 and field.orders[0].map_index == city, "Cross-map stragglers use real travel orders")
	check(stones.orders.is_empty(), "Engine uses a separate clock")
	AI.advance(game, 2184 + 1050)
	check(stones.orders.size() == 1 and stones.orders[0].point == start, "Engine check on day four")
	game.command(captain, RtsOrder.new(RtsOrder.Kind.MOVE, city, start + Vector3(3, 0, 0)), false, 1)
	check(not game.combat.idle_command(soldiers[0], 0.1), "Computer squad does not use continuous player following")
	var player: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 0).front()
	var guard := _men(0)[0]
	guard.commander = player
	guard.position = player.position + Vector3(4, 0, 0)
	game.command(player, RtsOrder.new(RtsOrder.Kind.MOVE, 0, player.position + Vector3(2, 0, 0)))
	check(game.combat.idle_command(guard, 0.1) and guard.intent.begins_with("跟随"), "Player troops still follow a moving leader")
