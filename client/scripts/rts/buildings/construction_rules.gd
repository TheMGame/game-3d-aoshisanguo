extends RefCounted
## FUN_004be650, 004be800, 004bbd20. Order and requirements for the
## fifteen city commands. Each row gives the key, local prerequisite and
## minimum faction technology. The original menu scans these slots in order
## and skips locked plans, regardless of the order in which buildings finish.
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


static func requirement(game: RtsMatch, kind: String, index := -1) -> String:
	if index < 0:
		index = game.active_map
	if game.research == null:
		return "" # The standalone model inspection scene can exercise all meshes.
	if not PLANS.has(kind):
		return "民居的另一种样式仅供图鉴查看。"
	var row: Array = PLANS[kind]
	var needed: String = row[1]
	var missing := PackedStringArray()
	if not needed.is_empty() and game.first_building(needed, index, 0) == null:
		if needed != "house" or game.first_building("house_alt", index, 0) == null:
			missing.append("本城建成" + str(game.config.buildings[needed].label))
	if game.research.level < row[2]:
		missing.append("势力科技达到" + LEVELS[row[2]])
	return "，".join(missing)


# 0x5910C1 / 0x59111D. Disabled commands retain their slot in the menu.
# Site searches can still inspect an empty plot before the stores are full.
static func restriction(game: RtsMatch, kind: String, check_cost := true, index := -1) -> String:
	if index < 0:
		index = game.active_map
	if kind == "shipyard" and game.research != null and (index >= game.maps.size() or not game.maps[index].layout.get("allows_shipyard", false)):
		return "本城不支持造船"
	if check_cost:
		var cost: Dictionary = game.config.buildings[kind].cost
		if not game.can_pay(index, cost):
			return game._missing_materials(index, cost)
	return ""


static func blocked_reason(game: RtsMatch, kind: String, check_cost := true, index := -1) -> String:
	var missing := requirement(game, kind, index)
	return explain(game, kind, missing, check_cost, index)


static func explain(game: RtsMatch, kind: String, missing: String, check_cost := true, index := -1) -> String:
	if index < 0:
		index = game.active_map
	if missing.is_empty():
		return restriction(game, kind, check_cost, index)
	var reason := "需要" + missing
	if check_cost and PLANS.has(kind):
		var cost: Dictionary = game.config.buildings[kind].cost
		if not game.can_pay(index, cost):
			reason += "，建造费" + game._missing_materials(index, cost)
	return reason


static func research_hint(game: RtsMatch, kind := "") -> String:
	var lab := game.research
	if lab == null or lab.level >= lab.MAX_LEVEL:
		return ""
	if not kind.is_empty() and (not PLANS.has(kind) or lab.level >= PLANS[kind][2]):
		return ""
	var target: String = LEVELS[lab.level + 1]
	var left := maxi(0, lab.REQUIRED - lab.tier_count())
	if left == 0 and not lab.can_upgrade():
		return "势力科技正在升至%s。" % target
	var steps := PackedStringArray()
	if not game.structures.any(func(site): return site.side == 0 and site.kind == "academy" and site.is_complete()):
		steps.append("先建翰林院（Z、A）")
	if left > 0:
		if lab.level > 0 and not lab.has_officer():
			steps.append("在君主面板任命科技官")
		steps.append("还需完成 %d 项%s研究" % [left, LEVELS[lab.level]])
	var cost: int = lab.upgrade_option().cost.gold
	steps.append("点「升级」支付 %d 金升至%s" % [cost, target])
	if cost > game.treasury:
		steps.append("升级还差 %d 金" % (cost - game.treasury))
	return "，".join(steps) + "。"
