extends SceneTree
## Godot --headless --path client --script res://test/village_response_test.gd [-- --terrain-3d]
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const UnitState := preload("res://scripts/rts/save/unit_state.gd")
const FIELD := RtsMatch.CityConnections.FIELD
const NORTH := Vector2i(69, 4)
var game: Opening
var region: RtsRegion
var site: RtsStructure
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _order(unit: RtsUnit, kind: RtsOrder.Kind, target: Node3D) -> RtsOrder:
	var order := RtsOrder.new(kind, FIELD, target.position, target)
	check(game.command(unit, order, false, unit.side), unit.kind + " accepts order")
	return order


func _spawn(kind: String, side: int, offset: Vector2i) -> RtsUnit:
	return game.spawn_unit(kind, side, FIELD, region.cell_center(NORTH + offset))


func _melee() -> void:
	game.set_village_owner(site, 0)
	var blade := _spawn("swordsman", 1, Vector2i(2, 2))
	var capture := _order(blade, RtsOrder.Kind.CAPTURE, site)
	var follow := RtsOrder.new(RtsOrder.Kind.MOVE, FIELD, region.cell_center(NORTH + Vector2i(5, 5)))
	game.command(blade, follow, true, blade.side)
	for tick in 100:
		game.advance(game.STEP_SECONDS)
		if site.health < site.data.hp:
			break
	check(site.health < site.data.hp, "Computer is striking the village")
	check(capture.village_scan_steps in range(25, 50), "Melee search interval is 25-49 steps")
	var hp := site.health
	var defender := _spawn("spearman", 0, Vector2i(2, 3))
	_order(defender, RtsOrder.Kind.ATTACK, blade)
	game.advance(game.STEP_SECONDS)
	check(blade.health < blade.data.hp and blade.transient_target == defender, "A melee hit interrupts the assault")
	check(blade.cooldown > 0 and defender.health == defender.data.hp, "Switching does not grant an extra swing")
	game.advance(1.6)
	check(defender.health < defender.data.hp and site.health == hp, "Counterattack damages the soldier instead of the village")
	check(blade.orders == [capture, follow], "The original queue survives the fight")
	game.combat._hit(defender, 10000)
	game.advance(2.0)
	check(blade.transient_target == null and site.health < hp, "Assault resumes after the defender dies")
	game.combat._hit(blade, 10000)


func _arrows() -> void:
	var bow := _spawn("archer", 1, Vector2i(4, 4))
	var order := _order(bow, RtsOrder.Kind.ATTACK, site)
	var hp := site.health
	game.advance(game.STEP_SECONDS)
	check(order.village_scan_steps in range(50, 75), "Bow search interval is 50-74 steps")
	game.advance(1.2 - game.STEP_SECONDS)
	check(site.health < hp, "Undisturbed computer archers finish drawing against buildings")
	order.village_scan_steps = 74
	var defender := _spawn("archer", 0, Vector2i(4, 8))
	_order(defender, RtsOrder.Kind.ATTACK, bow)
	for tick in 90:
		game.advance(game.STEP_SECONDS)
		if bow.health < bow.data.hp:
			break
	check(bow.health < bow.data.hp and bow.transient_target == defender, "An arrow impact identifies the actual shooter")
	check(bow.bow_target == site, "The archer finishes the arrow already drawn against the village")
	hp = site.health
	game.advance(2.5)
	check(site.health < hp and defender.health < defender.data.hp, "Archer releases the committed shot then returns fire")
	defender.clear_orders()
	defender.position = region.cell_center(NORTH + Vector2i(0, 25))
	game.advance(game.STEP_SECONDS)
	check(bow.transient_target == null and bow.orders.front() == order, "Loss of sight ends pursuit")
	game.combat._hit(bow, 10000)
	game.combat._hit(defender, 10000)


func _support() -> void:
	var blade := _spawn("swordsman", 1, Vector2i(2, 2))
	var bow := _spawn("archer", 1, Vector2i(4, 3))
	var separate := _spawn("archer", 1, Vector2i(3, 3))
	var rear := _spawn("spearman", 1, Vector2i(2, 17))
	var far := _spawn("spearman", 1, Vector2i(2, 33))
	var squad := [blade, bow, separate, rear, far]
	bow.commander = blade
	rear.commander = blade
	far.commander = blade
	for unit in squad:
		_order(unit, RtsOrder.Kind.CAPTURE, site)
	var first := _spawn("swordsman", 0, Vector2i(2, 3))
	var second := _spawn("spearman", 0, Vector2i(4, 4))
	far.position = first.position + Vector3.BACK * 30
	check(not game.combat._in_support_range(far, first), "A distance of exactly 30 is excluded")
	far.position -= Vector3.BACK
	check(game.combat._in_support_range(far, first), "A distance of 29 is included")
	far.position += Vector3.BACK
	game.combat._hit(blade, 10, false, first.side, Vector3.INF, first.kind, first)
	check(blade.transient_target == first and bow.transient_target == first and rear.transient_target == first,
			"Squadmates can close from outside their personal weapon range")
	check(separate.transient_target == null and far.transient_target == null, "A shared objective alone does not trigger a squad alert")
	game.combat._hit(bow, 10, false, second.side, Vector3.INF, second.kind, second)
	check(bow.transient_target == first, "Repeated hits do not keep switching a valid target")
	game.combat._hit(first, 10000)
	game.combat._hit(bow, 10, false, second.side, Vector3.INF, second.kind, second)
	check(bow.transient_target == second, "A new attacker can replace a casualty in the same tick")
	game.combat._hit(second, 10000)
	for unit in squad:
		game.combat._hit(unit, 10000)


func _search() -> void:
	var bow := _spawn("crossbowman", 1, Vector2i(4, 4))
	var order := _order(bow, RtsOrder.Kind.CAPTURE, site)
	var near := _spawn("swordsman", 0, Vector2i(4, 5))
	var worker := _spawn("worker", 0, Vector2i(4, 7))
	var mid := _spawn("spearman", 0, Vector2i(4, 8))
	var far := _spawn("archer", 0, Vector2i(4, 10))
	for unit in [near, mid, far]:
		unit.set_stance(RtsUnit.Stance.MANUAL)
	game.advance(game.STEP_SECONDS)
	check(bow.transient_target == mid and bow.bow_target == mid,
			"Independent scan favours reachable fighters over a closer worker, blind-zone target and farther fighter")
	var refs := [site, mid]
	var state := UnitState.capture(bow, func(node): return refs.find(node))
	check(UnitState.valid(state, game.maps.size()), "Counterattack state can be saved")
	bow.clear_orders()
	UnitState.restore(game, bow, state, func(id): return refs[id] if id >= 0 else null)
	check(bow.transient_target == mid and bow.bow_target == mid and bow.orders.front().target == site
			and bow.orders.front().village_scan_steps == order.village_scan_steps, "Restore keeps the enemy, village and search clock")
	state.orders[0].village_scan_steps = 75
	check(not UnitState.valid(state, game.maps.size()), "Reject an invalid search clock")
	state.orders[0].erase("village_scan_steps")
	check(UnitState.valid(state, game.maps.size()), "Older saves without a search clock remain valid")
	for unit in [bow, near, worker, mid, far]:
		game.combat._hit(unit, 10000)


func _entrance() -> void:
	# Two front ranks can fit inside the same entrance cell but block its centre.
	var door := region.cell_center(NORTH + Vector2i(2, 1))
	var first := _spawn("swordsman", 1, Vector2i(2, 1))
	var second := _spawn("spearman", 1, Vector2i(2, 1))
	first.position = door + Vector3.FORWARD * 0.38
	second.position = door + Vector3.BACK * 0.38
	site.health = 2650
	game.advance(game.STEP_SECONDS)
	check(site.side == 0, "Standing in the doorway without an order does not capture")
	_order(first, RtsOrder.Kind.CAPTURE, site)
	_order(second, RtsOrder.Kind.CAPTURE, site)
	game.advance(game.STEP_SECONDS)
	check(site.side == 1 and site.health == 6650, "An ordered soldier inside the crowded entrance captures exactly once")
	game.combat._hit(first, 10000)
	game.combat._hit(second, 10000)


func _player_order() -> void:
	game.set_village_owner(site, 1)
	site.health = site.data.hp
	var player := _spawn("swordsman", 0, Vector2i(2, 2))
	var defender := _spawn("spearman", 1, Vector2i(2, 3))
	var order := _order(player, RtsOrder.Kind.CAPTURE, site)
	_order(defender, RtsOrder.Kind.ATTACK, player)
	var hp := site.health
	game.advance(1.6)
	check(player.health < player.data.hp and player.transient_target == null and player.orders.front() == order
			and site.health < hp and defender.health == defender.data.hp, "A player's explicit village order still takes priority")


func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "fog": false, "terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui._switch(FIELD)
	await process_frame
	region = game.maps[FIELD]
	for item in game.structures:
		if item.kind == "village" and region.world_to_cell(item.position) == NORTH:
			site = item
	_melee()
	_arrows()
	_support()
	_search()
	_entrance()
	_player_order()
	ui.queue_free()
	await process_frame
	print("Village response: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
