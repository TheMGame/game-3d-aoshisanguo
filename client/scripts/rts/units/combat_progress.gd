extends RefCounted
## Skirmish combat progression for regular troops, elites and generals.

const REGULARS := ["swordsman", "spearman", "archer"]
const ELITES := ["axeman", "gold_spearman", "crossbowman"]
const SOLDIERS := REGULARS + ELITES
# 5E6EC4 sets the initial gauge. 5E6F70 skips reassignment at the same level.
# 5E6F70 / 601F50 set subsequent limits and fill the gauge at the level cap.
const SOLDIER_LIMITS := [100, 32, 40, 48, 64]
const GENERAL_LIMITS := [30, 40, 50, 60, 70, 80, 90, 100, 120]
# 5E7031..5E704F. Level three retains the attack gained at level two.
const SOLDIER_BONUSES := [Vector2i.ZERO, Vector2i(2, 0), Vector2i(2, 2), Vector2i(4, 4), Vector2i(8, 8)]
const GENERAL_MODELS := {"MODEL-184": "warrior", "MODEL-024": "defender",
		"MODEL-025": "mystic", "MODEL-023": "strategist"}
# 602242..60233A. Intelligence, strength, leadership per promotion.
const GROWTH := {"warrior": Vector3i(2, 4, 2), "defender": Vector3i(2, 3, 3),
		"mystic": Vector3i(3, 2, 3), "strategist": Vector3i(4, 2, 2)}


static func max_level(general: bool) -> int:
	return GENERAL_LIMITS.size() if general else SOLDIER_LIMITS.size()


static func limit(general: bool, level: int) -> int:
	var index := clampi(level, 1, max_level(general)) - 1
	return GENERAL_LIMITS[index] if general else SOLDIER_LIMITS[index]


static func valid(general: bool, level: int, xp: int) -> bool:
	if level < 1 or level > max_level(general) or xp < 0:
		return false
	var ceiling := limit(general, level)
	return xp == ceiling if level == max_level(general) else xp <= ceiling


## 5ED16A / 60298A. A soldier can turn against its own side while
## bewitched. A non-hostile kill has a separate, much smaller award.
static func award(killer_kind: String, victim_kind: String, hostile := true) -> int:
	if killer_kind != "general" and killer_kind not in SOLDIERS:
		return 0
	if victim_kind == "general":
		return 20 if hostile else 1
	if victim_kind in SOLDIERS:
		if not hostile:
			return 1 if killer_kind == "general" else 3
		return 10 if killer_kind == "general" else 20
	return 0


## Apply once to a fresh copy of level-one stats, including any research.
## The unit tracks level, experience and current health separately.
static func apply(stats: Dictionary, general: bool, level: int) -> void:
	var promotions := clampi(level, 1, max_level(general)) - 1
	if promotions == 0:
		return
	var bonus: Vector2i
	if general:
		var model: String = GENERAL_MODELS.get(stats.get("model_id", ""), stats.get("model", ""))
		if stats.has("hp"):
			stats.hp += 80 * promotions
		if not GROWTH.has(model):
			return
		var gain: Vector3i = GROWTH[model] * promotions
		for i in 3:
			var key: String = ["intelligence", "strength", "leadership"][i]
			if stats.has(key):
				stats[key] = mini(100, int(stats[key]) + gain[i])
		# 602147..60223C. Strategists gain extra attack at 2/6 and defence at 4/8.
		bonus = Vector2i(promotions, promotions)
		match model:
			"warrior":
				bonus.x += promotions
			"defender":
				bonus.y += promotions
			"strategist":
				for new_level in range(2, promotions + 2, 2):
					if new_level in [2, 6]:
						bonus.x += 1
					else:
						bonus.y += 1
	else:
		bonus = SOLDIER_BONUSES[promotions]
	for key in ["damage", "min_damage", "max_damage"]:
		if stats.has(key):
			stats[key] += bonus.x
	if bonus.y > 0:
		# Both the stat getter and 5E8E40 add the level channel. Research is
		# still added separately, once, when resolving a hit.
		for key in ["armour", "shield"]:
			stats[key] = stats.get(key, 0) + 2 * bonus.y
