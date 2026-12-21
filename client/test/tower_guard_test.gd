extends SceneTree
## Godot --headless --path client --script res://test/tower_guard_test.gd -- --terrain-3d
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Passage := preload("res://scripts/rts/map/tower_passage.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
var game: Opening
var post: Opening.GatePost
var tower: Node3D
var checks := 0
var failures := 0
var arrows: Array[Vector3] = []
var bolts: Array[Vector3] = []


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 0, "cities": 2, "ai": 0, "fog": true,
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	game.config.opponent_scout_seconds = INF
	await process_frame
	post = game._gate_posts[0]
	for building in post.battlements.towers:
		if absf(building.global_position.x - 70.5) < 1.0:
			tower = building
	check(tower != null, "The tower beside Tongguan's eastern shoulder exists")
	if tower != null:
		_openings()
		_defense(ui)
	print("Tower guards %d/%d checks passed" % [checks - failures, checks])
	ui.queue_free()
	await process_frame
	quit(int(failures > 0))


func _openings() -> void:
	var model := tower as MeshInstance3D
	var triangles := model.mesh.generate_triangle_mesh()
	for index in 2:
		for exterior in [true, false]:
			var start := Passage.port(index, exterior)
			var direction := Vector3.FORWARD if exterior else Vector3.BACK
			for height: float in [-0.42, 0.0, 0.42]:
				var at := start - direction + Vector3.UP * height
				check(triangles.intersect_ray(at, direction).is_empty(), "An arrow can pass through both faces")
			check(not triangles.intersect_ray(start - direction + Vector3.RIGHT * 0.82, direction).is_empty(),
					"Solid brickwork beside the arch")


func _station(kind: String) -> RtsUnit:
	var u := game.spawn_unit(kind, 0, 0, post.inside)
	check(game.command(u, RtsOrder.new(RtsOrder.Kind.GARRISON, 0, post.gate.global_position, post.gate)), "Enter gate")
	game.advance(0.5)
	check(u.garrison_gate == post.gate and u.indoors and not u.visible, "Defender is inside the gate")
	return u


func _aim(index: int, exterior: bool, distance: float) -> Vector3:
	var p := tower.to_global(Passage.port(index, exterior))
	var n := tower.global_basis.z.normalized() * (1.0 if exterior else -1.0)
	return post.region.surface_position(p + n * distance)


func _defense(ui: Control) -> void:
	game.combat.arrow_fired.connect(func(_index: int, origin: Vector3): arrows.append(origin))
	game.combat.bolt_fired.connect(func(_index: int, origin: Vector3): bolts.append(origin))
	var enemy := game.spawn_unit("worker", 1, 0, _aim(0, true, 4.0))
	enemy.health = 4000.0
	game.advance(0.5)
	check(arrows.is_empty(), "Unstaffed stone towers never fire")
	var swordsman := _station("swordsman")
	check(arrows.is_empty() and bolts.is_empty(), "Melee troops do not create arrows")
	enemy.position = _aim(0, true, 9.0)
	var ally := game.spawn_unit("worker", 0, 0, _aim(0, true, 3.0))
	var bow := _station("archer")
	var second := _station("archer")
	check(arrows.is_empty(), "An archer cannot fire beyond its range")
	check(ally.health == ally.data.hp, "Nearby friendly troops are safe")
	ally.position = game.home.position
	enemy.position = _aim(0, true, 4.0)
	game._update_exploration()
	var blocker := Rect2i(post.region.world_to_cell(_aim(0, true, 2.5)) - Vector2i.ONE, Vector2i(3, 3))
	post.region.occupy(blocker, 1)
	game.advance(0.5)
	check(arrows.is_empty(), "An intervening building stops the shot")
	post.region.occupy(blocker, -1)
	var before := enemy.health
	game.advance(0.35)
	check(arrows.size() == 2, "Both front ports can fire once in the same volley")
	for index in 2:
		check(arrows.any(func(p): return p.distance_to(tower.to_global(Passage.port(index, true))) < 0.1),
				"Arrow starts at the exterior lip")
	game.advance(0.65)
	check(enemy.health < before and arrows.size() == 2, "Real arrows hit, respecting the archers' cooldown")
	enemy.position = _aim(1, false, 4.6)
	game._update_exploration()
	arrows.clear()
	game.advance(1.25)
	check(arrows.size() == 2, "Both rear ports shoot toward enemies inside the city")
	for index in 2:
		check(arrows.any(func(p): return p.distance_to(tower.to_global(Passage.port(index, false))) < 0.1),
				"Rear arrows clear the inner bank")
	enemy.position = post.region.surface_position(post.gate.to_global(Vector3(0, 0, 7.2)))
	game._update_exploration()
	arrows.clear()
	game.advance(1.55)
	check(arrows.size() == 2 and arrows.all(func(p): return absf(post.gate.to_local(p).x) < 2.0),
			"The gate gallery covers attackers directly in front of the doors")
	game.advance(0.4)
	check(game.release_gate(0, [swordsman, bow, second] as Array[RtsUnit]), "Release garrison")
	for u in [swordsman, bow, second]:
		u.position = game.home.position + Vector3.RIGHT * 6
	enemy.position = _aim(0, true, 7.0)
	var crossbow := _station("crossbowman")
	game.advance(0.45)
	check(bolts.size() == 3, "A crossbowman fires one three-bolt burst at long range")
	# Save just after the next volley starts. The two delayed bolts must
	# still be tied to their shooter when a breach interrupts the volley.
	for tick in 60:
		game.advance(Opening.STEP_SECONDS)
		if bolts.size() > 3:
			break
	check(bolts.size() == 4, "A fresh volley started")
	var crew_index := game.units.find(crossbow)
	var data := Snapshot.new().capture(ui)
	check(Snapshot.valid(data) and Snapshot.new().restore(ui, data), "Resume a tower volley")
	post = game._gate_posts[0]
	crossbow = game.units[crew_index]
	check(post.gate.garrison == [crossbow] and game.combat._arrows.size() == data.arrows.size(),
			"Loading replaces the old crew and projectiles")
	check(game.combat._arrows.filter(func(a): return a.get("guard") == crossbow).size() == 2,
			"Both unlaunched bolts still belong to the guard")
	game.damage_gate(0, 20000)
	check(crossbow.garrison_gate == null and post.gate.broken, "Gate breach evacuates the crew")
	crossbow.position = game.home.position
	bolts.clear()
	game.advance(2.0)
	check(bolts.is_empty(), "Breach stops further tower fire")
