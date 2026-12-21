extends SceneTree
## Godot --headless --path client --script res://test/city_combat_test.gd
## 争雄岁月 uses source slot 2 for 绵竹. Runtime map 1 holds the field.
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const CITY := 3
const ENEMY := 2
var game: Opening
var ui: Control
var hand: Control
var lane: Vector2i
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
	root.size = Vector2i(1600, 900)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 3, "ai": 2, "fog": "--fog" in OS.get_cmdline_user_args(),
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	game.config.opponent_scout_seconds = INF
	ui.set_process(false)
	ui._keys = ui.DEFAULT_KEYS.duplicate()
	hand = ui.hand
	hand.set_process(false)
	ui._switch(CITY)
	await process_frame
	lane = _find_lane()
	if check(lane.x >= 0 and game.config.maps[CITY].label == "绵竹"
			and game.city_gate(CITY).side == ENEMY, "Open lane inside hostile Mianzhu"):
		if "--loggers" in OS.get_cmdline_user_args():
			_loggers()
		elif game.skirmish.fog:
			_limits()
		else:
			_play()
	ui.queue_free()
	await process_frame
	await process_frame
	print("City combat: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _find_lane() -> Vector2i:
	var region := game.maps[CITY]
	var wall := game._gate_posts[CITY].wall
	for z in range(46, 64):
		for x in range(40, 86):
			var strip := Rect2i(x, z, 15, 3)
			if region.is_free(strip) and not wall.is_exterior(region.cell_center(strip.position)) \
					and not wall.is_exterior(region.cell_center(strip.end - Vector2i.ONE)):
				return strip.position + Vector2i.ONE
	return Vector2i(-1, -1)


func _at(offset: int) -> Vector3:
	return game.maps[CITY].cell_center(lane + Vector2i.RIGHT * offset)


func _select(unit: RtsUnit) -> void:
	ui._choose([unit] as Array[RtsUnit], false)
	ui._refresh_text()


func _point(target: Node3D, height: float) -> Vector2:
	game.center_camera(target.global_position)
	var screen := game.camera().unproject_position(target.global_position + Vector3.UP * height)
	hand.scan(screen, 0.1)
	return screen


func _click(screen: Vector2, button := MOUSE_BUTTON_RIGHT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = screen
		event.global_position = screen
		event.button_index = button
		event.pressed = down
		root.push_input(event, true)


func _attacking(unit: RtsUnit, target: Node3D) -> bool:
	return not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.ATTACK \
			and unit.orders[0].target == target and unit.orders[0].map_index == CITY


func _hit(target: RtsUnit) -> bool:
	var before := target.health
	for tick in 180:
		game.advance(Opening.STEP_SECONDS)
		if target.health < before:
			return true
	return false


func _engage(fighter: RtsUnit, target: RtsUnit) -> void:
	var label := "%s vs %s" % [fighter.kind, target.kind]
	fighter.clear_orders()
	fighter.position = _at(2)
	target.clear_orders()
	target.position = _at(6)
	game._update_exploration()
	_select(fighter)
	var screen := _point(target, target.display_scale)
	check(ui.play_rect().has_point(screen) and ui._unit_at(screen, 1) == target, label + " picks the visible enemy")
	check(hand.icon() == hand.SWORD and hand.target == target, label + " offers a sword")
	_click(screen)
	check(_attacking(fighter, target), label + " right-click issues a direct attack")
	check(_hit(target), label + " deals damage inside the city")
	fighter.clear_orders()
	check(_hit(target) and fighter.transient_target == target and fighter.orders.is_empty(),
			label + " reacquires and strikes when idle")


func _attack_move(fighter: RtsUnit, target: RtsUnit) -> void:
	fighter.clear_orders()
	fighter.position = _at(1)
	target.position = _at(10)
	_select(fighter)
	game.center_camera(_at(6))
	var key := InputEventKey.new()
	key.physical_keycode = KEY_A
	key.pressed = true
	root.push_input(key, true)
	var screen := game.camera().unproject_position(_at(12))
	hand.scan(screen, 0.1)
	check(ui.order_mode == "attack_move" and hand.icon() == hand.SWORD, "A arms the sword in a city")
	_click(screen, MOUSE_BUTTON_LEFT)
	check(not fighter.orders.is_empty() and fighter.orders[0].kind == RtsOrder.Kind.ATTACK_MOVE
			and fighter.orders[0].map_index == CITY, "Left click orders an attack-move inside the city")
	check(_hit(target) and fighter.position.distance_to(_at(1)) > 1.0 and fighter.transient_target == target,
			"Advance into range and engage the worker on the way")


func _loggers() -> void:
	# Keep the enemy workers on their real AI gather/delivery orders.
	var workers := game.units.filter(func(u): return u.map_index == CITY and u.kind == "worker")
	var party: Array[RtsUnit] = [game.units[5], game.units[6], game.units[8]]
	var homes := party.map(func(u): return u.position)
	for action in ["chop_tree_2", "carry_walk"]:
		var working: Array[RtsUnit] = []
		for step in 240:
			game.advance(0.24)
			working = workers.filter(func(w): return w._model.current_action == action)
			if not working.is_empty():
				break
		if not check(not working.is_empty(), "Computer workers reach " + action):
			return
		var origin := working[0].position + Vector3.LEFT * 6.0
		for i in party.size():
			var at := origin + Vector3.BACK * i
			game._cross_gate(party[i], RtsOrder.new(RtsOrder.Kind.MOVE, CITY, at), CITY, at)
		game._update_exploration()
		ui._choose(party, false)
		ui._refresh_text()
		var screen := _point(working[0], working[0].display_scale)
		var target := hand.target as RtsUnit
		if not check(target in workers and hand.icon() == hand.SWORD, "Sword over " + action):
			return
		if action == "chop_tree_2":
			_click(screen)
			check(party.all(func(u): return _attacking(u, target)) and _hit(target), "Focus fire on a real lumberjack")
		else:
			var hp: float = workers.reduce(func(total, w): return total + w.health, 0.0)
			game.advance(2.8)
			var remaining: float = workers.reduce(func(total, w): return total + w.health, 0.0)
			check(remaining < hp and party.all(func(u): return u.orders.is_empty()),
					"Hit moving porters without issuing a combat order")
		for i in party.size():
			party[i].clear_orders()
			game._cross_gate(party[i], RtsOrder.new(RtsOrder.Kind.MOVE, 0, homes[i]), 0, homes[i])


func _limits() -> void:
	var worker: RtsUnit = game.units.filter(func(u): return u.map_index == CITY and u.kind == "worker")[0]
	worker.clear_orders()
	worker.position = _at(11)
	var soldier := game.units[6]
	game._update_exploration()
	check(not worker.visible and not game.can_attack_at(soldier, CITY, worker), "No targeting into another city")
	game._cross_gate(soldier, RtsOrder.new(RtsOrder.Kind.MOVE, CITY, _at(0)), CITY, _at(0))
	_select(soldier)
	var screen := _point(worker, worker.display_scale)
	var order := RtsOrder.new(RtsOrder.Kind.ATTACK, CITY, worker.position, worker)
	check(hand.icon() == hand.POINT and not game.command(soldier, order)
			and not game.combat.opportunistic_attack(soldier, game.STEP_SECONDS), "No targeting before the fog clears")
	game._update_exploration()
	hand.scan(screen, 0.1)
	check(worker.visible and hand.icon() == hand.SWORD, "Sword when sight reaches the worker")
	game.advance(game.STEP_SECONDS)
	check(soldier.transient_target == worker and soldier.orders.is_empty(), "Automatic acquisition at eleven tiles")
	var post := game._gate_posts[CITY]
	worker.position = post.inside
	game._update_exploration()
	game.advance(game.STEP_SECONDS)
	check(not worker.visible and soldier.transient_target == null, "Stop pursuing after losing sight")

	soldier.clear_orders()
	# Stand within sight of the other side. The normal muster point is more
	# than twelve tiles from the inner landing in Mianzhu.
	soldier.position = post.approach.lerp(post._contact, 0.5)
	worker.position = post.inside
	game._update_exploration()
	post.gate.open_ticks = 100
	post.gate.set_open(true)
	game.advance(0.9)
	order = RtsOrder.new(RtsOrder.Kind.ATTACK, CITY, worker.position, worker)
	check(worker.visible and post.gate.is_passable() and not post.gate.broken and post.wall.is_exterior(soldier.position)
			and not post.wall.is_exterior(worker.position), "The defenders open an intact gate")
	check(not game.can_attack_at(soldier, CITY, worker) and not game.command(soldier, order)
			and soldier.transient_target == null, "No explicit or automatic pursuit through the intact wall")
	game.damage_gate(CITY, 20000)
	game._update_exploration()
	check(worker.visible and game.can_attack_at(soldier, CITY, worker) and game.command(soldier, order),
			"Attack across the breach")
	check(_hit(worker), "Breach lets the attacker actually reach the target")


func _play() -> void:
	var laborer := game.units[0]
	var general := game.units[5]
	var guard := game.units[6]
	var worker: RtsUnit = game.units.filter(func(u): return u.map_index == CITY and u.kind == "worker")[0]
	var defender: RtsUnit = game.units.filter(func(u): return u.map_index == CITY and u.kind == "spearman")[0]
	var origin := worker.position
	worker.clear_orders()
	worker.position = _at(4)
	# Stage the real opening units inside the wall, apart from the other defenders.
	var arrival := RtsOrder.new(RtsOrder.Kind.MOVE, CITY, _at(0))
	game._cross_gate(laborer, arrival, CITY, _at(0))
	_select(laborer)
	var screen := _point(worker, worker.display_scale)
	check(ui._unit_at(screen, 1) == worker and hand.icon() == hand.POINT, "Workers cannot initiate an attack")
	_click(screen)
	check(not _attacking(laborer, worker), "A civilian receives no hostile order")
	laborer.clear_orders()
	var hp := worker.health
	game.advance(1.8)
	check(worker.health == hp and laborer.transient_target == null, "Idle workers never engage one another")

	for fighter in [general, guard]:
		var home: Vector3 = fighter.position
		game._cross_gate(fighter, arrival, CITY, _at(2))
		_select(fighter)
		screen = _point(laborer, laborer.display_scale)
		check(ui._unit_at(screen, 0) == laborer and hand.icon() == hand.POINT, fighter.kind + " sees a friendly worker")
		_click(screen)
		check(not _attacking(fighter, laborer), "Right-click never targets a friendly unit")
		var before: float = fighter.health
		_engage(fighter, worker)
		if fighter == guard:
			_attack_move(guard, worker)
		check(fighter.health == before and laborer.health == laborer.data.hp, "No civilian retaliation or friendly damage")
		worker.position = origin
		var post := defender.position
		_engage(fighter, defender)
		check(defender.transient_target == fighter and fighter.health < before, "Idle city defenders fight the invader")
		defender.clear_orders()
		defender.position = post
		if fighter == general:
			fighter.clear_orders()
			game._cross_gate(fighter, RtsOrder.new(RtsOrder.Kind.MOVE, 0, home), 0, home)

	guard.clear_orders()
	var court := game.first_building("office", CITY, ENEMY)
	screen = _point(court, 1.0)
	check(ui._structure_at(screen, game.ground_point(screen), 1) == court and ui._unit_at(screen, 1) == null,
			"The pointer hits the enemy court without a unit in front")
	_click(screen)
	check(hand.icon() == hand.POINT and not _attacking(guard, court), "Ordinary enemy buildings remain protected")
	var gate := game.city_gate(CITY)
	screen = _point(gate, 5.0)
	_click(screen)
	check(hand.icon() == hand.SWORD and _attacking(guard, gate), "The enemy gate is still attackable")
