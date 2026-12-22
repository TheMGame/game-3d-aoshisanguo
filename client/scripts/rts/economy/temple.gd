extends RefCounted
## One project and incense reserve per temple. Production bonuses belong to a city.
signal completed

const Inn := preload("res://scripts/rts/economy/inn_recruitment.gd")
const Search := preload("res://scripts/rts/map/opening_workers.gd")
const START_FORTUNE := 50 # Neutral reference of 472740 until map-specific values are available.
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
var fortune := START_FORTUNE
var bonuses := {}
var disasters := {}
var relief := {}
var jobs: Dictionary[RtsStructure, Dictionary] = {}


func _init(match_game: RtsMatch) -> void:
	game = match_game


func has_officer() -> bool:
	return is_instance_valid(officer) and officer.alive and officer.side == 0 and officer.kind == "general"


func on_fallen(id: int, side: int) -> void:
	inns.on_fallen(id)
	if side == 0 and inns.pool.has(id):
		fallen[id] = true
	else:
		fallen.erase(id)
	if not has_officer():
		officer = null


func candidates() -> Array:
	return fallen.keys().filter(func(id): return inns.pool.get(id, 0) > 0)


static func cost(index: int) -> Dictionary:
	var row: Array = RITES[index]
	return {"food": row[3], "wine": row[4], "meat": row[5]}


func revive_price(id: int) -> int:
	# 61AD20 calls 61ABC0 without the city morale surcharge.
	return floori(Inn.fee(game.config.generals[id], 100) / 5.0)


func block_reason(site: RtsStructure, index: int, id := -1) -> String:
	if game.finished or game.paused or not is_instance_valid(site) or site.kind != "temple" \
			or site.side != 0 or not site.is_complete() or jobs.has(site) or site not in game.structures:
		return "寺庙当前不可用。"
	if index < 0 or index > REVIVE:
		return "请选择祭祀项目。"
	if index == REVIVE:
		if id not in candidates():
			return "请选择阵亡武将。"
	elif index >= 6 and not has_officer():
		return "进行国家祭祀必须任命祭祀官员！"
	var need: int = 50 if index == REVIVE else RITES[index][6]
	if site.incense < need:
		return "香火不足，还需 %d。" % (need - site.incense)
	var price := {"gold": revive_price(id)} if index == REVIVE else cost(index)
	if not game.can_pay(site.map_index, price):
		return game._missing_materials(site.map_index, price)
	return ""


func start(site: RtsStructure, index: int, id := -1) -> bool:
	var reason := block_reason(site, index, id)
	if not reason.is_empty():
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
	if jobs.is_empty():
		return
	for site in jobs.keys():
		if not site.is_complete() or site.side != 0:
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
			_apply(site.map_index, job.index)
		jobs.erase(site)
		site.set_temple_stage(0)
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


func _apply(city: int, index: int) -> void:
	# 423E80. Local rites end existing disasters, with no immunity timer.
	match index:
		0, 1, 2, 3, 4, 5:
			if disasters.has(city) and disasters[city].erase(index):
				relief.get(city, {}).erase(index)
				clear_affliction(city, index)
				game.notice.emit("%s已解除。" % str(RITES[index][1]).trim_prefix("抑制"))
		7, 8:
			if not bonuses.has(city):
				bonuses[city] = {}
			bonuses[city][index] = 60
		11:
			fortune = mini(100, fortune + 3)
		6, 9, 10:
			for unit in game.units:
				if unit.side != 0 or not unit.alive:
					continue
				if index == 9:
					if unit.mount != null:
						unit.mount.health = unit.mount.data.hp
					if unit.kind == "horse":
						unit.health = unit.data.hp
				elif unit.kind in RtsUnit.SOLDIERS or unit.kind in ["general", "commander"]:
					if index == 6:
						unit.stamina = 100.0
						unit.hungry = false
					else:
						unit.health = unit.data.hp
