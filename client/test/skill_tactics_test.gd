extends SceneTree
## godot --headless --path client --script res://test/skill_tactics_test.gd
const AI := preload("res://scripts/rts/combat/skill_tactics.gd")
var failures := 0


class Scenario extends RtsMatch:
	var samples: Array = []
	var extra := 0

	func _draw_sample() -> int:
		if samples.is_empty():
			extra += 1
			return 0
		return int(samples.pop_front())


class FlatRegion extends "res://scripts/rts/map/skirmish_region.gd":
	func ground_position(point: Vector3) -> Vector3:
		return point


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _scenario() -> Scenario:
	var game := Scenario.new()
	game.config = {"skirmish": {"ai": 1}}
	game.maps.append(FlatRegion.new())
	return game


func _spawn(game: Scenario, model: String, side: int, offset := Vector2i.ZERO) -> RtsUnit:
	var unit := RtsUnit.new()
	var kind := "general" if model.begins_with("MODEL-") else model
	unit.configure(kind, side, 0, {"model": "", "label": kind, "model_id": model, "hp": 200,
			"period": 0.75, "intelligence": 100, "strength": 100, "leadership": 100})
	unit.position = game.maps[0].cell_center(Vector2i(100, 100) + offset)
	game.units.append(unit)
	return unit


func _cleanup(game: Scenario) -> void:
	check(game.extra == 0 and game.samples.is_empty(), "Expected draw count")
	for unit in game.units:
		unit.free()
	for region in game.maps:
		region.free()
	game.free()


func _choice() -> void:
	var game := _scenario()
	game.samples = [19, 1, 0, 1, 20, 2, 39, 2, 40, 1]
	check(AI._preferences("MODEL-024", game._draw_sample) == [32, 42], "Retry duplicate, then middle group")
	check(AI._preferences("MODEL-023", game._draw_sample) == [37, 6], "Middle/high boundary")
	var caster := _spawn(game, "MODEL-024", 1)
	caster.unlocked_skills.assign([0, 43, 32, 1, 50, 26])
	caster.magic.preferred.assign([26, 32])
	game.samples = [1, 0, 1, 0, 2, 0, 1]
	check(AI._choose(caster, game._draw_sample) == 32, "Preference follows unlock order")
	caster.magic.last_skill = 32
	check(AI._choose(caster, game._draw_sample) == 1, "Repeated preference falls back to all active")
	check(AI._choose(caster, game._draw_sample) == 32, "Ordinary draw may repeat")
	caster.unlocked_skills.assign([43, 50])
	check(AI._choose(caster, game._draw_sample) == -1, "No active skill")
	_cleanup(game)


func _enemy_cast() -> void:
	var game := _scenario()
	var caster := _spawn(game, "MODEL-025", 1)
	var near := _spawn(game, "MODEL-023", 0, Vector2i.RIGHT)
	var first := _spawn(game, "axeman", 0, Vector2i(0, -9))
	_spawn(game, "worker", 0, Vector2i(-2, -8))
	var outside := _spawn(game, "archer", 0, Vector2i(-1, -9))
	_spawn(game, "archer", 1, Vector2i(0, -8))
	_spawn(game, "archer", 0, Vector2i(0, -4)).map_index = 1
	AI.advance(game, 110)
	check(caster.magic.preferred.is_empty() and caster.magic.mana == 80, "No cast before hour 5 phase 7")
	game.samples = [40, 0, 99, 2, 0]
	AI.advance(game, 111)
	check(caster.magic.preferred == [24, 23] and caster.magic.last_skill == 29, "Class preferences and last cast")
	check(first.magic.effects.has(29) and near.magic.effects.is_empty() and outside.magic.effects.is_empty(),
			"First military target in pixel radius and map scan order")
	check(caster.magic.mana == 10 and caster.combat_xp == 1 and caster.cooldown == 0.75, "Shared cast costs")
	check(near.magic.preferred.is_empty() and near.magic.last_skill == -1, "No player automation")
	var save := caster.magic.capture()
	caster.magic.preferred.clear()
	caster.magic.last_skill = -1
	check(caster.magic.restore(caster, save) and caster.magic.preferred == [24, 23]
			and caster.magic.last_skill == 29, "Preference and last cast round trip")
	AI.advance(game, 423)
	caster.cooldown = 0.0
	game.samples = [0]
	AI.advance(game, 735)
	check(caster.combat_xp == 1 and caster.magic.mana == 10, "Cooldown and insufficient mana skip")
	game.diplomacy.allies.append(1)
	caster.magic.mana = 80
	game.samples = [0]
	AI.advance(game, 1047)
	check(caster.magic.mana == 80, "Respect treaties")
	game.diplomacy.allies.clear()
	near.indoors = true
	first.alive = false
	var worker := _spawn(game, "worker", 0, Vector2i(0, 3))
	check(AI._enemy(game, caster) == worker, "Without a military match, return nearest enemy")
	_cleanup(game)


func _team_cast() -> void:
	var game := _scenario()
	var caster := _spawn(game, "MODEL-023", 1)
	var ally := _spawn(game, "spearman", 1, Vector2i(4, -4))
	var far := _spawn(game, "swordsman", 1, Vector2i(5, -4))
	ally.health = 25
	far.health = 25
	caster.health = 25
	caster.magic.preferred.assign([36, 33])
	game.samples = [0]
	AI.advance(game, 111)
	check(ally.health == 25 and caster.magic.mana == 90, "No team means no ally cast")
	ally.commander = caster
	far.commander = caster
	game.samples = [0, 1]
	AI.advance(game, 423)
	check(ally.health == 125 and caster.magic.mana == 40 and caster.magic.last_skill == 3, "Team healing")
	caster.magic.mana = 90
	caster.cooldown = 0.0
	game.samples = [0, 2]
	AI.advance(game, 735)
	check(far.health == 25 and caster.health == 125, "Strict Manhattan range, then first formation slot")
	_cleanup(game)


func _ground_cast() -> void:
	var game := _scenario()
	var caster := _spawn(game, "MODEL-024", 1)
	caster.restore_combat(9, 120)
	caster.magic.preferred.assign([40, 42])
	var enemy := _spawn(game, "archer", 0, Vector2i(6, 0))
	game.samples = [1, 0, 1, 1]
	AI.advance(game, 111)
	check(caster.magic.last_skill == -1 and game.ice.capture().is_empty() and game.fields.capture(game).is_empty(), "No reroll for the inactive AI selector of rockfall")
	AI.advance(game, 423)
	check(caster.magic.last_skill == 40 and game.ice.capture().size() == 1, "AI ground launch")
	for step in 8:
		game.ice.advance(game)
	check(enemy.magic.effects.has(40), "Ground impact")
	_cleanup(game)


func _ranks() -> void:
	var game := _scenario()
	var caster := _spawn(game, "MODEL-024", 1)
	caster.restore_combat(3, 0)
	caster.magic.preferred.assign([26, 40])
	AI.advance(game, 262)
	check(caster.magic.ranks.is_empty(), "No spending before hour 11 phase 3")
	caster.magic.grant(AI.Rules.describe(26))
	AI.advance(game, 263)
	check(caster.magic.ranks.is_empty(), "Locked generals skip the AI update")
	caster.magic.effects.clear()
	AI.advance(game, 263)
	AI.advance(game, 575)
	check(caster.magic.ranks == {0: 1, 32: 1}, "One point per turn with no unlocked preference")
	caster.restore_combat(8, 0)
	AI.advance(game, 887)
	check(caster.magic.ranks.get(26) == 8 and caster.magic.points(8) == 4, "Save surplus after maxing first")
	caster.restore_combat(9, 0)
	AI.advance(game, 1199)
	check(caster.magic.ranks.get(40) == 6 and caster.magic.points(9) == 0, "Second preference opens")
	caster.magic.preferred.assign([39, 42])
	caster.magic.ranks.clear()
	AI.advance(game, 1511)
	check(caster.magic.ranks == {39: 8, 42: 8}, "At cap fully invest in both learned preferences")
	_cleanup(game)


func _initialize() -> void:
	_choice()
	_enemy_cast()
	_team_cast()
	_ground_cast()
	_ranks()
	print("Skill tactics %d failures" % failures)
	quit(1 if failures else 0)
