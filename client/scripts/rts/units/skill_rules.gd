extends RefCounted
## Stateless skirmish spell parameters. Rank starts at zero for each new skill.
## Only "supported" entries have verified outcomes for use in combat.

const Rules := preload("res://scripts/sim/sim_rules.gd")
const Skills := preload("res://scripts/rts/units/general_skills.gd")
const MAX_RANK := 8
const SLOTS_PER_GROUP := 4
const DURATION_SCALE := 30
const CELL := 32
const FIELDS := [5, 6, 18, 19, 23, 25, 27, 30, 42]
const SUMMONS := [4, 13, 35]
const SUPPORTED := [0, 1, 2, 3, 7, 8, 9, 15, 20, 21, 22, 26, 28, 29, 32, 33, 34, 36,
		38, 40, 41, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52] + FIELDS + SUMMONS + [14, 17, 24, 31, 37, 39]
const ATTACK_BONUS := [3, 6, 10, 14, 19, 24, 30, 36, 44]
const REQUIREMENTS := {
	0: Vector3i(60, 0, 0), 1: Vector3i(0, 40, 0), 2: Vector3i(0, 0, 80),
	3: Vector3i(50, 0, 0), 4: Vector3i(55, 0, 0), 5: Vector3i(60, 0, 0),
	7: Vector3i(70, 0, 0), 8: Vector3i(45, 0, 0), 9: Vector3i(68, 0, 0),
	13: Vector3i(70, 0, 0), 18: Vector3i(40, 20, 20), 23: Vector3i(70, 70, 70),
	24: Vector3i(70, 70, 70), 27: Vector3i.ONE, 28: Vector3i(1, 2, 3),
	29: Vector3i(4, 5, 6), 30: Vector3i(9, 9, 9), 31: Vector3i(12, 12, 12),
	33: Vector3i(2, 2, 2), 38: Vector3i(4, 4, 4), 41: Vector3i(9, 9, 9),
}


## 6078D0. Distance in whole map cells, independent of the spell's effect radius.
static func cast_range(level: int) -> int:
	return [9, 10, 10, 11, 11, 12, 12, 14, 14][clampi(level, 1, 9) - 1]


## 49F266 fills a 100 x 100 nearest-integer table. 445E60 truncates instead
## when either coordinate falls outside the table.
static func distance(delta: Vector2i) -> int:
	var length := sqrt(float(delta.x) * delta.x + float(delta.y) * delta.y)
	return roundi(length) if absi(delta.x) < 100 and absi(delta.y) < 100 else floori(length)


static func in_range(from: Vector2i, to: Vector2i, level: int) -> bool:
	return distance(to - from) <= cast_range(level)


static func pixel_distance(center: Vector3, point: Vector3) -> int:
	var a := Vector2i(floori(center.x * CELL), floori(center.z * CELL))
	var b := Vector2i(floori(point.x * CELL), floori(point.z * CELL))
	return distance(a - b)


static func affects(center: Vector3, point: Vector3, count: int) -> bool:
	return count > 0 and pixel_distance(center, point) <= count * (CELL >> 1)


## 5F0260 / 5F0450 / 5F06DE / 5F15A6. Gates the attack and cast animation
## counters. This does not change the unit's movement speed or the match clock.
static func action_step(step: int, stamina: int, sluggish: bool) -> bool:
	if sluggish:
		return step % (4 if stamina < 20 else 2) == 1
	return stamina >= 20 or step % 2 == 0


static func _base_cost(id: int, rank: int) -> int:
	match id:
		0, 1, 2, 3, 20: return 50 + 5 * rank
		4, 8, 26, 38: return 60 + 10 * rank
		5, 13, 22: return 55 + 5 * rank
		6: return 90 - 5 * rank
		7: return [80, 90, 120, 130, 140, 150, 160, 170, 175][rank]
		9: return 50
		14, 18: return 60 + 5 * rank
		15: return 50 + 5 * rank + (5 if rank >= 3 else 0)
		17: return 75 if rank == 8 else 50 + rank * 3
		19: return 55 + 5 * rank + 5 * mini(rank, 4)
		21: return [58, 68, 78, 88, 98, 105, 115, 125, 130][rank]
		23, 39, 40: return 65 + 10 * rank
		24, 25, 27, 29, 35: return 70 + 10 * rank
		28, 42: return 50 + 10 * rank
		30: return 110 + 10 * rank
		31, 37: return 80 + 10 * rank
		32: return 68 + 10 * rank
		33: return mini(145, 70 + 10 * rank)
		34: return 90 + 5 * rank + (5 if rank >= 2 else 0)
		36: return [80, 70, 60, 55, 50, 145, 135, 125, 115][rank]
		41: return 55 + 10 * rank
		51: return 70 + 5 * rank
		52: return 70 + 5 * rank + (5 if rank >= 6 else 0)
	return 0


## 6035B0 / 607FC4 / 622300. Each deficient attribute is rounded separately.
static func mana_cost(id: int, rank: int, stats: Dictionary) -> int:
	if rank < 0 or rank > MAX_RANK:
		return 0
	var requirements: Vector3i = REQUIREMENTS.get(id, Vector3i.ZERO)
	var deficit := 0
	for axis in 3:
		if requirements[axis] > 0:
			var value := int(stats.get(["intelligence", "strength", "leadership"][axis], 0))
			@warning_ignore("integer_division")
			deficit += maxi(0, 100 - (value * 100) / requirements[axis])
	@warning_ignore("integer_division")
	return _base_cost(id, rank) + deficit / 30


## 6058D2 validates the selected target. Effects use a separate radius check.
static func _target(id: int) -> String:
	match id:
		0, 1, 2, 3, 13, 15, 20, 21, 22, 35, 38, 39, 51: return "ally"
		7, 8, 14, 17, 18, 19, 26, 28, 29, 31, 32, 33, 34, 36, 41, 52: return "enemy"
		9: return "self"
		4, 5, 6, 23, 25, 27, 30, 40, 42: return "ground"
		24, 37: return "own"
		43, 44, 45, 46, 47, 48, 49, 50: return "passive"
	return ""


## 6091E0 / 60DB60 / 60E900. Count measures half-cells, not a limit on recipients.
static func _half_cells(id: int, r: int) -> int:
	match id:
		0, 31, 39: return 1 + (r >> 1)
		1, 20, 37: return 2 + r
		2, 8, 21, 22, 51: return 1 + (r >> 2)
		3: return [1, 2, 2, 3, 3, 4, 4, 5, 6][r]
		5: return 8
		18: return 2
		19: return 3
		23: return 10
		24: return 1 + r
		25: return 4 + r
		# 5E1481 uses whole cells. The other zone queries take half-cells.
		27: return 2 * [2, 3, 3, 4, 4, 4, 5, 5, 5][r]
		30: return 2 + r
		# 60E604 sets the parent rock's radius and spawn budget to five.
		42: return 5
		7: return [1, 1, 1, 1, 1, 2, 2, 2, 3][r]
		14: return 2 if r == 8 else 1
		26, 28, 29, 34, 38: return 1 + r
		32: return 1 + r - (1 if r >= 5 else 0)
		33: return [1, 2, 3, 3, 4, 4, 5, 5, 6][r]
		36: return 2 if r >= 5 else 1
		40: return 4 + r
		41: return 8 + r
		52: return mini(5, 1 + r)
	return 0


## 5E5260. A permanent slot has a sentinel value instead of a countdown.
static func _duration(id: int, r: int) -> int:
	match id:
		0: return 30 + 10 * r
		2, 15: return 120 if r == 8 else 30 + 10 * r
		14: return 25 + 5 * r
		17, 21: return 80 if r == 8 else 30 + 5 * r
		22: return 30 + 5 * r + (5 * (r - 4) if r >= 6 else 0)
		26: return 8 + 2 * r
		27: return 20 + 20 * r
		28, 29, 31, 32, 33, 39: return 10 + 10 * r
		37, 38: return -1
		40: return 10 + 2 * r
		43, 44, 45, 46, 47, 49, 50: return 15
		48: return 30 if r == 8 else 12 + 2 * r
		51: return 30 + 5 * r
		52: return [10, 13, 16, 19, 21, 24, 27, 30, 33][r]
	return 0


static func describe(id: int, rank: int = 0) -> Dictionary:
	if Skills.label(id).is_empty() or rank < 0 or rank > MAX_RANK:
		return {}
	var passive := id >= 43 and id <= 50
	var count := _half_cells(id, rank)
	var length := _duration(id, rank)
	var info := {"id": id, "rank": rank, "passive": passive, "group": int(passive),
			"cost": _base_cost(id, rank), "target": _target(id), "count": count,
			"radius": count * 0.5, "duration": -1 if length < 0 else length * DURATION_SCALE,
			"amount": 0, "attack_pct": 0, "defense": 0, "speed": 0, "flags": 0,
			"self_centered": id in [9, 41], "interval": 0, "supported": id in SUPPORTED}
	match id:
		0, 44: info.defense = 1 + rank
		1: info.amount = [30, 35, 40, 45, 50, 55, 60, 70, 100][rank]
		2, 43: info.attack_pct = ATTACK_BONUS[rank]
		3: info.amount = 200 if rank == 8 else 100 + 10 * rank
		# 4E3410 / 4E387B. Damage comes from the fire object, not rank.
		5:
			info.amount = 20
			info.field_steps = 2000
		6:
			info.amount = 30
			info.radius = 20.0 / CELL
			info.durability = 200
		18: info.amount = 50 + rank * 10
		19: info.amount = 30 + rank * 10
		23:
			info.amount = 50 + rank * 5
			info.field_steps = 100
		25: info.field_steps = (15 + rank * 2) * DURATION_SCALE
		27:
			info.field_steps = 300
			info.amount = 4
			info.flags = 0x100
		30:
			info.amount = [64, 68, 72, 77, 82, 88, 94, 101, 110][rank]
			info.field_steps = 100
		42: info.amount = [60, 64, 68, 72, 76, 80, 86, 92, 100][rank]
		7: info.amount = 100 + 5 * rank + 5 * mini(3, rank)
		8: info.amount = 95 if rank == 8 else 50 + 5 * rank
		# 5E576C / 4AC24E. Exploration uses whole cells and a strict radius.
		9: info.radius = 25.0 if rank == 8 else 15.0 + rank
		14: info.flags = 0x8
		17: info.flags = 0x20
		# 60AD23 / 4AEDC0 scan an inclusive square in whole cells.
		24: info.radius = count - 1
		31:
			info.flags = 0x1000
			info.attack_pct = ATTACK_BONUS[rank]
			info.defense = -2 - rank
		37: info.flags = 0x4000
		39:
			info.flags = 0x8000
			info.attack_pct = ATTACK_BONUS[rank]
			info.defense = [3, 6, 9, 12, 15, 18, 21, 23, 25][rank]
		15:
			info.attack_pct = [8, 13, 19, 25, 32, 40, 49, 58, 70][rank]
			info.defense = -1 - rank
			info.flags = 0x10
		20: info.amount = 5 + 5 * rank
		21: info.flags = 0x40
		22:
			info.speed = 1 + (rank >> 2)
			info.flags = 0x10000
		26: info.flags = 0x400
		28:
			info.flags = 0x200
			info.amount = 3
		29:
			info.attack_pct = -3 - rank
			info.defense = -1 - rank
		32: info.speed = -2 if rank >= 5 else -1
		33: info.defense = -2 - rank
		34: info.amount = 100 if rank == 8 else 10 + 10 * rank
		38: info.amount = [40, 45, 53, 60, 65, 75, 82, 90, 100][rank]
		40: info.flags = 1
		41: info.amount = 60 + 2 * rank
		45, 46: info.attack_pct = 5 + 2 * rank
		# 5F6470 compares the old counter before incrementing it.
		47, 49, 50:
			info.interval = ((13 if id == 47 else 11) - rank) * DURATION_SCALE + 1
			info.amount = 1
		48: info.speed = 1
		51:
			info.amount = 5 if rank == 0 else 9 + rank
			info.flags = 0x20000
		52: info.flags = 0x80
	return info


## 5E4EE0 / 622190. Interleave active and passive slots in index order.
## Callers must skip 45 on foot, and 46 unless the recipient is an archer.
static func attack(value: int, id: int, rank: int) -> int:
	var percent := int(describe(id, rank).get("attack_pct", 0))
	@warning_ignore("integer_division")
	return (value * (100 + percent)) / 100


## 5E4DB0 / 622210. Apply after level and research. Clamp after each slot.
static func defense(value: int, id: int, rank: int) -> int:
	return maxi(0, value + int(describe(id, rank).get("defense", 0)))


## 608804 / 5EC81E / 5ED7A1. No source for armour calculation. Split before
## absorbing damage with 38. Recovery uses nominal damage even on an overkill.
static func drain(rank: int, mounted: bool) -> Dictionary:
	var amount := int(describe(7, rank).get("amount", 0))
	var mount_loss := (amount >> 1) if mounted else 0
	return {"hp_damage": amount - mount_loss, "horse_damage": mount_loss, "heal": amount >> 2}


## 5E566C / 4BAAA0. Return the HP after healing an eligible live unit.
static func healed_hp(hp: int, maximum: int, rank: int) -> int:
	if hp <= 0 or rank < 0 or rank > MAX_RANK:
		return hp
	return mini(maximum, hp + int(describe(3, rank).amount))


## Apply only while a granted 51 status exists. Use the caller's simulation RNG.
static func strike(damage: int, rank: int, random_value: int) -> int:
	if rank < 0 or rank > MAX_RANK:
		return damage
	return Rules.combat_damage_modifier(0x20000, damage, [rank], true, random_value).damage
