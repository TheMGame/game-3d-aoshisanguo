extends RefCounted
## FUN_004be650, 004be800, 004bbd20. Order and requirements for the
## fifteen city commands. Each row gives the key, local prerequisite and
## minimum faction technology. The lobby's city size is unrelated.
const PLANS := {
	"barracks": [KEY_W, "", 0],
	"spear_barracks": [KEY_P, "barracks", 1],
	"bow_barracks": [KEY_C, "barracks", 1],
	"warehouse": [KEY_Q, "", 0],
	"shipyard": [KEY_Y, "arsenal", 1],
	"academy": [KEY_A, "workshop", 0],
	"house": [KEY_H, "", 0],
	"arsenal": [KEY_K, "academy", 0],
	"inn": [KEY_I, "house", 1],
	"stable": [KEY_S, "farm", 1],
	"market": [KEY_M, "workshop", 2],
	"workshop": [KEY_O, "farm", 0],
	"temple": [KEY_T, "inn", 1],
	"farm": [KEY_F, "", 0],
	"elite_barracks": [KEY_U, "barracks", 1],
}
const LEVELS := ["初级", "中级", "高级"]


static func requirement(game: RtsMatch, kind: String) -> String:
	if game.research == null:
		return "" # The standalone model inspection scene can exercise all meshes.
	if not PLANS.has(kind):
		return "民居的另一种样式仅供图鉴查看。"
	var row: Array = PLANS[kind]
	var needed: String = row[1]
	var missing := PackedStringArray()
	if not needed.is_empty() and game.first_building(needed, 0, 0) == null:
		if needed != "house" or game.first_building("house_alt", 0, 0) == null:
			missing.append("本城建成" + str(game.config.buildings[needed].label))
	if game.research.level < row[2]:
		missing.append("翰林院升至" + LEVELS[row[2]])
	return "，".join(missing)
