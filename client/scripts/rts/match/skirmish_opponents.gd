extends RefCounted
## Local skirmish adapter. Decisions use the original step counters, independent of rendering.
const Rules := preload("res://scripts/sim/skirmish_ai_rules.gd")
const Plans := preload("res://scripts/rts/buildings/construction_rules.gd").PLANS
const FIELD := RtsMatch.CityConnections.FIELD
var cities := {}
var _distances := {}


func setup_factions(game: RtsMatch, settings: Dictionary) -> void:
	game.rival_factions.clear()
	for side in range(1, int(settings.ai) + 1):
		var lab := RtsMatch.AcademyResearch.new(game, int(settings.tech), side)
		game.rival_factions[side] = {"research": lab, "offices": {}, "fortune": game.temples.START_FORTUNE}


func setup(game: RtsMatch, opening := true) -> void:
	cities.clear()
	_distances.clear()
	var rolls: Array[Dictionary] = []
	if opening:
		game.diplomacy.start(game.config.skirmish.ai)
		rolls = preload("res://scripts/rts/map/skirmish_start.gd").rivals(
				game._opening_random.seed, game.config.skirmish.ai, game.city_level, game.resource_level)
	for index in range(2, 2 + int(game.config.skirmish.ai)):
		var stock := game.stocks[index]
		var residents := int(game.config.starting_residents)
		if opening:
			var roll := rolls[index - 2]
			stock.amounts.gold = roll.gold
			residents = roll.residents
			for i in game.STORES.size():
				stock.amounts[game.STORES[i]] = Rules.opening_stock(roll.goods[i], game.config.skirmish.difficulty)
		if not stock.amounts.has("gold"):
			stock.amounts.gold = int(game.config.starting_gold)
		cities[index] = {"requests": {}, "scores": {}, "training": 0, "residents": residents, "morale": game.morale}
		var court := game.first_building("office", index, index - 1)
		if opening and court != null:
			court.villagers = cities[index].residents
			court.local_morale = cities[index].morale
			court.tax_rate = game.tax_rate


static func valid(value: Variant, count: int, regions := 0) -> bool:
	if not value is Dictionary or value.size() < count or (count == 0 and not value.is_empty()):
		return false
	for index in range(2, count + 2):
		if not value.has(index):
			return false
	for index in value:
		if not index is int or index < 2 or index >= maxi(count + 2, regions):
			return false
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
	# City decisions stay local. Only the acting capital schedules the army
	# and appointments, including when the former capital has fallen.
	var owners := {}
	for court in game.structures:
		if court.kind == "office" and court.map_index >= 2 and game.rival_factions.has(court.side) and court.is_complete():
			owners[court.map_index] = court.side
			if not cities.has(court.map_index):
				cities[court.map_index] = {"requests": {}, "scores": {}, "training": 0,
						"residents": court.villagers, "morale": court.local_morale}
	if phase == 0:
		_relief(game)
	for index: int in cities:
		if not owners.has(index):
			continue
		var state: Dictionary = cities[index]
		var side: int = owners[index]
		if phase in [0, 26, 52] and game.diplomacy.Transfer.capital(game, side) == index:
			if phase == 0 and day == 1:
				_fill_offices(game, side)
			if is_finite(game.config.opponent_scout_seconds) and phase in [26, 52]:
				_campaign(game, index, state, phase == 26, side)
		var arch := game.first_building("arch", index, side)
		if arch == null:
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
			_research(game, arch, state, game._draw_sample)


func _relief(game: RtsMatch) -> void:
	# Local policy, once per day. Only commit funds from the affected city.
	# The common temple and disaster systems own time, incense, fees and effects.
	const Disasters := preload("res://scripts/rts/economy/temple_disasters.gd")
	for court in game.structures:
		var side := court.side
		if court.kind != "office" or not court.is_complete() or not game.rival_factions.has(side):
			continue
		var index := court.map_index
		var active: Dictionary = game.temples.disasters.get(index, {})
		for event in active:
			Disasters.contribute(game, index, event, side)
		var ritual := -1
		for event in [3, 4, 5, 2, 1, 0]:
			if active.get(event, 0) * Disasters.PERIOD > game.temples.RITES[event][2]:
				ritual = event
				break
		if ritual < 0 and game.appointed(RtsMatch.Office.RITUAL, side) != null:
			if game.rival_factions[side].fortune <= 97 and game.config.skirmish.disasters:
				ritual = 11
			elif game.temples.multiplier(index, 8) == 1 and game.first_building("farm", index, side) != null:
				ritual = 8
		if ritual < 0:
			continue
		var shrine := game.first_building("temple", index, side)
		if shrine != null:
			game.temples.start(shrine, ritual, -1, side)
		elif cities.has(index) and game.research_for(side).level >= Plans.temple[2]:
			var arch := game.first_building("arch", index, side)
			if arch != null:
				_request_missing(game, arch, cities[index], "temple", 1)


func _fill_offices(game: RtsMatch, side: int) -> void:
	# 45E090 / 460930. Keep incumbents. First unassigned maximum wins ties.
	var free: Array[RtsUnit] = []
	for unit in game.units:
		if game.can_hold_office(unit, side):
			free.append(unit)
	for role in RtsMatch.Office.values():
		free.erase(game.appointed(role, side))
	for role in RtsMatch.Office.values():
		if game.appointed(role, side) != null:
			continue
		var best: RtsUnit
		var highest := 0
		for candidate in free:
			var score := game.office_rating(role, candidate)
			if score > highest:
				best = candidate
				highest = score
		if best != null and game.appoint_officer(role, best, side):
			free.erase(best)


func _research(game: RtsMatch, arch: RtsStructure, state: Dictionary, draw: Callable) -> void:
	var lab := game.research_for(arch.side)
	var site: RtsStructure
	for building in game.structures:
		if building.map_index == arch.map_index and building.side == arch.side and building.kind == "academy" \
				and building.is_complete() and lab.current(building).is_empty():
			site = building
			break
	if site == null:
		_request_missing(game, arch, state, "academy", 1)
		return
	# 45A600 / 45A760 / 463940. Twice the price is an affordability test,
	# not the amount paid. Group zero selects the first eligible topic.
	var options := lab.options()
	if lab.can_upgrade():
		if _can_reserve(game, site, lab.upgrade_option()) and lab.start(site, lab.UPGRADE):
			return
		var fallback := _first_topic(options, 4)
		if not options.is_empty() and (fallback.is_empty() or lab.start(site, fallback.family)):
			return
	var choice := _first_topic(options, int(draw.call()) % 5)
	if not choice.is_empty() and _can_reserve(game, site, choice):
		lab.start(site, choice.family)


func _first_topic(options: Array[Dictionary], group: int) -> Dictionary:
	for item in options:
		if group == 0 or item.group == group:
			return item
	return {}


func _can_reserve(game: RtsMatch, site: RtsStructure, item: Dictionary) -> bool:
	var reserve := {}
	for key in item.cost:
		reserve[key] = item.cost[key] * 2
	return game.can_pay(site.map_index, reserve)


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


func sync_capitals(game: RtsMatch) -> void:
	# Keep the legacy decision snapshot in sync. The office owns the city values.
	for office in game.structures:
		if office.kind == "office" and cities.has(office.map_index) and office.side > 0 and office.is_complete():
			cities[office.map_index].residents = office.villagers
			cities[office.map_index].morale = office.local_morale


func _free_worker(unit: RtsUnit) -> bool:
	return unit.on_ground() and not unit.has_meta("riot_city") and unit.clearing_site == null and unit.assigned == null and (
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
	var workers := game.worker_count(arch.side, index)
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
	_industry(game, arch, state, idle)
	if not idle.is_empty():
		_fallback_job(game, arch, state, idle.back(), counts)


func _industry(game: RtsMatch, arch: RtsStructure, state: Dictionary, idle: Array[RtsUnit]) -> void:
	var index := arch.map_index
	var side := arch.side
	var factory := game.first_building("arsenal", index, side)
	# 456100 / 456550 add two points for a missing factory or shipyard.
	# Local policy: expand after the academy, use spare labor and maintain
	# one machine and one hull per city. Existing paid jobs can resume first.
	if factory == null:
		if game.first_building("academy", index, side) != null and _can_reserve(game, arch, game.config.buildings.arsenal):
			_request_missing(game, arch, state, "arsenal", 2)
		return
	var has_engine := false
	var has_ship := false
	for unit in game.units:
		if unit.side != side or not unit.alive or unit.home_city != index or unit.summon_id >= 0:
			continue
		has_engine = has_engine or unit.kind in RtsUnit.ARTILLERY
		has_ship = has_ship or unit.is_ship()
	if not factory.queue.is_empty():
		_staff(game, factory, idle)
	elif not has_engine:
		for kind in ["thunder_cart", "ballista", "catapult"]:
			if RtsMatch.Arsenal.unlocked(game, side, kind) and _can_reserve(game, arch, game.config.units[kind]):
				if _staff(game, factory, idle):
					RtsMatch.Arsenal.enqueue(game, factory, kind, side)
				break
	if not game.maps[index].layout.get("allows_shipyard", false) or game.research_for(side).level < Plans.shipyard[2]:
		return
	var yard := game.first_building("shipyard", index, side)
	if yard == null:
		if _can_reserve(game, arch, game.config.buildings.shipyard):
			_request_missing(game, arch, state, "shipyard", 2)
		return
	if not yard.queue.is_empty():
		_staff(game, yard, idle)
		return
	if has_ship or not _staff(game, yard, idle):
		return
	if yard.dock_cell == game.navy.NONE:
		if not game.can_pay(index, game.navy.DOCK_COST):
			return
		var shore := game.navy.shore(yard, game.navy.home(index), 32)
		if shore == game.navy.NONE or not game.navy.place(yard, shore, side):
			return
	if game.navy.berth_blocked(yard) or not _can_reserve(game, arch, game.config.units.reed_ship):
		return
	# 456609 chooses between categories 122 and 123 by parity. Respect the
	# owning faction's tower research and fall back to the cheaper reed ship.
	var tower := game.research_for(side).has_tower_ship() and _can_reserve(game, arch, game.config.units.tower_ship)
	game.navy.enqueue(yard, "tower_ship" if tower and game._draw_sample() % 2 == 0 else "reed_ship", side)


func _staff(game: RtsMatch, site: RtsStructure, idle: Array[RtsUnit]) -> bool:
	if site.reserved_jobs.is_empty() and not idle.is_empty():
		var order := RtsOrder.new(RtsOrder.Kind.WORKSHOP, site.map_index, site.position, site)
		if game.command(idle.back(), order, false, site.side):
			idle.pop_back()
	return RtsMatch.Arsenal.staffed(site)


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
	var count := game.worker_count(arch.side, index)
	if requests.has("worker") and arch.queue.is_empty():
		if count >= 20:
			requests.erase("worker")
		elif count >= game.population_limit(arch.side, index):
			var pending := false
			for site in game.structures:
				if site.side == arch.side and site.map_index == index and site.kind == "house" and not site.destroyed and not site.is_complete():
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
	if kind in ["arsenal", "shipyard"] and (game.first_building(kind, index, arch.side) != null \
			or (kind == "shipyard" and not game.maps[index].layout.get("allows_shipyard", false))):
		requests.erase(kind)
		return
	var plan: Array = Plans[kind]
	var prerequisite: String = plan[1]
	if not prerequisite.is_empty() and game.first_building(prerequisite, index, arch.side) == null:
		requests.erase(kind)
		_request_missing(game, arch, state, prerequisite, 10)
		return
	if game.research_for(arch.side).level < plan[2]:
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


func _campaign(game: RtsMatch, index: int, state: Dictionary, scoring: bool, side := -1) -> void:
	if side < 0:
		side = index - 1
	var holds_village := false
	var villages: Array[RtsStructure] = []
	var distances := {}
	for site in game.structures:
		if site.kind != "village" or site.map_index != FIELD:
			continue
		var key := game.maps[FIELD].world_to_cell(site.position)
		if not site.destroyed and site.side == side:
			holds_village = true
		if site.destroyed or not game.hostile(side, site.side):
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
		if unit.side != side or not RtsCombat.can_take_village(unit) or not unit.on_ground() \
				or not unit.magic.pending.is_empty() or unit.magic.controlled() or unit.magic.anchored() or unit.magic.locked():
			continue
		if unit.orders.is_empty():
			if unit.transient_target == null:
				troops.append(unit)
		elif unit.orders[0].kind == RtsOrder.Kind.CAPTURE:
			var slot := villages.find(unit.orders[0].target)
			if slot >= 0:
				assigned[slot] = 1
	# Skirmish policy. A secured foothold frees the field army for a siege.
	# Only commit idle troops that can already see the revealed hazard.
	var dangers := {}
	for troop: RtsUnit in troops.duplicate():
		var map := troop.map_index
		if not dangers.has(map):
			dangers[map] = game.fields.detected_traps(game, map, troop.side)
		for cell in dangers[map]:
			var point := game.maps[map].cell_center(cell)
			if game._flat_distance(troop.position, point) <= troop.sight_radius() and game.command(troop,
					RtsOrder.new(RtsOrder.Kind.ATTACK_TRAP, map, point), false, troop.side):
				troops.erase(troop)
				break
	if game.elapsed >= 2.0 * game.config.opponent_scout_seconds:
		var army: Array[RtsUnit] = []
		var engines: Array[RtsUnit] = []
		for unit in game.units:
			if unit.side != side or unit.kind not in RtsUnit.ARTILLERY or not unit.orders.is_empty() or not unit.on_ground():
				continue
			if unit.map_index == FIELD or game.first_building("office", unit.map_index, side) != null:
				engines.append(unit)
			else:
				_siege(game, unit, unit.map_index)
		for unit in troops.duplicate():
			if unit.map_index in [FIELD, index] or game.first_building("office", unit.map_index, side) != null:
				army.append(unit)
			else:
				if _siege(game, unit, unit.map_index):
					troops.erase(unit)
		if (holds_village or villages.is_empty()) and army.size() >= 3:
			# Siege engines support a field army, but cannot claim a village
			# or count toward the required occupation force.
			army.append_array(engines)
			var target_city := 0
			if not game.hostile(side, 0):
				target_city = -1
				for court in game.structures:
					if court.kind == "office" and court.side > 0 and court.is_complete() and game.hostile(side, court.side):
						target_city = court.map_index
						break
			for unit in army:
				if target_city >= 0 and _siege(game, unit, target_city):
					troops.erase(unit)
	var choice := Rules.target(scores, assigned)
	if choice < 0:
		return
	var target := villages[choice]
	for unit in troops:
		if game.command(unit, RtsOrder.new(RtsOrder.Kind.CAPTURE, FIELD, target.position, target), false, unit.side):
			state.scores.erase(game.maps[FIELD].world_to_cell(target.position))


func _siege(game: RtsMatch, unit: RtsUnit, city: int) -> bool:
	var court: RtsStructure
	for site in game.structures:
		if site.kind == "office" and site.map_index == city and site.side >= 0 and site.is_complete():
			court = site
			break
	var post: Variant = game.get("_gate_posts").get(city)
	if court == null or post == null or not game.hostile(unit.side, court.side):
		return false
	if unit.map_index != city:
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
