extends RefCounted
## Military titles belong to a faction. They are independent of civil posts.

# 4A47BF through 4A4885. One of the 23 member slots holds the general.
const MAX_FOLLOWERS := 22
# 5427D8, 55B907 and 55ACCE. The reward slider starts at zero.
const MAX_GOLD := 1000
# 535270, 535380. The title index is stable in a save, smaller grades rank higher.
const FIRST := [0, 9, 23, 40, 54]
const GRADES := ["一品", "二品", "三品", "四品", "五品"]
const NAMES := [
	"丞相", "相国", "大司马", "大将军", "大都督", "太尉", "太傅", "大司空", "大司徒",
	"骠骑将军", "车骑将军", "镇东大将军", "镇南大将军", "镇西大将军", "镇北大将军",
	"征东大将军", "征南大将军", "征西大将军", "征北大将军", "光禄大夫", "卫将军", "中军大将军", "上军大将军",
	"光禄勋", "太常", "尚书令", "执金吾", "安东将军", "安南将军", "安西将军", "安北将军",
	"平北将军", "平东将军", "平南将军", "平西将军", "前将军", "后将军", "左将军", "右将军", "中领军",
	"御史中丞", "中坚将军", "骁骑将军", "游击将军", "积弩将军", "积射将军", "城门校尉",
	"典军中郎将", "积弩都尉", "持节都尉", "副军中郎将", "典铠都尉", "抚军中郎将", "武卫中郎将",
	"符节令", "鹰扬将军", "折冲将军", "伏波将军", "破虏将军", "横海将军", "楼船将军",
	"复土将军", "牙门将军", "偏将军", "裨将军",
]


static func grade(title: int) -> int:
	if title < 0 or title >= NAMES.size():
		return 6
	for rank in range(FIRST.size() - 1, -1, -1):
		if title >= FIRST[rank]:
			return rank
	return 6


static func label(title: int) -> String:
	return NAMES[title] if title >= 0 and title < NAMES.size() else "无官衔"


static func eligible(game: RtsMatch, hero: RtsUnit) -> bool:
	return not game.finished and not game.paused and game.can_hold_office(hero) and hero in game.units


static func available(game: RtsMatch, hero: RtsUnit) -> Array[int]:
	# 54391D through 5439D9. A promotion releases the old title, death frees it too.
	var result: Array[int] = []
	if not eligible(game, hero):
		return result
	var held := {}
	for unit in game.units:
		if game.can_hold_office(unit, hero.side) and unit.military_title >= 0:
			held[unit.military_title] = true
	var limit: int = FIRST[grade(hero.military_title)] if hero.military_title >= 0 else NAMES.size()
	for title in limit:
		if not held.has(title):
			result.append(title)
	return result


static func base_gain(previous: int, title: int, gold: int) -> int:
	# 601ABA uses the previous title INDEX, not its grade. With no previous
	# title, 601AC7 uses 5. This differs from the weekly comparison below.
	var difference := 0 if title < 0 else (5 if previous < 0 else previous) - grade(title)
	return 10 * difference + 2 * floori(gold / 10.0)


static func reward(game: RtsMatch, hero: RtsUnit, title: int, gold: int) -> bool:
	if not eligible(game, hero) or gold < 0 or gold > mini(MAX_GOLD, game.treasury):
		return false
	if (title == -1 and gold == 0) or (title != -1 and title not in available(game, hero)):
		return false
	var loyalty := int(hero.data.get("loyalty", 100))
	var gain := base_gain(hero.military_title, title, gold)
	if title != -1:
		hero.military_title = title
	game.treasury -= gold
	if loyalty < 100:
		hero.military_loyalty = mini(100, loyalty + gain + int(game._draw_sample()) % 5)
	return true


static func auto_title(game: RtsMatch, hero: RtsUnit) -> bool:
	# 45EA5C..45EAA9 rolls once on recruitment. Even the losing draw is
	# persisted, so reloading cannot retry it. 601820 calls the title setter
	# directly, bypassing the player's loyalty bonus and reward treasury.
	if game.finished or game.paused or not is_instance_valid(hero) or hero.ai_title_checked \
			or hero.side <= 0 or not game.rival_factions.has(hero.side) or not game.can_hold_office(hero, hero.side) \
			or hero not in game.units:
		return false
	hero.ai_title_checked = true
	if hero.military_title >= 0 or int(game._draw_sample()) % 10 >= 5:
		return false
	var held := {}
	for other in game.units:
		if game.can_hold_office(other, hero.side) and other.military_title >= 0:
			held[other.military_title] = true
	var initial := 4 - (hero.combat_level >> 1)
	for rank in range(initial, -1, -1) + range(initial + 1, FIRST.size()):
		var last: int = NAMES.size() if rank + 1 == FIRST.size() else FIRST[rank + 1]
		for title in range(FIRST[rank], last):
			if not held.has(title):
				hero.military_title = title
				return true
	return false


static func weekly_change(level: int, title: int) -> int:
	# 60706F through 6070F7. Untitled generals compare as grade 6.
	return signi(floori((10 - level) / 2.0) - grade(title))


static func weekly(game: RtsMatch) -> void:
	if game.finished or game.paused:
		return
	for hero in game.units:
		if hero.alive and hero.kind == "general" and hero.side >= 0:
			var change := weekly_change(hero.combat_level, hero.military_title)
			hero.military_loyalty = clampi(int(hero.data.get("loyalty", 100)) + change, 10, 100)
