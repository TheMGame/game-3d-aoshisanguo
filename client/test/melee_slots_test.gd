extends SceneTree
## Godot --headless --path client --script res://test/melee_slots_test.gd
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const CENTER := Vector3(16.5, 0, 16.5)

class Field extends "res://scripts/rts/map/skirmish_region.gd":
	var searches := 0

	func _ready() -> void:
		playable_cells = Rect2i(0, 0, 32, 32)
		path_grid.region = playable_cells
		path_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		path_grid.update()

	func ground_position(point: Vector3) -> Vector3:
		return Vector3(point.x, 0, point.z)

	func route(origin: Vector3, destination: Vector2i) -> Array[Vector2i]:
		searches += 1
		return super.route(origin, destination)


var game := RtsMatch.new()
var field := Field.new()
var target: RtsUnit
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _setup() -> void:
	for unit in game.units:
		unit.free()
	game.units.clear()
	game.combat = RtsCombat.new(game)
	target = game.spawn_unit("worker", 1, 0, CENTER)
	target.health = 100000
	field.searches = 0


func _attacker(offset: Vector3, kind := "axeman") -> RtsUnit:
	var soldier := game.spawn_unit(kind, 0, 0, CENTER + offset)
	game.command(soldier, RtsOrder.new(RtsOrder.Kind.ATTACK, 0, target.position, target))
	return soldier


func _ticks(count: int) -> void:
	var separated := true
	for i in count:
		game.elapsed += STEP
		game._prepare_crowds()
		for unit in game.units:
			if unit != target and unit.alive:
				game._tick_unit(unit, STEP)
		game._tick_effects(STEP)
		for unit in game.units:
			if unit.alive and not field.crowd.is_free(unit, unit.position):
				separated = false
	check(separated, "No combatant enters another unit's footprint")


func _surround() -> void:
	_setup()
	var first := _attacker(Vector3.RIGHT * 3.0)
	for direction in [Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		_attacker(direction * 3.0)
	var reserve := _attacker(Vector3(2, 0, 1))
	var start := reserve.position
	_ticks(1)
	var goals := {}
	for soldier in game.units.slice(1, 5):
		goals[soldier._goal] = true
	check(goals.size() == 4 and not goals.has(field.world_to_cell(CENTER)), "Four separate melee approaches")
	_ticks(75)
	check(game.units.slice(1, 5).all(func(u): return u.intent == "攻击"), "Front line engages from four sides")
	check(not reserve.orders.is_empty() and reserve.position == start and reserve.intent == "等待接敌",
			"Reserve retains the direct order outside the occupied ring")
	check(field.searches == 4, "Waiting soldiers do not request paths through the target")
	game.combat._hit(first, 10000)
	_ticks(60)
	check(reserve.intent == "攻击" and reserve.position.distance_to(CENTER) <= 1.0, "Reserve fills a casualty's position")


func _large_target() -> void:
	_setup()
	# Use the same stationary dummy with the siege engine's collision radius.
	target.kind = "ballista"
	var soldier := _attacker(Vector3.LEFT * 3.0)
	_ticks(55)
	var gap := soldier.collision_radius() + target.collision_radius()
	check(target.health < 100000 and soldier.position.distance_to(CENTER) >= gap - 0.0001,
			"A short weapon can strike a siege engine at its hull")
	check(soldier.data.range == 1.0, "Weapon stats are unchanged")


func _one_side() -> void:
	_setup()
	for x in [-3, -4]:
		for z in [0, 1, -1]:
			_attacker(Vector3(x, 0, z), "swordsman")
	_ticks(160)
	check(game.units.any(func(u): return u.intent == "攻击" and u.position.x > CENTER.x + 0.5),
			"Reinforcements reach the far side without walking through defenders")
	check(field.searches < 30, "A flank manoeuvre does not replan every frame")


func _obstacle() -> void:
	_setup()
	var blocked := field.world_to_cell(CENTER + Vector3.LEFT)
	field.path_grid.set_point_solid(blocked)
	var fighter := _attacker(Vector3.LEFT * 3.0)
	_ticks(80)
	check(fighter.intent == "攻击" and fighter._goal != blocked, "Approach a free side beyond an obstacle")
	field.path_grid.set_point_solid(blocked, false)
	target.position += Vector3(4.35, 0, 1.45)
	var before := target.health
	_ticks(100)
	check(target.health < before and fighter.position.distance_to(target.position) <= 1.0,
			"Follow a moving target and strike again at the original weapon range")


func _cornered() -> void:
	_setup()
	target.position.x += 0.3
	for direction in [Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		field.path_grid.set_point_solid(field.world_to_cell(CENTER + direction))
	var fighter := _attacker(Vector3.LEFT * 3.0)
	_ticks(65)
	check(fighter.intent == "攻击" and fighter.position.distance_to(target.position) <= 1.0,
			"Finish a partial step against a target at the end of a narrow lane")


func _run() -> void:
	for label in ["WoodSources", "Placements"]:
		var container := Node3D.new()
		container.name = label
		field.add_child(container)
	root.add_child(field)
	game.maps.append(field)
	game.config = JSON.parse_string(FileAccess.get_file_as_string(game.mission_file))
	_surround()
	_large_target()
	_one_side()
	_obstacle()
	_cornered()
	field.free()
	game.free()
	print("Melee slots: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
