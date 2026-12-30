extends RefCounted
## One project and incense reserve per temple. Production bonuses belong to a city.
signal completed

const Inn := preload("res://scripts/rts/economy/inn_recruitment.gd")
const Search := preload("res://scripts/rts/map/opening_workers.gd")
const START_FORTUNE := 60 # Ordinary skirmish, 628794 -> 45E3A1 -> 472740.
const LEGACY_FORTUNE := 50 # Standalone missions and slots predating temple state.
const REVIVE := 12
const PERIOD := 26 * 12
# 4655E0, 34-byte entries, fields +24 through +32. Icons use the same order.
const RITES := [
	["大雩", "抑制旱灾", 900, 50, 50, 25, 15],
	["社稷", "抑制涝灾", 900, 50, 50, 50, 20],
	["郊祀", "抑制蝗灾", 1500, 80, 50, 50, 20],
	["祀岳", "抑制瘟疫", 1500, 100, 50, 50, 20],
	["祭孔", "抑制暴乱", 1500, 100, 50, 50, 30],
	["祖腊", "抑制地震", 1500, 130, 50, 50, 60],
	["幢麾", "恢复所有人员的体力", 2100, 130, 50, 50, 80],
	["亲蚕", "本城作坊生产速度加倍", 2100, 130, 25, 25, 70],
	["亲耕仪", "本城农场产量加倍", 2100, 150, 25, 25, 70],
	["圆丘礼", "恢复所有马匹的生命值", 2100, 200, 25, 25, 70],
	["高禖", "恢复所有人员的生命值", 1000, 200, 100, 100, 95],
	["禘祫", "增加国运 3 点", 1000, 200, 100, 100, 95],
]

var game: RtsMatch
var inns: Inn
var officer: RtsUnit
var fallen := {}
# Retain a general's level and XP while listed or reserved by a revival.
var revival_progress: Dictionary[int, Vector2i] = {}
var revival_ranks: Dictionary[int, Dictionary] = {}
var fortune := LEGACY_FORTUNE
var bonuses := {}
var disasters := {}
var relief := {}
var jobs: Dictionary[RtsStructure, Dictionary] = {}


func _init(match_game: RtsMatch) -> void:
	game = match_game


func has_officer() -> bool:
	return is_instance_valid(officer) and officer.alive and officer.side == 0 and officer.kind == "general"


func remember(unit: RtsUnit) -> void:
	if unit.side != 0 or unit.kind != "general" or not unit.has_meta("person_id"):
		return
	var id: int = unit.get_meta("person_id")
	if game.config.generals.has(id):
		revival_progress[id] = Vector2i(unit.combat_level, unit.combat_xp)
		if not unit.magic.ranks.is_empty():
			revival_ranks[id] = unit.magic.ranks.duplicate()


func on_fallen(id: int, side: int) -> void:
	inns.on_fallen(id)
	if side == 0 and inns.pool.has(id):
		fallen[id] = true
	else:
		fallen.erase(id)
		revival_progress.erase(id)
		revival_ranks.erase(id)
	if not has_officer():
		officer = null


func candidates() -> Array:
	return fallen.keys().filter(func(id): return inns.pool.get(id, 0) > 0)


static func cost(index: int) -> Dictionary:
	var row: Array = RITES[index]
	return {"food": row[3], "wine": row[4], "meat": row[5]}


func revival_stats(id: int) -> Dictionary:
	var stats: Dictionary = game.config.generals[id].duplicate()
	var progress: Vector2i = revival_progress.get(id, Vector2i(1, 0))
	stats.level = progress.x
	stats.experience = progress.y
	RtsUnit.Progress.apply(stats, true, progress.x)
	return stats


func revive_price(id: int) -> int:
	# 61AD20 calls 61ABC0 without the city morale surcharge.
	return floori(Inn.fee(revival_stats(id), 100) / 5.0)


func block_reason(site: RtsStructure, index: int, id := -1, side := 0) -> String:
	if game.finished or game.paused or not is_instance_valid(site) or site.kind != "temple" \
			or site.side != side or not site.is_complete() or jobs.has(site) or site not in game.structures \
			or (side != 0 and (not game.rival_factions.has(side) or index == REVIVE)):
		return "寺庙当前不可用。"
	if index < 0 or index > REVIVE:
		return "请选择祭祀项目。"
	if index == REVIVE:
		if id not in candidates():
			return "请选择阵亡武将。"
	elif index >= 6 and not (has_officer() if side == 0 else game.appointed(RtsMatch.Office.RITUAL, side) != null):
		return "进行国家祭祀必须任命祭祀官员！"
	var need: int = 50 if index == REVIVE else RITES[index][6]
	if site.incense < need:
		return "香火不足，还需 %d。" % (need - site.incense)
	var price := {"gold": revive_price(id)} if index == REVIVE else cost(index)
	if not game.can_pay(site.map_index, price):
		return game._missing_materials(site.map_index, price)
	return ""


func start(site: RtsStructure, index: int, id := -1, side := 0) -> bool:
	var reason := block_reason(site, index, id, side)
	if not reason.is_empty():
		if side == 0:
			game.notice.emit(reason)
		return false
	var revive := index == REVIVE
	var price := {"gold": revive_price(id)} if revive else cost(index)
	if not game.pay(site.map_index, price):
		return false
	site.incense -= 50 if revive else int(RITES[index][6])
	if revive:
		inns.pool.erase(id)
		fallen.erase(id)
	site.set_temple_stage(1)
	jobs[site] = {"index": index, "person": id if revive else -1, "paid": price,
			"ticks": 2000 if revive else RITES[index][2], "elapsed": 0}
	return true


func cancel(site: RtsStructure) -> bool:
	if not jobs.has(site) or game.finished or game.paused:
		return false
	var job := jobs[site]
	game.refund(site.map_index, job.paid)
	if job.index == REVIVE:
		site.incense += 50
		# 4236D0 re-enters the initial four-round death stage.
		on_fallen(job.person, 0)
	else:
		site.incense += int(RITES[job.index][6])
	jobs.erase(site)
	site.set_temple_stage(0)
	return true


func multiplier(city: int, index: int) -> int:
	return 2 if bonuses.get(city, {}).get(index, 0) > 0 else 1


func tick(step: int) -> void:
	# 471520 / 423220 / 45BF43. Seventh phase of a twelve-phase cycle.
	if step % PERIOD == 6 * 26:
		for site in game.structures:
			if site.kind == "temple" and site.is_complete() and not jobs.has(site):
				site.incense = mini(100, site.incense + 2)
		for timers: Dictionary in bonuses.values():
			for key in timers:
				timers[key] = maxi(0, timers[key] - 1)
	if step % Inn.PERIOD == 0:
		for id in fallen.keys():
			if inns.pool.get(id, 0) <= 0:
				fallen.erase(id)
				revival_progress.erase(id)
				revival_ranks.erase(id)
	if jobs.is_empty():
		return
	for site in jobs.keys():
		if not site.is_complete() or (site.side != 0 and not game.rival_factions.has(site.side)):
			cancel(site)
			continue
		var job := jobs[site]
		if job.elapsed < job.ticks:
			job.elapsed += 1
			if job.elapsed * 4 % job.ticks == 0:
				site.set_temple_stage(stage(job))
			continue
		if job.index == REVIVE:
			if not _revive(site, job.person):
				continue
		else:
			_apply(site.map_index, job.index, site.side)
		jobs.erase(site)
		site.set_temple_stage(0)
		if site.side == 0:
			completed.emit()
			game.notice.emit("祭祀完成！")


static func stage(job: Dictionary) -> int:
	return mini(4, 1 + floori(4.0 * job.elapsed / job.ticks))


func _revive(site: RtsStructure, id: int) -> bool:
	var cell := inns._spawn_cell(site)
	if cell == Search.MISSING:
		return false
	var point := game.maps[site.map_index].cell_center(cell)
	var unit := game.spawn_unit("general", 0, site.map_index, point, id)
	var progress: Vector2i = revival_progress.get(id, Vector2i(1, 0))
	unit.restore_combat(progress.x, progress.y)
	unit.magic.ranks = revival_ranks.get(id, {}).duplicate()
	revival_ranks.erase(id)
	unit.health = float(unit.data.hp)
	revival_progress.erase(id)
	unit.set_meta("spawn_search_cell", cell)
	if not game.config.has("skirmish"):
		unit.add_general_nameplate()
	unit.set_meta("revived", true)
	game.unit_ready.emit(unit)
	game._send_to_rally(site, unit)
	game.notice.emit("%s已复活。" % unit.data.label)
	return true


func clear_affliction(city: int, index: int) -> void:
	if index not in [3, 4]:
		return
	var key := "plague_city" if index == 3 else "riot_city"
	for unit in game.units:
		if unit.get_meta(key, -1) == city:
			unit.remove_meta(key)
			if index == 4 and unit.intent == "暴乱":
				unit.intent = ""


func _apply(city: int, index: int, side := 0) -> void:
	# 423E80. Local rites end existing disasters, with no immunity timer.
	match index:
		0, 1, 2, 3, 4, 5:
			if disasters.has(city) and disasters[city].erase(index):
				relief.get(city, {}).erase(index)
				clear_affliction(city, index)
				if side == 0:
					game.notice.emit("%s已解除。" % str(RITES[index][1]).trim_prefix("抑制"))
		7, 8:
			if not bonuses.has(city):
				bonuses[city] = {}
			bonuses[city][index] = 60
		11:
			if side == 0:
				fortune = mini(100, fortune + 3)
			else:
				var faction: Dictionary = game.rival_factions[side]
				faction.fortune = mini(100, faction.fortune + 3)
		6, 9, 10:
			for unit in game.units:
				if unit.side != side or not unit.alive or unit.summon_id >= 0:
					continue
				if index == 9:
					if unit.mount != null:
						unit.mount.health = unit.mount.data.hp
					if unit.kind == "horse":
						unit.health = unit.data.hp
				elif index == 10 and unit.kind == "worker" and unit.map_index == city:
					# 424685 treats local personnel before the army-wide pass.
					unit.health = unit.data.hp
				elif unit.kind in RtsUnit.SOLDIERS or unit.kind in ["general", "commander"]:
					if index == 6:
						unit.stamina = 100.0
						unit.hungry = false
					else:
						unit.health = unit.data.hp
