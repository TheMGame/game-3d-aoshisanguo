extends RefCounted
## Local skirmish. The ordered pool belongs to the match. Each inn has its
## own guest list and one hire between two visits (41ADD0, 41AE50, 41AF30).
signal visitors_arrived(count: int)

const Search := preload("res://scripts/rts/map/opening_workers.gd")
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const PERIOD := 26 * 12 * 7 # 471520 / 4D3150 check the three inner counters only.
const CAPACITY := 3
const RETURN_DELAY := 4 + 4 # 60272F, 4D3150. Two consecutive waiting stages.
const RALLY_OFFSETS := [Vector2i(-5, 3), Vector2i(-9, 0), Vector2i(1, 6)]

var _game: RtsMatch
var pool: Dictionary[int, int] = {} # person ID -> remaining refreshes until eligible


func _init(game: RtsMatch) -> void:
	_game = game


func populate(trace: Array[Dictionary]) -> void:
	for entry in trace:
		if entry.status == "unplaced":
			pool[entry.person_id] = 0


func on_fallen(person_id: int) -> void:
	if _game.config.generals.has(person_id):
		pool[person_id] = RETURN_DELAY


func on_completed(site: RtsStructure) -> void:
	if site.kind != "inn" or not site.is_complete():
		return
	var region := _game.maps[site.map_index]
	var anchor := region.world_to_cell(site.position)
	# MODEL-000 joints 6, 7, 8 with joint 5 as fallback (41AFF0).
	var cell := anchor + Vector2i(-5, 4)
	for offset: Vector2i in RALLY_OFFSETS:
		if region.is_open(anchor + offset):
			cell = anchor + offset
			break
	site.default_rally = region.cell_center(cell)
	site.rally = site.default_rally


func seconds_left() -> int:
	return ceili((PERIOD - roundi(_game.elapsed / STEP) % PERIOD) * STEP)


func refresh(draw: Callable, weekly := true) -> void:
	var sites: Array[RtsStructure] = []
	for site in _game.structures:
		if site.kind == "inn" and site.is_complete() and site.map_index != RtsMatch.CityConnections.FIELD:
			site.inn_guests.clear()
			site.inn_hired = false
			sites.append(site)
	# 4D2F50 draws even for a full inn. Stop at the first successful placement.
	var divisor := maxi(8, sites.size())
	for id in pool:
		if pool[id] > 0:
			if weekly:
				pool[id] -= 1
			if pool[id] > 0:
				continue
		for site in sites:
			if int(draw.call()) % divisor == 0 and site.inn_guests.size() < CAPACITY:
				site.inn_guests.append(id)
				break
	var count := 0
	for site in sites:
		site.set_inn_lit(not site.inn_guests.is_empty())
		if site.side == 0:
			count += site.inn_guests.size()
	if count > 0:
		visitors_arrived.emit(count)
		_game.notice.emit("各地客栈共有 %d 位在野武将到访，按 I 查看。" % count)


static func fee(stats: Dictionary, morale: int) -> int:
	# 41AFD0 -> 61ABC0 reads the inn's city morale (+0x1B9).
	var level: int = stats.level
	var bonus := 0
	match level:
		1, 2, 3: bonus = 100
		4, 5, 6: bonus = 300
		7, 8: bonus = 800
		9: bonus = 1000
	var ability: int = stats.intelligence * 2 + stats.strength + stats.leadership
	var total := level * 1000 - 600 + bonus + 3 * (ability + 100 - morale)
	return clampi(total, 188, 10000) >> 1


func _spawn_cell(site: RtsStructure) -> Vector2i:
	var region := _game.maps[site.map_index]
	var origin := region.playable_cells.position
	var center := region.world_to_cell(site.position) + Vector2i(2, 0) # Joint 3
	var occupied := {}
	for unit in _game.units:
		if unit.map_index == site.map_index and unit.alive and not unit.indoors and not unit.in_training:
			occupied[region.world_to_cell(unit.position)] = true
	var eligible := func(cell: Vector2i) -> bool:
		return region.is_open(cell + origin) and not occupied.has(cell + origin)
	if eligible.call(center - origin):
		return center
	var cell := Search.find_cell(region.playable_cells.size, center - origin, eligible, 1, 50)
	return cell if cell == Search.MISSING else cell + origin


func computer_recruit(site: RtsStructure, morale: int, draw: Callable) -> void:
	if site.side <= 0 or site.inn_hired or not site.is_complete():
		return
	var funds := _game.stocks[site.map_index].count("gold")
	for id: int in site.inn_guests:
		var price := fee(_game.config.generals[id], morale)
		var candidate := {"fee": price, "draw": draw.call(), "available": pool.get(id, -1) == 0}
		var choice := RtsStructure.SimRules.ai_recruit_choose(_game.config.skirmish.difficulty, funds, [candidate])
		if choice.selected != null:
			_hire(site, id, price)
			return


func recruit(site: RtsStructure, person_id: int) -> bool:
	if _game.finished or _game.paused or not is_instance_valid(site) or site.kind != "inn" \
			or site.side != 0 or site.map_index == RtsMatch.CityConnections.FIELD \
			or not site.is_complete() or site not in _game.structures:
		return false
	if site.inn_hired:
		_game.notice.emit("这家客栈本轮已招募过武将。")
		return false
	if person_id not in site.inn_guests or pool.get(person_id, -1) != 0:
		_game.notice.emit("这位武将已离开客栈。")
		return false
	return _hire(site, person_id, fee(_game.config.generals[person_id], _game.city_morale(site.map_index)))


func _hire(site: RtsStructure, person_id: int, price: int) -> bool:
	var stats: Dictionary = _game.config.generals[person_id]
	var cell := _spawn_cell(site)
	if cell == Search.MISSING:
		if site.side == 0:
			_game.notice.emit("客栈附近没有可供武将出场的空地。")
		return false
	if not _game.pay(site.map_index, {"gold": price}):
		if site.side == 0:
			_game.notice.emit("金钱不足。招募%s还差 %d。" % [stats.label, price - _game.treasury])
		return false
	site.inn_guests.erase(person_id)
	site.inn_hired = true
	site.set_inn_lit(false)
	pool.erase(person_id)
	var point := _game.maps[site.map_index].cell_center(cell)
	var unit := _game.spawn_unit("general", site.side, site.map_index, point, person_id)
	unit.set_meta("spawn_search_cell", cell)
	if not _game.config.has("skirmish"):
		unit.add_general_nameplate()
	if site.side == 0:
		_game.unit_ready.emit(unit)
	_game._send_to_rally(site, unit)
	if site.side == 0:
		_game.notice.emit("%s已加入麾下，花费 %d 金钱。" % [stats.label, price])
	return true
