extends RefCounted
## Local skirmish adapter. Decisions use the original step counters, independent of rendering.
const Rules := preload("res://scripts/sim/skirmish_ai_rules.gd")
const City := preload("res://scripts/sim/sim_city.gd")
const Plans := preload("res://scripts/rts/buildings/construction_rules.gd").PLANS
const FIELD := RtsMatch.CityConnections.FIELD
var cities := {}
var _distances := {}


func setup(game: RtsMatch, opening := true) -> void:
	cities.clear()
	_distances.clear()
	for index in range(2, 2 + int(game.config.skirmish.ai)):
		var stock := game.stocks[index]
		if opening:
			for key: String in game.STORES:
				stock.amounts[key] = Rules.opening_stock(stock.count(key), game.config.skirmish.difficulty)
		if not stock.amounts.has("gold"):
			stock.amounts.gold = int(game.config.starting_gold)
		cities[index] = {"requests": {}, "scores": {}, "training": 0, "residents": int(game.config.starting_residents), "morale": game.morale}


static func valid(value: Variant, count: int) -> bool:
	if not value is Dictionary or value.size() != count:
		return false
	for index in range(2, count + 2):
		var row: Variant = value.get(index)
		if not row is Dictionary or not row.get("requests") is Dictionary or not row.get("scores") is Dictionary:
			return false
		if not row.get("training") is int or not row.get("residents") is int or not row.get("morale") is int:
			return false
		if row.training < 0 or row.training > 100000000 or row.residents < 0 or row.morale < 0 or row.morale > 100:
			return false
		for key in row.requests:
			if key not in Rules.SLOTS or not row.requests[key] is int or row.requests[key] < 0 or row.requests[key] > Rules.MAX_PRIORITY:
				return false
		for key in row.scores:
			if not key is Vector2i or not row.scores[key] is int or row.scores[key] < 0:
				return false
	return true


func advance(game: RtsMatch, step: int) -> void:
	var phase := step % Rules.PERIOD
	if step % 26 != 4 and phase not in [0, 26, 52, 88, 156, 270]:
		return
	var day := (step / Rules.PERIOD) % 7 + 1
	for index: int in cities:
		var state: Dictionary = cities[index]
		var side := index - 1
		var arch := game.first_building("arch", index, side)
		if arch == null or game.first_building("office", index, side) == null:
			continue
		if step % 26 == 4:
			var stores := []
			for key: String in game.STORES:
				stores.append(game.stocks[index].count(key))
			var tier := Rules.wealth(game.stocks[index].count("gold"), stores)
			state.training = mini(100000000, state.training + 20 * maxi(1, tier))
		if phase == 0:
			_build(game, arch, state)
			if day == 5:
				_inn(game, arch, state)
		elif phase == 156:
			_labor(game, arch, state)
		elif (day == 2 and phase == 270) or (day == 5 and phase == 88):
			_request_missing(game, arch, state, "academy", 1)
		if is_finite(game.config.opponent_scout_seconds) and phase in [26, 52]:
			_campaign(game, index, state, phase == 26)


func _request_missing(game: RtsMatch, arch: RtsStructure, state: Dictionary, kind: String, weight: int) -> void:
	for site in game.structures:
		if site.map_index == arch.map_index and not site.destroyed and site.side == arch.side and site.kind == kind:
			return
	Rules.add_request(state.requests, kind, weight)


func _inn(game: RtsMatch, arch: RtsStructure, state: Dictionary) -> void:
	var officers := 0
	for unit in game.units:
		if unit.side == arch.side and unit.alive and unit.kind == "general":
			officers += 1
	if officers >= 30:
		return
	var inn := game.first_building("inn", arch.map_index, arch.side)
	if inn == null:
		_request_missing(game, arch, state, "inn", 1)
	else:
		game.inns.computer_recruit(inn, state.morale, game._draw_sample)


func population() -> void:
	for state: Dictionary in cities.values():
		var row := {"population": state.residents, "morale": state.morale, "floor": 1000, "ceiling": 80000}
		City.step_state(row, {"type": "POP-R004"})
		state.residents = row.population


func taxes(game: RtsMatch) -> void:
	for index: int in cities:
		var state: Dictionary = cities[index]
		for site in game.structures:
			if site.side != index - 1 or not site.is_complete() or site.kind not in ["office", "village"]:
				continue
			var city := site.kind == "office"
			var row := {"population": state.residents if city else site.villagers,
					"rate": 10 if city else site.tax_rate, "taxBase": 50 if city else 0, "ownerKind": 3}
			City.step_state(row, {"type": "ECON-R002"})
			game.stocks[index].add("gold", row.tax)
		state.morale = mini(100, state.morale + 4)


func _free_worker(unit: RtsUnit) -> bool:
	return unit.on_ground() and unit.clearing_site == null and unit.assigned == null and (
			unit.orders.is_empty() or unit.orders[0].kind == RtsOrder.Kind.GATHER)


func _labor(game: RtsMatch, arch: RtsStructure, state: Dictionary) -> void:
	var index := arch.map_index
	var stock := game.stocks[index]
	var idle: Array[RtsUnit] = []
	var counts := {}
	for unit in game.units:
		if unit.side != arch.side or unit.map_index != index or unit.kind != "worker" or not unit.alive:
			continue
		var key := ""
		if unit.assigned != null:
			key = unit.assigned.reserved_jobs.get(unit, "")
		elif _free_worker(unit):
			if not unit.orders.is_empty():
				key = unit.orders[0].option
			else:
				idle.append(unit)
		counts[key] = counts.get(key, 0) + 1
	# The opening already sends five workers for wood. Reassign only surplus hands.
	for unit in game.units:
		if unit.side == arch.side and unit.kind == "worker" and unit.map_index == index and _free_worker(unit) \
				and not unit.orders.is_empty() and unit.cargo_material == 0:
			var key := unit.orders[0].option
			if counts.get(key, 0) > Rules.LABOR.get(key, 0):
				counts[key] -= 1
				idle.append(unit)
	var workers := game.worker_count(arch.side)
	if workers < 20:
		Rules.add_request(state.requests, "worker", 1)
	for job: String in Rules.LABOR:
		if stock.count(job) >= 500:
			continue
		var missing: int = Rules.LABOR[job] - counts.get(job, 0)
		for n in missing:
			if idle.is_empty() or not _assign(game, arch, state, idle.back(), job):
				break
			counts[job] = counts.get(job, 0) + 1
			idle.pop_back()
	var difficulty: int = game.config.skirmish.difficulty
	if Rules.training_due(state.training, difficulty):
		var hall := game.first_building("barracks", index, arch.side)
		if hall == null:
			_request_missing(game, arch, state, "barracks", 10)
		elif workers > 6 and not idle.is_empty() and hall.queue.is_empty():
			var training := RtsOrder.new(RtsOrder.Kind.TRAIN, index, hall.position, hall, hall.data.trains)
			if game.command(idle.back(), training, false, arch.side):
				state.training = 0
				idle.pop_back()
	if not idle.is_empty():
		_fallback_job(game, arch, state, idle.back(), counts)


func _fallback_job(game: RtsMatch, arch: RtsStructure, state: Dictionary, unit: RtsUnit, counts: Dictionary) -> void:
	# 4579C0 picks one idle worker. The common branch balances wood and iron.
	var jobs := ["wood", "iron"]
	if game._draw_sample() % 3 == 2:
		jobs = ["grain", "meat", "food"]
		var first: String = jobs.pop_at(game._draw_sample() % 3)
		if game._draw_sample() % 2:
			jobs.reverse()
		jobs.push_front(first)
	elif counts.get("wood", 0) > counts.get("iron", 0):
		jobs.reverse()
	for job: String in jobs:
		if _assign(game, arch, state, unit, job):
			return


func _assign(game: RtsMatch, arch: RtsStructure, state: Dictionary, unit: RtsUnit, job: String) -> bool:
	if job in ["wood", "iron"]:
		var source := game.economy._nearest_source(unit, job)
		if source == null:
			return false
		var order := RtsOrder.new(RtsOrder.Kind.GATHER, arch.map_index, source.position, source, job)
		return game.command(unit, order, false, arch.side)
	var kind := "workshop" if job == "food" else "farm"
	var site := game.first_building(kind, arch.map_index, arch.side)
	if site == null:
		_request_missing(game, arch, state, kind, 2)
		return false
	if site.reserved_jobs.size() >= game.config.facility_capacity:
		return false
	var action := RtsOrder.Kind.FARM if kind == "farm" else RtsOrder.Kind.WORKSHOP
	if not game.command(unit, RtsOrder.new(action, arch.map_index, site.position, site), false, arch.side):
		return false
	game.economy.assign_job(site, unit, job)
	return true


func _build(game: RtsMatch, arch: RtsStructure, state: Dictionary) -> void:
	var index := arch.map_index
	var requests: Dictionary = state.requests
	var workers: Array[RtsUnit] = []
	var busy := {}
	for unit in game.units:
		if unit.side != arch.side or unit.map_index != index or unit.kind != "worker" or not unit.alive:
			continue
		if _free_worker(unit):
			workers.append(unit)
		elif not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.BUILD:
			busy[unit.orders[0].target] = true
	var count := game.worker_count(arch.side)
	if requests.has("worker") and arch.queue.is_empty():
		if count >= 20:
			requests.erase("worker")
		elif count >= game.population_limit(arch.side, index):
			var pending := false
			for site in game.structures:
				if site.side == arch.side and site.kind == "house" and not site.destroyed and not site.is_complete():
					pending = true
					break
			if not pending:
				Rules.add_request(requests, "house", 4)
		elif game.can_pay(index, game.config.units.worker.cost):
			arch.queue.append({"kind": "worker", "started": false, "progress": 0})
			requests.erase("worker")
	if workers.is_empty():
		return
	var active := {}
	for site in game.structures:
		if site.map_index != index or site.side != arch.side or site.destroyed or site.is_complete():
			continue
		active[site.kind] = true
		if not busy.has(site):
			_send_builder(game, workers, site)
			return
	var kind := Rules.choose(requests, active)
	if kind.is_empty():
		return
	var plan: Array = Plans[kind]
	var prerequisite: String = plan[1]
	if not prerequisite.is_empty() and game.first_building(prerequisite, index, arch.side) == null:
		requests.erase(kind)
		_request_missing(game, arch, state, prerequisite, 10)
		return
	if game.config.skirmish.tech < plan[2]:
		requests.erase(kind)
		return
	var cost: Dictionary = game.config.buildings[kind].cost
	if not game.can_pay(index, cost):
		return
	var at := _site(game, arch, kind, workers)
	if not at.is_finite():
		return
	var site := game.spawn_structure(kind, arch.side, index, at, false)
	game.pay(index, cost)
	requests.erase(kind)
	_send_builder(game, workers, site)


func _send_builder(game: RtsMatch, workers: Array[RtsUnit], site: RtsStructure) -> void:
	var map := game.maps[site.map_index]
	var best: RtsUnit
	var gap := INF
	for unit in workers:
		var diff := (map.world_to_cell(unit.position) - map.world_to_cell(site.position)).abs()
		if diff.x + diff.y < gap and map.reachable_contact(site.occupied, unit.position, [], site.areas) != RtsEconomy.MISSING:
			best = unit
			gap = diff.x + diff.y
	if best != null:
		game.command(best, RtsOrder.new(RtsOrder.Kind.BUILD, site.map_index, site.position, site), false, site.side)


func _site(game: RtsMatch, arch: RtsStructure, kind: String, workers: Array[RtsUnit]) -> Vector3:
	# 3D placement uses this map's playable cells, foundation masks and gate clearance.
	var index := arch.map_index
	var map := game.maps[index]
	var center := map.world_to_cell(arch.position)
	for radius in range(6, 65, 2):
		for offset in range(-radius, radius, 2):
			for delta in [Vector2i(offset, radius), Vector2i(radius, -offset), Vector2i(-offset, -radius), Vector2i(-radius, offset)]:
				var cell: Vector2i = center + delta
				if not map.is_free_cell(cell):
					continue
				var point := map.cell_center(cell)
				var bounds := game.build_bounds(kind, index, point)
				if not map.is_free(bounds) or game._gate_posts[index].wall.is_exterior(point):
					continue
				var areas := game.build_areas(kind, index, point)
				var exits := {}
				if not game._site_conflicts(index, areas, {}, exits).is_empty() or not exits.is_empty():
					continue
				game.change_site(index, areas, 1)
				var reachable := map.reachable_contact(bounds, workers[0].position, [], areas) != RtsEconomy.MISSING
				game.change_site(index, areas, -1)
				if reachable:
					return point
	return Vector3.INF


func _campaign(game: RtsMatch, index: int, state: Dictionary, scoring: bool) -> void:
	var holds_village := false
	var villages: Array[RtsStructure] = []
	var distances := {}
	for site in game.structures:
		if site.kind != "village" or site.map_index != FIELD:
			continue
		var key := game.maps[FIELD].world_to_cell(site.position)
		if not site.destroyed and site.side == index - 1:
			holds_village = true
		if site.destroyed or site.side == index - 1:
			state.scores.erase(key)
			continue
		var length := _route_length(game, index, site, key)
		if length < 0:
			continue
		if scoring:
			# NEW_DESIGN: estimate region hops in units of one city radius.
			var distance := ceili(float(length) / RtsMatch.CityConnections.CITY_RADIUS)
			state.scores[key] = state.scores.get(key, 0) + Rules.village_points(distance)
			continue
		distances[site] = length
		villages.append(site)
	if scoring:
		return
	# The field has no original region IDs. Visit nearer objectives first on ties.
	villages.sort_custom(func(a, b): return distances[a] < distances[b])
	var scores := []
	var assigned := []
	for village in villages:
		scores.append(state.scores.get(game.maps[FIELD].world_to_cell(village.position), 0))
		assigned.append(0)
	var troops: Array[RtsUnit] = []
	for unit in game.units:
		if unit.side != index - 1 or not RtsCombat.can_take_village(unit) or not unit.on_ground():
			continue
		if unit.orders.is_empty():
			troops.append(unit)
		elif unit.orders[0].kind == RtsOrder.Kind.CAPTURE:
			var slot := villages.find(unit.orders[0].target)
			if slot >= 0:
				assigned[slot] = 1
	# Skirmish policy. A secured foothold frees the field army for a siege.
	if game.elapsed >= 2.0 * game.config.opponent_scout_seconds:
		var field_army: Array[RtsUnit] = []
		for unit in troops.duplicate():
			if unit.map_index == FIELD:
				field_army.append(unit)
			elif unit.map_index != index:
				if _siege(game, unit, unit.map_index):
					troops.erase(unit)
		if (holds_village or villages.is_empty()) and field_army.size() >= 3:
			for unit in field_army:
				if _siege(game, unit, 0):
					troops.erase(unit)
	var choice := Rules.target(scores, assigned)
	if choice < 0:
		return
	var target := villages[choice]
	for unit in troops:
		if game.command(unit, RtsOrder.new(RtsOrder.Kind.CAPTURE, FIELD, target.position, target), false, unit.side):
			state.scores.erase(game.maps[FIELD].world_to_cell(target.position))


func _siege(game: RtsMatch, unit: RtsUnit, city: int) -> bool:
	var court := game.first_building("office", city, 0)
	var post: Variant = game.get("_gate_posts").get(city)
	if court == null or post == null:
		return false
	if unit.map_index == FIELD:
		return game.command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, city, post.land_goal), false, unit.side)
	if not post.gate.broken and post.wall.is_exterior(unit.position):
		return game.command(unit, RtsOrder.new(RtsOrder.Kind.ATTACK, city, post.gate.global_position, post.gate), false, unit.side)
	var target: Node3D = court
	var distance := INF
	for defender in game.units:
		if defender.map_index != city or defender.side != court.side or not RtsCombat.can_take_village(defender) or not game.can_target_unit(unit, defender):
			continue
		var d := unit.position.distance_squared_to(defender.position)
		if d < distance and (d <= 144 or court.occupied.grow(2).has_point(game.maps[city].world_to_cell(defender.position))):
			target = defender
			distance = d
	return game.command(unit, RtsOrder.new(RtsOrder.Kind.ATTACK, city, target.position, target), false, unit.side)


func _route_length(game: RtsMatch, index: int, site: RtsStructure, key: Vector2i) -> int:
	var id := Vector3i(key.x, index, key.y)
	if _distances.has(id):
		return _distances[id]
	var field := game.maps[FIELD]
	for offset: Vector2i in site.data.contacts:
		var path := field.route(game._gate_posts[index].outside, key + offset)
		if not path.is_empty():
			_distances[id] = path.size() - 1
			return path.size() - 1
	return -1
