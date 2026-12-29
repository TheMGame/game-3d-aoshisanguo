extends RefCounted
## Skirmish unlocks only. Skill IDs are stable across levels and model classes.
const Rules := preload("res://scripts/sim/sim_rules.gd")

# Class order matches opening_troops.gd. Each class has one common unlock per level.
const MODELS := ["MODEL-184", "MODEL-024", "MODEL-025", "MODEL-023"]
const COMMON := [
	[2, 20, 21, 22, 13, 41, 15, 17, 5],
	[0, 32, 1, 34, 26, 42, 39, 38, 40],
	[29, 35, 28, 18, 27, 25, 24, 4, 23],
	[3, 36, 33, 19, 14, 37, 31, 6, 30],
]
# Only the personal unlocks used by the skirmish roster. Preserve tie order.
const PERSONAL := {
	41: [48], 42: [52], 47: [46], 48: [51], 49: [51], 56: [47], 59: [44],
	65: [45], 66: [43], 67: [51], 72: [51], 76: [45], 83: [44], 84: [8],
	86: [47], 92: [9], 94: [7], 95: [48], 113: [43], 125: [44], 126: [52],
	128: [43, 47], 129: [9], 138: [8], 140: [46], 141: [48], 142: [9],
	157: [45], 163: [51], 167: [7], 169: [43], 170: [46], 171: [48], 172: [52],
	173: [9], 174: [44], 175: [45], 176: [43], 183: [8], 191: [50, 47, 49, 44],
	201: [7], 202: [8], 203: [9], 250: [51, 43], 260: [51], 347: [51, 50],
}
const PERSONAL_LEVELS := {
	7: [3, 3, 3, 3], 8: [2, 2, 2, 2], 9: [4, 4, 4, 4],
	43: [4, 5, 6, 5], 44: [5, 4, 6, 5], 45: [5, 5, 5, 5], 46: [5, 5, 5, 5],
	47: [5, 5, 5, 5], 48: [9, 9, 9, 9], 49: [8, 8, 8, 8], 50: [8, 8, 8, 8],
	51: [3, 2, 2, 2], 52: [4, 4, 4, 4],
}
const NAMES := {
	0: "天甲", 1: "避谷", 2: "勇武", 3: "医疗", 4: "召唤", 5: "地火", 6: "陷阱",
	7: "吸血", 8: "采精", 9: "开天", 13: "化身", 14: "反目", 15: "誓死", 17: "狂暴",
	18: "气箭", 19: "烈斩", 20: "激励", 21: "分影", 22: "急行", 23: "天雷", 24: "瞬移",
	25: "结界", 26: "困龙", 27: "毒雾", 28: "疲劳", 29: "柔弱", 30: "飓风", 31: "激怒",
	32: "缓行", 33: "破甲", 34: "动摇", 35: "兵偶", 36: "失蹄", 37: "埋伏", 38: "气盾",
	39: "坚壁", 40: "冰封", 41: "巨喝", 42: "落石", 43: "神武", 44: "神佑", 45: "精骑",
	46: "神射", 47: "战歌", 48: "神行", 49: "仙韵", 50: "永生", 51: "突斩", 52: "迟钝",
}

static var _rules := _build_rules()


static func _build_rules() -> Rules:
	var rules := Rules.new()
	for category in COMMON.size():
		for i in COMMON[category].size():
			var key := str(COMMON[category][i])
			var levels := [null, null, null, null]
			levels[category] = i + 1
			rules.skill_order.append(key)
			rules.skills_by_id[key] = {"enabled": true, "generic_scan": true, "thresholds": levels}
	for id in PERSONAL_LEVELS:
		rules.skills_by_id[str(id)] = {"enabled": true, "generic_scan": false, "thresholds": PERSONAL_LEVELS[id]}
	rules.persons_by_id[""] = {"personal_slots": [], "class_index": 0}
	for person in PERSONAL:
		rules.persons_by_id[str(person)] = {"personal_slots": PERSONAL[person], "class_index": 0}
	return rules


static func unlocked(person_id: int, model_id: String, level: int) -> Array[int]:
	var result: Array[int] = []
	var category := MODELS.find(model_id)
	if category < 0 or level < 1:
		return result
	# GENERAL-R002. Rebuild the unlocked list from the current level. No cast state.
	var refreshed := _rules.general_skill_refresh({"person": str(person_id) if PERSONAL.has(person_id) else "",
			"class_index": category, "eligibility_value": level, "current": []})
	for entry: Dictionary in refreshed.entries:
		result.append(int(entry.skill))
	return result


static func label(id: int) -> String:
	return NAMES.get(id, "")
