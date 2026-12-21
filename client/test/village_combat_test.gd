extends SceneTree
## Godot --headless --path client --script res://test/village_combat_test.gd [-- --terrain-3d]
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const FIELD := RtsMatch.CityConnections.FIELD
const LAKE := Vector2i(65, 73)
var game: Opening
var site: RtsStructure
var region: RtsRegion
var hits: Dictionary[RtsUnit, Vector3] = {}
var impacts: Array[Vector3] = []
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _attacker(kind: String, offset: Vector2i, person := -1) -> RtsUnit:
	var unit := game.spawn_unit(kind, 0, FIELD, region.cell_center(LAKE + offset), person)
	unit.face(unit.position + Vector3.RIGHT)
	check(game.command(unit, RtsOrder.new(RtsOrder.Kind.CAPTURE, FIELD, site.position, site)), kind + " ordered")
	return unit


func _contact(unit: RtsUnit, target: Node3D, point: Vector3) -> void:
	if target != site or hits.has(unit):
		return
	hits[unit] = point
	var delta := (point - unit.position).slide(Vector3.UP)
	var length := delta.length()
	var limits := {"general": 1.2, "swordsman": 1.12, "spearman": 1.45, "axeman": 0.9, "gold_spearman": 1.32}
	check(length >= unit.collision_radius() and length <= limits[unit.kind], "%s reaches the wall at %.2f" % [unit.kind, length])
	check(unit.basis.z.dot(delta.normalized()) > 0.999, unit.kind + " faces the impact")
	check(region.is_open(region.world_to_cell(unit.position)), unit.kind + " stays off solid tiles")
	var start := Vector3(unit.position.x, point.y, unit.position.z)
	var distance := site.ray_hit_distance(start, delta.normalized())
	check(absf(distance - length) < 0.01, unit.kind + " hits the first mesh surface")


func _run() -> void:
	var ui := preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 0, "fog": false, "terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.auto_economy = false
	game.opening_seed = 794
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)
	ui._switch(FIELD)
	await process_frame
	region = game.maps[FIELD]
	for item in game.structures:
		if item.kind == "village" and region.world_to_cell(item.position) == LAKE:
			site = item
	game.set_village_owner(site, 1)
	game.combat.melee_struck.connect(_contact)
	game.combat.projectile_hit.connect(func(index, point, timber):
		if index == FIELD and timber:
			impacts.append(point))
	var hero := -1
	for id: int in game.config.generals:
		if game.config.generals[id].model == "strategist":
			hero = id
			break
	# East road and empty corner of the old targeting rectangle.
	var general := _attacker("general", Vector2i(7, -2), hero)
	var blade := _attacker("swordsman", Vector2i(6, -1))
	var spear := _attacker("spearman", Vector2i(8, -1))
	var bow := _attacker("archer", Vector2i(11, 0))
	var initial := site.health
	game.advance(game.STEP_SECONDS)
	check(site.health == initial and hits.is_empty(), "Empty ground inside the village box takes no damage")
	check(bow.bow_target == null, "Archer closes to the houses, not the empty border")
	var arrow_aim := Vector3.INF
	for tick in 250:
		game.advance(game.STEP_SECONDS)
		if not arrow_aim.is_finite() and not game.combat._arrows.is_empty():
			arrow_aim = game.combat._arrows.front().aim
		if hits.size() == 3 and not impacts.is_empty():
			break
	check(hits.has_all([general, blade, spear]), "All three attackers find reachable positions")
	check(region.crowd.is_free(blade, blade.position) and region.crowd.is_free(spear, spear.position),
			"The squad keeps separate positions")
	check(not impacts.is_empty() and impacts.front().is_equal_approx(arrow_aim), "Arrow lands at its visible endpoint")
	check(arrow_aim.is_finite() and game._flat_distance(arrow_aim, bow.position) <= bow.data.range
			and arrow_aim.x <= site.position.x + site.model_bounds.end.x, "Arrow range ends on the village")
	for unit in [general, blade, spear, bow]:
		unit.clear_orders()
	var axe := _attacker("axeman", Vector2i(-8, -1))
	var elite := _attacker("gold_spearman", Vector2i(0, 6))
	for tick in 300:
		game.advance(game.STEP_SECONDS)
		if hits.has_all([axe, elite]):
			break
	check(hits.has_all([axe, elite]), "Short axe and long spear approach from other sides")
	axe.clear_orders()
	elite.clear_orders()
	# A close crossbowman must withdraw until the actual stall is outside
	# its blind zone. Switching back to town must not disable world combat.
	var crossbow := _attacker("crossbowman", Vector2i(6, 0))
	ui._switch(0)
	site.hide()
	var before := site.health
	game.advance(game.STEP_SECONDS)
	check(crossbow.bow_target == null, "Crossbow does not fire from inside minimum range")
	for tick in 180:
		game.advance(game.STEP_SECONDS)
		if site.health < before:
			break
	var distance := game._flat_distance(crossbow.position, site.attack_point(crossbow.position))
	check(site.health < before and distance >= crossbow.data.min_range and distance <= crossbow.data.range,
			"Crossbow can reposition and shoot while viewing another map")
	site.show()
	ui._switch(FIELD)
	site.health = 2666
	for tick in 420:
		game.advance(game.STEP_SECONDS)
		if site.side == 0:
			break
	check(site.side == 0 and site.health >= 4020, "The same order switches from attacking to entering the street")
	ui.queue_free()
	await process_frame
	print("Village combat: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
