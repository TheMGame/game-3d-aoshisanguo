extends SceneTree
## Exercise two-way gate traffic and a mixed group on one wall walk.
## Godot --headless --path client --script res://test/city_traffic_test.gd [-- --multi03]

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
var game: Opening
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)


func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2 if "--multi03" in OS.get_cmdline_user_args() else 0,
			"cities": 2, "ai": 0, "terrain_3d": true}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	_cross_gate()
	_deploy()
	ui.queue_free()
	await process_frame
	print("City traffic %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _march(party: Array[RtsUnit]) -> void:
	var gap := INF
	for tick in 1800:
		game.advance(Opening.STEP_SECONDS)
		for i in party.size():
			for j in i:
				var a := party[i]
				var b := party[j]
				gap = minf(gap, a.position.distance_to(b.position) - a.collision_radius() - b.collision_radius())
		if party.all(func(u): return u.orders.is_empty()):
			break
	check(gap > -0.01, "Bodies kept apart during the march, minimum gap %.3f" % gap)
	for unit in party:
		check(unit.orders.is_empty(), "%s stuck in %s at %s" % [unit.kind, unit.intent, unit.position])


func _cross_gate() -> void:
	var post := game._gate_posts[0]
	var party: Array[RtsUnit] = []
	var destinations: Array[Vector3] = []
	for i in 3:
		var offset := Vector3.RIGHT * (i - 1) * 2.0
		var worker := game.spawn_unit("worker", 0, 0, post.inside + offset)
		worker.cargo_material = 16
		worker.material_kind = "wood"
		party.append(worker)
		destinations.append(post.approach + offset + Vector3.BACK * 4.0)
		party.append(game.spawn_unit("swordsman", 0, 0, post.approach + offset))
		destinations.append(post.inside + offset + Vector3.FORWARD * 4.0)
	for i in party.size():
		check(game.command(party[i], RtsOrder.new(RtsOrder.Kind.MOVE, 0, destinations[i])), "Move across gate")
	_march(party)
	for unit in party:
		check(post.wall.is_exterior(unit.position) == (unit.kind == "worker"), "Each stream emerged on the correct side")


func _deploy() -> void:
	var post := game._gate_posts[0]
	var wing := post.battlements.wings[0]
	for other in post.battlements.wings:
		if other.slots.size() > wing.slots.size():
			wing = other
	var party: Array[RtsUnit] = []
	for kind in ["archer", "ballista", "spearman", "archer", "swordsman"]:
		var unit := game.spawn_unit(kind, 0, 0, wing.foot + Vector3.FORWARD * 2.0 * party.size())
		party.append(unit)
		check(game.command(unit, RtsOrder.new(RtsOrder.Kind.WALL, 0, wing.point(wing.landing))), "Deploy to wall")
	_march(party)
	for i in party.size():
		check(party[i].on_wall(), "Hold the parapet")
		var goal := wing.foot + Vector3.FORWARD * 5 + Vector3.RIGHT * (i - 2) * 2
		check(game.command(party[i], RtsOrder.new(RtsOrder.Kind.MOVE, 0, goal)), "Return to the city")
	var relief := game.spawn_unit("archer", 0, 0, wing.foot + Vector3.FORWARD * 2)
	check(game.command(relief, RtsOrder.new(RtsOrder.Kind.WALL, 0, wing.point(wing.landing))), "Relieve the outgoing guards")
	var idle := game.spawn_unit("worker", 0, 0, wing.foot)
	party.append(idle)
	party.append(relief)
	_march(party)
	party.pop_back()
	check(idle.position.distance_to(wing.foot) >= idle.collision_radius(), "An idle worker makes room for descending guards")
	check(party.all(func(u): return u.wall_lane == -1), "All units cleared the ramp")
	check(relief.on_wall(), "The waiting replacement resumed its original deployment")
