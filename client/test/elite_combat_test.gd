extends SceneTree
## Use the match's attack orders, character assets, path grid and projectile clock
## on level ground so range boundaries are independent of map generation.

const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const FX := preload("res://scripts/rts/combat/crossbow_fx.gd")
const Research := preload("res://scripts/rts/economy/academy_research.gd")

class Field extends "res://scripts/rts/map/skirmish_region.gd":
	func _ready() -> void:
		playable_cells = Rect2i(0, 0, 32, 32)
		path_grid.region = playable_cells
		path_grid.update()

	func ground_position(point: Vector3) -> Vector3:
		return Vector3(point.x, 0.0, point.z)


var game := RtsMatch.new()
var victim: RtsUnit
var checks := 0
var failures := 0
var launches: Array[Vector3] = []


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _run() -> void:
	var field := Field.new()
	for label in ["WoodSources", "Placements"]:
		var container := Node3D.new()
		container.name = label
		field.add_child(container)
	root.add_child(field)
	game.maps.append(field)
	game.combat = RtsCombat.new(game)
	game.combat.bolt_fired.connect(func(_map: int, at: Vector3): launches.append(at))
	game.config = JSON.parse_string(FileAccess.get_file_as_string(game.mission_file))
	for stats: Dictionary in game.config.units.values():
		stats.team_color = game.team_color
	victim = game.spawn_unit("worker", 1, 0, Vector3(16, 0, 16))
	var axe := game.spawn_unit("axeman", 0, 0, victim.position + Vector3.LEFT)
	var spear := game.spawn_unit("gold_spearman", 0, 0, victim.position + Vector3.RIGHT * 2)
	var bow := game.spawn_unit("crossbowman", 0, 0, victim.position + Vector3.FORWARD * 8)
	_model(axe, ["axe_1", "axe_2"], 250)
	_model(spear, ["spear", "shield"], 270)
	_model(bow, ["crossbow", "Bolt"], 200)
	_melee(axe, 25, 35)
	_melee(spear, 30, 40)
	game._tick_effects(1.0)
	_volley(bow)
	_minimum_range(bow)
	_research(axe, spear, bow)
	field.free()
	game.free()
	print("Elite combat: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _model(unit: RtsUnit, props: Array, hp: int) -> void:
	var actor := unit._model
	check(unit.health == hp and actor.skeleton != null and actor.anim != null
			and actor.anim.has_animation("attack") and actor.props.has_all(props), unit.kind + " rig and weapons")
	var cloth: ShaderMaterial
	for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh != null and mesh.mesh.get_surface_count() > 0:
			var material := mesh.get_surface_override_material(0) as ShaderMaterial
			if material != null and material.shader == RtsUnit.CLOTHING:
				cloth = material
				break
	if check(cloth != null and cloth.get_shader_parameter("team") == game.team_color, unit.kind + " team cloth"):
		unit.set_team_color(game.CITY_COLORS[1])
		check(cloth.get_shader_parameter("team") == game.CITY_COLORS[1], unit.kind + " recolour")


func _attack(unit: RtsUnit) -> void:
	var order := RtsOrder.new(RtsOrder.Kind.ATTACK, 0, victim.position, victim)
	check(game.command(unit, order), unit.kind + " accepts attack")
	game._tick_unit(unit, STEP)


func _melee(unit: RtsUnit, low: int, high: int) -> void:
	var hp := victim.health
	_attack(unit)
	var loss := hp - victim.health
	check(unit._model.current_action == "attack" and loss >= low and loss <= high, unit.kind + " melee hit")
	game._tick_unit(unit, STEP)
	check(hp - victim.health == loss and game.combat._arrows.is_empty(), unit.kind + " respects cooldown")


func _volley(bow: RtsUnit) -> void:
	var hp := victim.health
	_attack(bow)
	if not check(bow.bow_target == victim and bow._model.current_action == "attack"
			and bow._nocked_arrow != null, "Crossbow starts its own attack clip"):
		return
	game._tick_unit(bow, 0.499)
	var origin := bow._nocked_arrow.global_position
	check(launches.is_empty() and game.combat._arrows.is_empty(), "No shot before the release pose")
	game._tick_unit(bow, 0.001)
	if not check(launches.size() == 1 and game.combat._arrows.size() == 3 and game._effects.size() == 1,
			"At 0.5 seconds exactly one bolt leaves and two remain pending"):
		return
	check(launches[0].is_equal_approx(origin) and bow._nocked_arrow.scale.x < 0.1
			and bow.bow_target == null, "Bolt leaves the animated weapon and vanishes from its rail")
	var bolt := game._effects[0].node as FX
	check(bolt != null and bolt.position.is_equal_approx(origin) and bolt._frame == -1,
			"Crossbow projectile uses the release point and bolt mesh")
	var amounts: Array[float] = []
	for arrow in game.combat._arrows:
		amounts.append(arrow.damage)
		check(arrow.target == victim and arrow.damage >= 4 and arrow.damage <= 8, "Independent bolt damage")
	var hits := 0
	var widths := {}
	for tick in range(1, 44):
		game._tick_effects(STEP)
		game.combat.tick_arrows(STEP)
		if tick <= 7:
			check(launches.size() == 1 + floori(tick / 3.0) and victim.health == hp,
					"One release every three steps, damage waits for impact (step %d)" % tick)
		if victim.health < hp:
			check(hits < 3 and hp - victim.health == amounts[hits], "Only the arriving bolt deals damage")
			hp = victim.health
			hits += 1
			var spark: Dictionary = game._effects.back()
			check(spark.node is FX and spark.duration == 0.48 and spark.start == spark.end, "Stationary bolt impact")
		for effect in game._effects:
			var particle := effect.node as FX
			if particle != null and particle._frame >= 0:
				widths[particle._frame] = particle._visual.mesh.get_aabb().size.x
	check(launches.size() == 3 and hits == 3 and game.combat._arrows.is_empty(), "Exactly three separate hits")
	check(widths.size() == 5 and widths[0] > widths[1] and widths[1] > widths[2] and widths[2] > widths[3]
			and widths[3] > widths[4] and game._effects.is_empty(), "Five shrinking spark poses expire")


func _minimum_range(bow: RtsUnit) -> void:
	bow.position = victim.position + Vector3.FORWARD
	bow.cooldown = 0
	_attack(bow)
	check(bow.bow_target == null and bow.position.distance_to(victim.position) > 1.0,
			"Withdraw from a point-blank target")
	for i in 50:
		if bow.bow_target != null:
			break
		game._tick_unit(bow, STEP)
	check(bow.bow_target == victim and bow.position.distance_to(victim.position) >= 3.0,
			"Resume aiming after opening the minimum distance")
	bow.clear_orders()
	check(bow.bow_target == null and launches.size() == 3, "Interrupted draw does not fire")


func _research(axe: RtsUnit, spear: RtsUnit, bow: RtsUnit) -> void:
	var research := Research.new(game, 2)
	for unit: RtsUnit in [axe, spear, bow]:
		unit.research = research
		unit.refresh_research()
		var base: Dictionary = game.config.units[unit.kind]
		check(unit.data.min_damage == base.min_damage + 6 and unit.data.max_damage == base.max_damage + 6
				and unit.sight_radius() == 14, unit.kind + " attack and sight research applied once")
	check(axe.data.range == 1 and spear.data.range == 2 and bow.data.range == 12
			and bow.data.min_range == 3, "Sight research extends only the crossbow's outer range")
	var probe := RtsUnit.new()
	probe.data = {"damage": 100}
	probe.kind = "crossbowman"
	check(game.combat._damage(probe, axe) == 87, "Bolts use base shield plus shield research")
	probe.kind = "gold_spearman"
	check(game.combat._damage(probe, axe) == 74, "Melee uses base armour plus armour research")
	probe.kind = "axeman"
	check(game.combat._damage(probe, axe) == 74 and game.combat._damage(probe, bow) == 100,
			"Axes pierce crossbow armour and its research but not other axes")
	var regular := RtsUnit.new()
	regular.kind = "archer"
	regular.data = {"armour": 4}
	probe.data.damage = 30
	check(game.combat._damage(probe, regular) == 30, "Axe bypasses ordinary bow armour")
	probe.kind = "swordsman"
	check(game.combat._damage(probe, regular) == 28, "Unpromoted swords do not bypass bow armour")
	regular.free()
	probe.free()
