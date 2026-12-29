extends RefCounted
const PERIOD := 26 * 12
const WEEK := PERIOD * 7
const NAMES := ["旱灾", "涝灾", "蝗灾", "瘟疫", "暴乱", "地震", "匪盗", "流离"]
const GOODS := ["grain", "meat", "wood", "iron", "food", "wine"]
# 46A540, 472740, 4729D0. Chance, days, divisor, topic, grain and gold per thousand.
const RULES := [[2, 40, 3, 7, 10, 0], [2, 30, 4, 8, 5, 0], [3, 20, 3, -1, 7, 0],
		[3, 20, 3, 65, 5, 10], [3, 30, 3, 18, 5, 15], [5, 30, 3, -1, 3, 7],
		[3, 50, 3, -1, 6, 6], [3, 40, 3, 27, 10, 0]]


static func quote(game: RtsMatch, city: int, index: int, side := 0) -> Array:
	var t := game.temples
	var court := game.first_building("office", city, side)
	if court == null or side < 0 or not t.disasters.get(city, {}).has(index):
		return []
	if not t.relief.has(city):
		t.relief[city] = {}
	if not t.relief[city].has(index):
		var people := game.residents if city == 0 else court.villagers
		t.relief[city][index] = [floori(people * RULES[index][4] / 1000.0), floori(people * RULES[index][5] / 1000.0), 0]
	return t.relief[city][index]


static func contribute(game: RtsMatch, city: int, index: int, side := 0) -> bool:
	if game.paused or game.finished:
		return false
	var row := quote(game, city, index, side)
	if row.is_empty() or row[2] > 0:
		return false
	var grain := mini(row[0], game.stocks[city].count("grain"))
	var gold := mini(row[1], game.treasury if side == 0 else game.stocks[city].count("gold"))
	var ratios := 0
	var parts := 0
	for i in 2:
		if row[i] > 0:
			ratios += floori(100.0 * [grain, gold][i] / row[i])
			parts += 1
	var percent := floori(float(ratios) / maxi(1, parts))
	if percent <= 0 or not game.pay(city, {"grain": grain, "gold": gold}):
		return false
	row[2] = percent
	if side == 0:
		game.notice.emit("开仓赈粮，百姓欢欣鼓舞。%s结算损失减免%d%%。" % [NAMES[index], percent])
	return true


static func advance(game: RtsMatch, step: int, draw: Callable) -> void:
	if step % PERIOD != 0 or game.research == null or not game.config.skirmish.get("disasters", false):
		return
	var protections := {}
	for site in game.structures.duplicate():
		if site.kind != "office" or not site.is_complete():
			continue
		var lab := game.research_for(site.side)
		if lab == null:
			continue
		if not protections.has(site.side):
			var topics := {}
			for project in lab.completed_projects():
				topics[lab.topic_id(project)] = true
			protections[site.side] = topics
		_city_day(game, site, step, draw, protections[site.side])


static func _city_day(game: RtsMatch, office: RtsStructure, step: int, draw: Callable, protection: Dictionary) -> void:
	var city := office.map_index
	var t := game.temples
	var local := office.side == 0
	var fortune: int = t.fortune if local else game.rival_factions[office.side].fortune
	var active: Dictionary = t.disasters.get(city, {})
	for index in active.keys():
		_daily_loss(game, office, index, draw)
		active[index] -= 1
		if active[index] > 0:
			continue
		var percent: int = t.relief.get(city, {}).get(index, [0, 0, 0])[2]
		active.erase(index)
		if t.relief.has(city):
			t.relief[city].erase(index)
		t.clear_affliction(city, index)
		var order: bool = index in [4, 6]
		var value := game.morale if city == 0 else office.local_morale
		if order:
			value = game.get("public_order") if city == 0 else office.local_order
		var loss := floori(floori(value / float(RULES[index][2])) * (100 - percent) / 100.0)
		if city != 0:
			if order:
				office.local_order -= loss
			else:
				office.local_morale -= loss
		elif order:
			game.set("public_order", value - loss)
		else:
			game.morale -= loss
		if local:
			game.notice.emit("%s结束，%s损失%d点。" % [NAMES[index], "治安" if order else "民心", loss])
	if step < 5 * WEEK or step % (4 * WEEK) != WEEK:
		return
	t.disasters[city] = active
	for i in RULES.size():
		var chance: int = RULES[i][0] + int((50 - fortune) / 10.0)
		if active.has(i) or chance <= 0 or int(draw.call()) % 100 >= chance or protection.has(RULES[i][3]):
			continue
		if i == 4 and (game.morale if city == 0 else office.local_morale) >= 80:
			continue
		active[i] = RULES[i][1]
		if local:
			quote(game, city, i)
			game.notice.emit("%s发生%s，请点击灾情查看赈济。" % [game.config.maps[city].label, NAMES[i]])


static func _daily_loss(game: RtsMatch, office: RtsStructure, index: int, draw: Callable) -> void:
	var city := office.map_index
	match index:
		3, 4:
			# 44FD2B / 44FEEF. Scan random rows from left to right.
			var status := "plague_city" if index == 3 else "riot_city"
			var region := game.maps[city]
			var candidates := {}
			for unit in game.units:
				if unit.map_index != city or unit.side != office.side or unit.kind != "worker" or not unit.on_ground() or unit.aboard != null:
					continue
				var cell := region.world_to_cell(unit.position)
				if not unit.has_meta(status):
					if not candidates.has(cell.y):
						candidates[cell.y] = []
					candidates[cell.y].append(unit)
			for attempt in (8 if index == 3 else 4):
				var y := region.playable_cells.position.y + int(draw.call()) % region.playable_cells.size.y
				if not candidates.has(y) or candidates[y].is_empty():
					continue
				var row: Array = candidates[y]
				row.sort_custom(func(a, b): return a.position.x < b.position.x)
				var victim: RtsUnit = row.pop_front()
				victim.set_meta(status, city)
				if index == 4:
					victim.clear_orders()
					victim.intent = "暴乱"
			if index == 3:
				for unit in game.units:
					if unit.alive and unit.get_meta("plague_city", -1) == city and unit.on_ground() and unit.aboard == null:
						game.combat._hit(unit, mini(4, floori(unit.health / 10.0)))
		5:
			var sites: Array[RtsStructure] = []
			for site in game.structures:
				if site.map_index == city and site.side == office.side and not site.destroyed and site.kind not in ["arch", "office", "village"]:
					sites.append(site)
			if not sites.is_empty():
				var target := sites[int(draw.call()) % sites.size()]
				game.combat._hit(target, floori(target.data.hp * 2.0 / 3) + 100 - int(draw.call()) % 200)
		6:
			var key: String = GOODS[int(draw.call()) % GOODS.size()]
			var stock := game.stocks[city]
			stock.add(key, -floori(stock.count(key) / 10.0))
		7:
			if city == 0:
				game.residents -= floori(game.residents / 30.0)
			else:
				office.villagers -= floori(office.villagers / 30.0)


static func yield_after_losses(amount: int, grain: bool, active: Dictionary) -> int:
	# 427016 / 428756. Each percentage is applied to the previous integer result.
	if not grain and active.has(0):
		amount = floori(amount * 0.1)
	if active.has(1):
		amount = floori(amount * 0.25)
	if grain and active.has(2):
		amount = floori(amount * 0.1)
	return maxi(1, amount)
