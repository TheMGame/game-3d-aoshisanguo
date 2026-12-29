extends SceneTree
## godot --headless --path client --script res://test/spell_fields_test.gd
const Fields := preload("res://scripts/rts/combat/spell_fields.gd")
const CELL := Vector2i(106, 100)
const HP := 20000
var failures := 0
var game: RtsMatch
var fields: Fields
var caster: RtsUnit
var enemy: RtsUnit
var friend: RtsUnit
var center := Vector3(CELL.x + 0.5, 0, CELL.y + 0.5)


class Scenario extends RtsMatch:
	func _draw_sample() -> int:
		return 1


class FlatRegion extends "res://scripts/rts/map/skirmish_region.gd":
	func ground_position(point: Vector3) -> Vector3:
		return point

	func _ground_is_walkable(cell: Vector2i) -> bool:
		return playable_cells.has_point(cell)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _spawn(kind: String, side: int, position: Vector3) -> RtsUnit:
	var unit := RtsUnit.new()
	unit.configure(kind, side, 0, {"model": "", "hp": HP, "label": kind, "period": 0.75,
			"model_id": "MODEL-024" if kind == "general" else ""})
	unit.position = position
	game.units.append(unit)
	return unit


func _setup() -> void:
	game = Scenario.new()
	fields = game.fields
	game.config = {"skirmish": {"ai": 1}}
	game.combat = RtsCombat.new(game)
	var map := FlatRegion.new()
	map.path_grid.region = map.playable_cells
	map.path_grid.update()
	game.maps.append(map)
	caster = _spawn("general", 0, center - Vector3.RIGHT * 6)
	enemy = _spawn("swordsman", 1, center)
	friend = _spawn("archer", 0, center + Vector3.BACK)


func _clear() -> void:
	fields.clear(game)
	check(game.maps[0].get_child_count() == 0, "Clear removes all field art")
	for unit in game.units:
		unit.free()
	game.maps[0].free()
	game.free()


func _steps(count: int) -> void:
	for i in count:
		fields.advance(game)


func _save() -> void:
	var data: Array = bytes_to_var(var_to_bytes(fields.capture(game)))
	check(not data.is_empty() and fields.valid(game, data), "Live field state valid")
	if data.is_empty():
		return
	var bad := data.duplicate(true)
	bad[0].age = -1
	check(not fields.restore(game, bad) and fields.capture(game) == data, "Reject invalid restore before mutation")
	fields.clear(game)
	check(fields.restore(game, data) and fields.capture(game) == data, "Restore with no extra tick or random draw")


func _fire() -> void:
	_setup()
	check(not fields.launch(game, caster, 5, 0, Vector2i.ZERO), "Off map")
	check(not fields.launch(game, caster, 5, 0, CELL + Vector2i(4, 0)), "Out of range")
	check(fields.launch(game, caster, 5, 8, CELL), "Fire under occupant")
	check(not fields.launch(game, caster, 6, 0, CELL), "Occupied field slot")
	var edge := _spawn("worker", 1, center + Vector3(2, 0, -2))
	var inside := _spawn("worker", 0, center - Vector3(1, 0, 2))
	enemy.data.armour = 50
	_steps(7)
	check(enemy.health == HP, "Fire waits for eighth step")
	_save()
	_steps(1)
	check(enemy.health == HP - 10 and friend.health == HP - 20, "Fire armour and friendly damage")
	check(edge.health == HP and inside.health == HP - 20, "Strict diamond boundary and civilians")
	_steps(1992)
	check(fields.capture(game).is_empty() and friend.health == HP - 5000, "250 fire pulses")
	_clear()


func _trap() -> void:
	_setup()
	check(fields.launch(game, caster, 6, 0, CELL), "Trap")
	_steps(1)
	check(enemy.health == HP - 31, "Trap uses 30 plus random remainder")
	_save()
	_steps(20)
	check(enemy.health == HP - 31, "Rearm")
	enemy.position += Vector3.RIGHT
	friend.position = center
	_steps(1)
	check(friend.health == HP and fields.capture(game)[0].wear == 40, "Friend consumes durability only")
	friend.position += Vector3.RIGHT
	enemy.position = center
	var horse := _spawn("worker", 1, center + Vector3.RIGHT * 5)
	enemy.mount = horse
	_steps(21)
	check(horse.health == HP - 31 and enemy.health == HP - 31, "Trap damages horse alone")
	enemy.mount = null
	_steps(21 * 7)
	check(fields.trap_at(game, 0, CELL, 1).is_empty() and fields.capture(game)[0].wear == 199,
			"Ten activations exhaust trap but leave one point")
	var remaining := enemy.health
	_steps(Fields.TRAP_CLOSING - 1)
	check(enemy.health == remaining and fields.capture(game).size() == 1, "Spent trap never rearms")
	_save()
	_steps(1)
	check(fields.capture(game).is_empty(), "Remove after closing frames")
	_clear()


func _disarm() -> void:
	_setup()
	game.elapsed = 2
	check(fields.launch(game, caster, 6, 0, CELL), "Trap for detection")
	var stamp: int = fields.trap_at(game, 0, CELL, 1).stamp
	var stored := fields.capture(game)
	check(not fields.valid(game, stored + stored), "No duplicate active traps on one tile")
	stored[0].revealed = true
	check(not fields.valid(game, stored), "Reject forged early detection")
	for key in Fields.TRAP_STATE:
		stored[0].erase(key)
	check(fields.restore(game, stored), "Upgrade a trap from a save with only wear and delay")
	check(not fields.trap_at(game, 0, CELL, 1).visible and fields.detected_traps(game, 0, 1).is_empty(),
			"No automatic enemy detection")
	check(not fields.hit_trap(game, 0, CELL, 1, 1) and not fields.hit_trap(game, 0, CELL, 1, 0),
			"No damage from blind or allied attacks")
	_steps(1 + 21 * 3)
	enemy.position += Vector3.RIGHT
	friend.position = center
	_steps(21)
	var half := fields.trap_at(game, 0, CELL, 1)
	check(half.hp == 100 and not half.visible, "Ally reaching half durability does not reveal")
	enemy.position = center
	friend.position += Vector3.RIGHT
	_steps(21)
	_save()
	var exposed := fields.trap_at(game, 0, CELL, 1)
	check(exposed.visible and exposed.hp == 80 and exposed.stamp == stamp and exposed.art.get_meta("trap_stamp") == stamp,
			"Hostile footstep reveals and trap identity survives reload")
	check(fields.detected_traps(game, 0, 1) == [CELL] and fields.detected_traps(game, 0, 0).is_empty(),
			"Detected hostile traps only")
	var remaining := enemy.health
	enemy.orders.append(RtsOrder.new(RtsOrder.Kind.ATTACK_TRAP, 0, center, null, str(stamp)))
	_steps(21)
	check(enemy.health == remaining and fields.trap_at(game, 0, CELL, 1).hp == 60,
			"AI attacking same trap can avoid damage but still consumes wear")
	enemy.orders[0].option = str(stamp + 1)
	_steps(21)
	check(enemy.health == remaining - 31, "Stale order grants no protection")
	check(fields.hit_trap(game, 0, CELL, 30, 1) and fields.trap_at(game, 0, CELL, 1).hp == 10, "Ten HP still active")
	_save()
	check(fields.hit_trap(game, 0, CELL, 1, 1) and fields.trap_at(game, 0, CELL, 1).is_empty(),
			"Nine HP is spent even during rearm")
	_steps(1)
	_save()
	game.elapsed += 10
	check(fields.launch(game, caster, 6, 0, CELL) and fields.trap_at(game, 0, CELL, 0).stamp != stamp,
			"Rebuilding over a spent trap gives a new target")
	_clear()


func _enemy_trap() -> void:
	_setup()
	caster.side = 1
	enemy.side = 0
	check(fields.launch(game, caster, 6, 0, CELL), "Enemy trap")
	_steps(64)
	check(not fields.trap_at(game, 0, CELL, 0).art.visible, "Enemy trap hidden through fourth trigger")
	_steps(21)
	check(fields.trap_at(game, 0, CELL, 0).art.visible, "Enemy trap exposed at half durability")
	_steps(20)
	check(fields.trap_at(game, 0, CELL, 0).visible, "Detection persists after rearm")
	var map := game.maps[0]
	map.scouting = true
	map.fog_mask.set_pixelv(CELL, Color.RED)
	check(not fields.trap_at(game, 0, CELL, 0).visible and not fields.hit_trap(game, 0, CELL, 1, 0),
			"Explored ground without current line of sight does not enable attacks")
	map.fog_mask.set_pixelv(CELL, Color.WHITE)
	check(fields.hit_trap(game, 0, CELL, 999, 0) and fields.capture(game)[0].wear == 199,
			"Overkill clamps to one HP")
	_steps(1)
	check(fields.detected_traps(game, 0, 0).is_empty() and fields.capture(game)[0].closing == 1,
			"Closing trap cannot be targeted")
	_clear()


func _wall() -> void:
	_setup()
	var map := game.maps[0]
	var spot := CELL + Vector2i(2, 0)
	var fixed := CELL - Vector2i(2, 0)
	map.occupy(Rect2i(fixed, Vector2i.ONE), 1)
	check(fields.launch(game, caster, 25, 0, CELL), "Wall")
	check(map.is_open(CELL) and not map.is_open(spot), "Only perimeter blocked")
	_steps(100)
	check(fields.launch(game, caster, 25, 0, CELL), "Overlapping wall")
	_save()
	_steps(350)
	check(not map.is_open(spot) and fields.capture(game).size() == 1, "Second wall remains")
	_steps(100)
	check(map.is_open(spot) and not map.is_open(fixed), "Restore underlying terrain and occupancy")
	_clear()


func _poison() -> void:
	_setup()
	var worker := _spawn("worker", 0, center - Vector3.RIGHT)
	check(fields.launch(game, caster, 27, 0, CELL), "Cloud")
	_steps(14)
	_save()
	check(not enemy.magic.effects.has(27), "No early poison")
	_steps(1)
	check(friend.magic.effects.has(27) and enemy.magic.effects.has(27) and not worker.magic.effects.has(27), "Both armies, no workers")
	enemy.magic.advance(enemy, 26)
	check(enemy.health == HP - 4, "Poison drains hit points")
	_steps(15)
	check(enemy.magic.effects[27].left == 599, "Cloud does not reset existing poison")
	enemy.health = 3
	enemy.magic.advance(enemy, 52)
	check(enemy.health == 1, "Nonlethal poison")
	_steps(270)
	check(fields.capture(game).is_empty() and enemy.magic.effects.has(27), "Status outlives cloud")
	_clear()


func _storms() -> void:
	for id in [23, 30]:
		_setup()
		check(fields.launch(game, caster, id, 0, CELL), "Storm %d" % id)
		caster.alive = false
		var delay := 10 if id == 23 else 15
		var amount := 50 if id == 23 else 64
		_steps(9)
		_save()
		_steps(1)
		check(enemy.health == HP - amount, "First storm pulse %d" % id)
		check(friend.health == (HP - amount if id == 23 else HP), "Storm radius")
		_steps(delay - 1)
		check(enemy.health == HP - amount, "Between pulses")
		_steps(91 - delay)
		check(fields.capture(game).is_empty() and enemy.health == HP - amount * (10 if id == 23 else 7), "Last pulse")
		_clear()
	_setup()
	game.opening_seed = 3
	game.elapsed = 4482 * Fields.STEP_SECONDS
	check(Fields._wind(3, 4481) == Vector2i.ZERO and Fields._wind(3, 4482) == Vector2i.ONE, "First wind event")
	check(fields.launch(game, caster, 30, 0, CELL), "Moving vortex")
	_steps(8)
	_save()
	_steps(2)
	check(fields.capture(game)[0].drift == Vector2i(20, 20), "Restored vortex continues drifting")
	_clear()


func _arrow() -> void:
	_setup()
	var chain := []
	for i in range(1, 5):
		chain.append(_spawn("worker", 1, center + Vector3.RIGHT * (2 * i)))
	var hidden := _spawn("archer", 1, center + Vector3.FORWARD * 2)
	hidden.magic.grant(Fields.Rules.describe(37))
	check(not fields.launch(game, caster, 18, 0, CELL, hidden), "An ambush cannot be selected")
	check(not fields.launch(game, caster, 18, 0, CELL, friend), "No friendly arrows")
	check(fields.launch(game, caster, 18, 0, CELL, enemy), "Arrow")
	_steps(9)
	check(enemy.health == HP - 50, "First arrow contact")
	_save()
	var bad := fields.capture(game)
	bad[0].hits = [game.units.size()]
	check(not fields.valid(game, bad), "Check saved bounce indices")
	_steps(40)
	for i in 4:
		check(chain[i].health == (HP - 50 if i < 3 else HP), "Four arrow contacts in total")
	check(friend.health == HP and hidden.health == HP and fields.capture(game).is_empty(), "No friendly or ambush bounce")
	check(fields.launch(game, caster, 18, 4, CELL, enemy), "Second arrow")
	enemy.position += Vector3.BACK * 4
	_steps(20)
	check(enemy.health == HP - 50 and fields.capture(game).is_empty(), "Miss ends the sequence")
	_clear()


func _slash() -> void:
	_setup()
	var front := _spawn("worker", 1, caster.position + Vector3.RIGHT)
	var behind := _spawn("archer", 1, center + Vector3.RIGHT * 4)
	check(fields.launch(game, caster, 19, 2, CELL, enemy), "Slash")
	_steps(8)
	check(front.health == HP, "Slash waits for contact")
	_steps(1)
	check(front.health == HP - 50, "First blade")
	_save()
	_steps(50)
	check(enemy.health < HP and behind.health < HP and friend.health == HP, "Line extends beyond picked enemy")
	check(fields.capture(game).is_empty(), "Slash expires")
	_clear()


func _rocks() -> void:
	_setup()
	check(fields.launch(game, caster, 42, 0, CELL), "Rock")
	_steps(8)
	check(fields.capture(game).size() == 2, "A child launches before the parent hits")
	_save()
	_steps(6)
	var rocks := fields.capture(game)
	check(rocks.filter(func(rock): return rock.size == 3).size() == 2, "Second child inherits reduced budget")
	_steps(7)
	check(enemy.health == HP, "No rock damage before impact")
	_steps(1)
	check(enemy.health == HP - 60 and friend.health == HP - 60, "Rock radius and impact")
	_steps(115)
	check(enemy.health < HP - 60 and fields.capture(game).is_empty(), "Finite falling stone cascade")
	_clear()


func _cast_path() -> void:
	for id in Fields.Rules.FIELDS:
		_setup()
		caster.unlocked_skills.assign([id])
		caster.magic.mana = 220
		var target := enemy if id in [18, 19] else null
		var cost := Fields.Rules.mana_cost(id, 0, caster.data)
		var reason := RtsMatch.SkillCast.request(game, caster, id, target, CELL)
		check(reason.is_empty() and fields.capture(game).size() == 1, "Shared cast path %d %s" % [id, reason])
		check(caster.magic.mana == 220 - cost and caster.magic.last_skill == id and caster.combat_xp == 1,
				"Single payment %d" % id)
		_steps(23)
		check(caster.magic.mana == 220 - cost and caster.combat_xp == 1, "No extra charge on repeated hits")
		_clear()


func _initialize() -> void:
	_fire()
	_trap()
	_disarm()
	_enemy_trap()
	_wall()
	_poison()
	_storms()
	_arrow()
	_slash()
	_rocks()
	_cast_path()
	print("Spell fields %d failures" % failures)
	quit(1 if failures else 0)
