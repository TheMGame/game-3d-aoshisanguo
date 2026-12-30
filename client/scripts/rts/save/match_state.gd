extends RefCounted
## Save references as dense, file-local IDs. Register map objects, buildings,
## then units in the same order on both sides, before resolving any pointers.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Maps := preload("res://scripts/rts/map/skirmish_maps.gd")
const Temple := preload("res://scripts/rts/economy/temple.gd")
const World := preload("res://scripts/rts/save/world_state.gd")
const Units := preload("res://scripts/rts/save/unit_state.gd")
const Rivals := preload("res://scripts/rts/save/rival_factions.gd")
const INITIAL := ["skirmish", "player_name", "team_color", "city_level", "resource_level", "fixture_rng_state",
		"fixed_mine_reserves", "occlusion_reveal_enabled", "auto_economy", "speed"]
const RUNNING := ["elapsed", "treasury", "residents", "morale", "public_order", "tax_rate", "random_state",
		"first_expedition", "_growth_time", "_tax_time", "_scout_time"]
const RESEARCH := ["level", "revision", "_counts", "_completed", "_modifiers"]

var _objects: Array[Node3D] = []
var _ids: Dictionary[Node3D, int] = {}
var _bad_ref := false


func _register(node: Node3D) -> void:
	_ids[node] = _objects.size()
	_objects.append(node)


func _id(node: Node3D) -> int:
	return _ids.get(node, -1) if is_instance_valid(node) else -1


func _resolve(id: int) -> Node3D:
	if id == -1:
		return null
	if id < 0 or id >= _objects.size():
		_bad_ref = true
		return null
	return _objects[id]


func _register_map(game: Opening) -> void:
	for i in game.maps.size():
		for resource in game.maps[i].wood_sources.get_children():
			_register(resource)
		var gate := game.city_gate(i)
		if gate != null:
			_register(gate)


func opening_settings(game: Opening) -> Dictionary:
	var initial := {}
	for key in INITIAL:
		initial[key] = game.get(key)
	return {"initial": initial, "seed": game._opening_random.seed, "clock": game.clock.profile}


func capture(ui: Control) -> Dictionary:
	var game := ui.get_node("Match") as Opening
	_register_map(game)
	for item in game.structures:
		_register(item)
	for unit in game.units:
		_register(unit)
	for item in game.structures:
		if game._visits.has(item):
			_register(game._visits[item])
	var data := {"running": {}, "fraction": game.clock._fraction, "active": game.active_map,
			"inn_pool": game.inns.pool.duplicate(), "opponents": game.opponents.cities.duplicate(true),
			"build_phase": game.economy._build_phase, "field_rng": game.economy._field_rng.state,
			"scouts": game.combat.scouts_dispatched, "alert_period": game.combat.alert_period,
			"arrows": [], "research": {}, "regions": [],
			"statues": game.statues.save(_id), "wall_layout": 2, "gates": {}, "structures": [], "units": [], "interface": _capture_interface(ui)}
	data.prices = game.exchange.prices.duplicate()
	data.rival_factions = Rivals.capture(game, _id)
	data.diplomacy = game.diplomacy.capture()
	data.ice = game.ice.capture()
	data.fields = game.fields.capture(game)
	data.summons = game.summons.capture(game)
	data.pack_horses = Opening.PackHorses.capture(game)
	var temple := game.temples
	data.temple = {"fortune": temple.fortune, "fallen": temple.fallen.duplicate(),
			"revival_progress": temple.revival_progress.duplicate(),
			"revival_ranks": temple.revival_ranks.duplicate(true),
			"bonuses": temple.bonuses.duplicate(true), "disasters": temple.disasters.duplicate(true),
			"relief": temple.relief.duplicate(true),
			"officer": _id(temple.officer) if temple.has_officer() else -1}
	data.merge(opening_settings(game))
	for key in RUNNING:
		data.running[key] = game.get(key)
	for i in game.maps.size():
		data.regions.append(World.capture_region(game.maps[i], game.stocks[i]))
		if game._gate_posts.has(i):
			data.gates[i] = World.capture_gate(game._gate_posts[i], _id)
	for item in game.structures:
		var row := World.capture_building(item, _id)
		if game._visits.has(item):
			row.visit = game._visits[item].capture()
		if item.kind == "shipyard":
			row.dock = item.dock_cell
		if item.kind == "temple" and not item.destroyed:
			row.incense = item.incense
			if temple.jobs.has(item):
				var task := temple.jobs[item]
				row.rite = [task.index, task.person, task.elapsed]
		data.structures.append(row)
	for unit in game.units:
		data.units.append(Units.capture(unit, _id))
	if game.research != null:
		var research := game.research
		for key in RESEARCH:
			data.research[key] = research.get(key)
		data.research.officer = _id(research.officer)
		data.research.security = _id(game.appointed(RtsMatch.Office.SECURITY))
		data.research.administration = _id(game.appointed(RtsMatch.Office.ADMINISTRATION))
		data.research.jobs = []
		for site in research._jobs:
			data.research.jobs.append([_id(site), research._jobs[site].duplicate()])
	for arrow in game.combat._arrows:
		var flight := arrow.duplicate()
		flight.target = _id(arrow.target)
		if arrow.has("shooter"):
			flight.shooter = _id(arrow.shooter)
		if arrow.has("guard"):
			flight.guard = _id(arrow.guard)
		data.arrows.append(flight)
	return data


func _capture_interface(ui: Control) -> Dictionary:
	var groups := {}
	for key in ui.groups:
		groups[key] = ui.groups[key].map(_id)
	var plot := -1
	if ui.selected_building != null and not ui.selected_plot.is_empty():
		plot = ui.selected_building.plots.find(ui.selected_plot)
	return {"groups": groups, "units": ui.selected_units.map(_id), "building": _id(ui.selected_building),
			"city_slots": ui.worker_hud.city_selector.slots.duplicate(), "city_preview": ui._city_minimap.map_index,
			"resource": _id(ui.selected_resource), "city": ui.selected_city, "gate": ui.prop_id == ui.GATE_ID,
			"members": ui.gate_members.map(_id), "plot": plot, "departing": _id(ui.departing),
			"commander": ui.worker_hud.commander.visible}


static func valid(data: Dictionary) -> bool:
	for key in ["initial", "running", "gates", "interface", "research"]:
		if not data.get(key) is Dictionary:
			return false
	for key in ["regions", "structures", "units", "arrows"]:
		if not data.get(key) is Array:
			return false
	if not RtsMatch.Summons.valid(data.get("summons", []), data.units):
		return false
	for arrow in data.arrows:
		if not arrow is Dictionary or not arrow.get("target") is int:
			return false
		if not arrow.get("bewitched", false) is bool:
			return false
		if arrow.has("trap_stamp") and (not arrow.trap_stamp is int or arrow.target != -1 \
				or not arrow.get("map") is int or arrow.map < 0 or arrow.map >= data.regions.size() \
				or not arrow.get("aim") is Vector3 or not arrow.aim.is_finite()):
			return false
		if arrow.has("shooter") and (not arrow.shooter is int or arrow.shooter < -1):
			return false
	var start: Dictionary = data.initial
	if not start.has_all(INITIAL) or not data.running.has_all(RUNNING) or not start.skirmish is Dictionary:
		return false
	if not data.has_all(["seed", "clock", "fraction", "active", "build_phase", "field_rng", "scouts"]):
		return false
	if not data.get("alert_period", -1) is int or data.get("alert_period", -1) < -1 \
			or not data.running.elapsed is float or not is_finite(data.running.elapsed):
		return false
	if not start.city_level in [0, 1, 2] or not start.resource_level in [0, 1, 2] or data.clock not in [0, 1, 2, 3]:
		return false
	if data.has("diplomacy") and not RtsMatch.Diplomacy.valid(data.diplomacy, start.skirmish, data.running.elapsed, Opening.STEP_SECONDS):
		return false
	var count: int = data.regions.size()
	if count < 3 or count > 9 or data.active < 0 or data.active >= count:
		return false
	if start.skirmish.is_empty():
		if count != 5 or not data.research.is_empty():
			return false
	else:
		var settings: Dictionary = start.skirmish
		if not settings.has_all(["map", "cities", "ai", "tech", "statues", "fog", "color", "portrait", "difficulty", "diplomacy", "disasters"]):
			return false
		var missions := Maps.missions()
		if not settings.map is int or settings.map < 0 or settings.map >= missions.size():
			return false
		var mission: Dictionary = missions[settings.map]
		var order := Maps.city_slots(settings, mission.cities.size())
		if order.size() != count - 1 or not settings.ai is int or settings.ai < 0 or settings.ai >= settings.cities:
			return false
		for i in count:
			var source: String = mission.field if i == 1 else mission.cities[order[0 if i == 0 else i - 1]].scene
			if not data.regions[i] is Dictionary or data.regions[i].get("id") != source:
				return false
		if settings.difficulty not in [0, 1, 2]:
			return false
		if settings.color < 0 or settings.color >= Maps.COLORS.size() or settings.tech not in [0, 1, 2]:
			return false
		if not data.research.has_all(RESEARCH) or not data.research.has_all(["jobs", "officer"]):
			return false
	if data.has("opponents") and not Opening.Opponents.valid(data.opponents, start.skirmish.get("ai", 0), count):
		return false
	if data.has("rival_factions") and not Rivals.valid(data.rival_factions, start.skirmish):
		return false
	for region in data.regions:
		if not region is Dictionary or not region.has_all(["id", "camera", "zoom", "stock", "fog", "resources"]):
			return false
		if not region.camera is Vector3 or not region.camera.is_finite() or not region.stock is Dictionary:
			return false
		if not region.fog is PackedByteArray or not region.resources is PackedInt32Array:
			return false
	for index in data.gates:
		var gate: Dictionary = data.gates[index]
		if not gate.has_all(World.GATE_FIELDS) or not gate.has_all(["garrison", "entry_ticks"]) or gate.garrison.size() > Opening.GatePost.CAPACITY:
			return false
	# Older version-1 slots have no inn state. They resume with the opening pool.
	var pool: Variant = data.get("inn_pool", {})
	if not pool is Dictionary:
		return false
	for id in pool:
		if not id is int or not pool[id] is int or pool[id] < 0 or pool[id] > Opening.InnRecruitment.RETURN_DELAY:
			return false
	if not data.get("avoided_until", 0) is int or data.get("avoided_until", 0) < 0:
		return false
	if data.has("prices") and not Opening.Market.valid_prices(data.prices):
		return false
	if data.has("temple") and not _valid_temple(data.temple, pool, count):
		return false
	var reviving := {}
	var listed := {}
	var trainees := {}
	var city_owners := {}
	var active_sites := []
	for row in data.structures:
		if not row is Dictionary or not row.has_all(World.BUILDING_FIELDS):
			return false
		if not row.has_all(["kind", "position", "map_index", "queue", "jobs", "plots", "target", "destroyed"]):
			return false
		if row.map_index < 0 or row.map_index >= count or not row.position is Vector3 or not row.position.is_finite():
			return false
		if row.kind == "office":
			if not row.destroyed and row.progress == 1.0:
				city_owners[row.map_index] = row.side
			if not row.get("merchant_block_until", 0) is int or row.get("merchant_block_until", 0) < 0:
				return false
			for key in ["local_order", "local_morale"]:
				if row.has(key) and (not row[key] is int or row[key] < 0 or row[key] > 100):
					return false
		if (row.kind in Opening.TRAINING or row.kind == "elite_barracks") and not World.valid_barracks(row, trainees):
			return false
		if row.has("visit"):
			if row.kind != "market" or row.destroyed or row.progress != 1.0 or not row.side is int \
					or row.side < 0 or row.side > start.skirmish.get("ai", 0) or not Opening.MerchantVisit.valid(row.visit):
				return false
			if row.side > 0 and (row.visit.buy != Opening.Market.EMPTY or row.visit.sell != Opening.Market.EMPTY):
				return false
		if row.kind == "shipyard":
			if not row.get("dock", Vector2i(-1,-1)) is Vector2i or not row.queue is Array or not row.jobs is Array \
					or row.queue.size() > 10 or row.jobs.size() > 5:
				return false
			if not row.queue.is_empty() and (row.destroyed or row.progress != 1.0 or not row.side is int \
					or row.side < 0 or row.side > start.skirmish.get("ai", 0) or row.get("dock", Vector2i(-1,-1)) == Vector2i(-1,-1)):
				return false
			for j in row.queue.size():
				var job: Variant = row.queue[j]
				if not job is Dictionary or job.size() != 3 or job.get("kind") not in ["reed_ship", "tower_ship"] \
						or not job.get("paid") is bool or not job.get("work") is int or job.work < 0 or job.work > 10000 \
						or (j > 0 and job.paid) or (not job.paid and job.work > 0):
					return false
		if row.kind == "stable":
			if not row.queue is Array or not row.jobs is Array or row.queue.size() > 10 or row.jobs.size() > 5:
				return false
			for j in row.queue.size():
				var job: Variant = row.queue[j]
				if not job is Dictionary or job.size() != 3 or not job.get("war") is bool or not job.get("paid") is bool \
						or not job.get("work") is int or job.work < 0 or job.work > RtsMatch.Stable.WORK \
						or (j > 0 and job.paid) or (not job.paid and job.work > 0):
					return false
		if row.kind == "arsenal" and not World.valid_arsenal(row, start.skirmish.get("ai", 0)):
			return false
		if row.has("visit") or (row.kind in ["arsenal", "shipyard"] and not row.queue.is_empty()):
			active_sites.append(row)
		if row.kind == "temple" and not row.destroyed:
			var incense: Variant = row.get("incense", 90)
			if not incense is int or incense < 0 or incense > 100:
				return false
		if row.has("rite"):
			var task: Variant = row.rite
			if row.kind != "temple" or row.destroyed or row.progress < 1 or not row.has("incense") \
					or not row.side is int or row.side < 0 or row.side > start.skirmish.get("ai", 0) \
					or not task is Array or task.size() != 3 or not task.all(func(n): return n is int):
				return false
			var index: int = task[0]
			if index < 0 or index > Temple.REVIVE or task[2] < 0:
				return false
			if index == Temple.REVIVE:
				if row.side != 0 or row.incense > 50 or task[2] > 2000 or task[1] < 0 or pool.has(task[1]) or reviving.has(task[1]):
					return false
				reviving[task[1]] = true
			elif task[1] != -1 or task[2] > Temple.RITES[index][2] or row.incense + Temple.RITES[index][6] > 100:
				return false
		if row.kind == "inn" and not row.destroyed:
			if not data.has("inn_pool") and not row.has("inn_guests") and not row.has("inn_hired"):
				continue
			if not data.has("inn_pool") or not row.get("inn_hired") is bool or not row.get("inn_guests") is Array \
					or row.inn_guests.size() > Opening.InnRecruitment.CAPACITY:
				return false
			if row.progress < 1.0 and (row.inn_hired or not row.inn_guests.is_empty()):
				return false
			for id in row.inn_guests:
				if not id is int or pool.get(id, -1) != 0 or listed.has(id):
					return false
				listed[id] = true
	if data.has("temple"):
		var progress: Variant = data.temple.get("revival_progress", {})
		if not progress is Dictionary:
			return false
		for id in progress:
			if not id is int or (not data.temple.fallen.has(id) and not reviving.has(id)) or not progress[id] is Vector2i:
				return false
			var pair: Vector2i = progress[id]
			if not RtsUnit.Progress.valid(true, pair.x, pair.y):
				return false
		var ranks: Variant = data.temple.get("revival_ranks", {})
		if not ranks is Dictionary:
			return false
		for id in ranks:
			if not progress.has(id) or not RtsUnit.SkillState.valid({"mana": 0, "ranks": ranks[id], "active": []}, true, progress[id].x):
				return false
	for site in active_sites:
		if city_owners.get(site.map_index, -1) != site.side or (site.side > 0 and site.map_index < 2):
			return false
	var titles := {}
	for row in data.units:
		if not row is Dictionary or not Units.valid(row, count) or row.get("fallen_at", 0.0) > data.running.elapsed:
			return false
		if row.get("magic", {}).has("pending"):
			var cast: Dictionary = row.magic.pending
			if cast.target >= data.units.size() or cast.map != row.map_index:
				return false
		for status in ["plague_city", "riot_city"]:
			var event := 3 if status == "plague_city" else 4
			if row.has(status) and not data.get("temple", {}).get("disasters", {}).get(row[status], {}).has(event):
				return false
		if row.kind == "general" and row.alive and (pool.has(row.get("person_id")) or reviving.has(row.get("person_id"))):
			return false
		if row.alive and row.get("military_title", -1) >= 0:
			var slot := Vector2i(row.side, row.military_title)
			if titles.has(slot):
				return false
			titles[slot] = true
	if not Opening.PackHorses.valid(data.get("pack_horses", []), data.units):
		return false
	return data.interface.has_all(["groups", "units", "building", "resource", "city", "gate", "members", "plot", "departing", "commander"])


static func _valid_temple(state: Variant, pool: Dictionary, count: int) -> bool:
	if not state is Dictionary or not state.get("fortune") is int or state.fortune < 0 or state.fortune > 100 \
			or not state.get("officer") is int or not state.get("fallen") is Dictionary:
		return false
	for id in state.fallen:
		if pool.get(id, 0) <= 0:
			return false
	for key in ["bonuses", "disasters"]:
		if not state.get(key) is Dictionary:
			return false
		for city in state[key]:
			if not city is int or city < 0 or city >= count or not state[key][city] is Dictionary:
				return false
			for index in state[key][city]:
				var value: Variant = state[key][city][index]
				if not index is int or not value is int or value < 0:
					return false
				if key == "bonuses" and (index not in [7, 8] or value > 60):
					return false
				if key == "disasters" and (index < 0 or index > 7):
					return false
	var aid: Variant = state.get("relief", {})
	if not aid is Dictionary:
		return false
	for city in aid:
		if not city is int or city < 0 or city >= count or not aid[city] is Dictionary:
			return false
		for index in aid[city]:
			var row: Variant = aid[city][index]
			if not index is int or not state.disasters.get(city, {}).has(index) or not row is Array or row.size() != 3:
				return false
			for value in row:
				if not value is int or value < 0 or value > 2147483647:
					return false
			if row[2] > 100:
				return false
	return true


func prepare(game: Opening, data: Dictionary) -> void:
	for key in INITIAL:
		game.set(key, data.initial[key])
	game.opening_seed = data.seed
	game.clock.profile = data.clock


func restore(ui: Control, data: Dictionary) -> bool:
	var game := ui.get_node("Match") as Opening
	if game.maps.size() != data.regions.size() or game.config.setup.size() > data.structures.size():
		return false
	if not game.ice.valid(game, data.get("ice", [])):
		return false
	if not game.fields.valid(game, data.get("fields", []), data.units.size()):
		return false
	if not RtsMatch.Summons.valid(data.get("summons", []), data.units):
		return false
	if not Opening.PackHorses.valid(data.get("pack_horses", []), data.units):
		return false
	for row in data.units:
		if row.get("magic", {}).has("pending") and not game.maps[row.map_index].playable_cells.has_point(row.magic.pending.cell):
			return false
	ui._choose([] as Array[RtsUnit], false)
	game.fields.clear(game)
	# An in-place restore replaces the whole salvo. Old projectiles and
	# garrison references must not outlive the units they belong to.
	game.combat._arrows.clear()
	game.temples.jobs.clear()
	for effect in game._effects:
		if is_instance_valid(effect.node):
			effect.node.queue_free()
	game._effects.clear()
	for post in game._gate_posts.values():
		post.gate.garrison.clear()
		post.guard.reset()
	for unit in game.units:
		# Detach immediately but keep model materials alive while the renderer
		# releases the previous frame's instances.
		unit.get_parent().remove_child(unit)
		unit.queue_free()
	game.units.clear()
	# On an in-place reload even a hands-off player can have active AI sites.
	# Remove their footprints without firing destruction events or refunds.
	if game.research != null:
		game.research._jobs.clear()
		game.opponents.setup_factions(game, game.skirmish)
		if not Rivals.restore_tech(game, data.get("rival_factions", {})):
			return false
	while game.structures.size() > game.config.setup.size():
		var old_site: RtsStructure = game.structures.pop_back()
		if not old_site.destroyed:
			game._release_structure_space(old_site)
		old_site.free()
	for item in game.structures:
		item.queue.clear()
		item.reserved_jobs.clear()
	for key in RUNNING:
		game.set(key, data.running[key])
	game.diplomacy.restore(data.get("diplomacy", {}))
	game.ice.restore(game, data.get("ice", []))
	if data.has("inn_pool"):
		if not game.config.generals.has_all(data.inn_pool.keys()):
			return false
		game.inns.pool.assign(data.inn_pool)
	game.economy._build_phase = data.build_phase
	game.economy._field_rng.state = data.field_rng
	game.combat.scouts_dispatched = data.scouts
	game.combat.alert_period = data.get("alert_period", -1)
	game.clock._fraction = data.fraction
	var research := game.research
	if research != null:
		for key in RESEARCH:
			research.set(key, data.research[key])
	_register_map(game)
	for i in game.maps.size():
		if not World.restore_region(game, game.maps[i], game.stocks[i], data.regions[i]):
			return false
	if not game.skirmish.is_empty():
		game.opponents.setup(game, false)
		if data.has("opponents"):
			game.opponents.cities = data.opponents.duplicate(true)
	for i in data.structures.size():
		var item := World.spawn_building(game, i, data.structures[i])
		if item == null:
			return false
		if item.side > 0 and not item.destroyed and game.research_for(item.side) != null:
			game._refresh_building_stats(item)
			item.health = data.structures[i].health
			# Older slots tracked computer capitals in the AI decision record.
			if not data.has("rival_factions") and item.kind == "office" and item.map_index == item.side + 1:
				var legacy: Dictionary = game.opponents.cities[item.map_index]
				item.villagers = legacy.residents
				item.local_morale = legacy.morale
				item.tax_rate = int(game.config.get("starting_tax", 10))
		_register(item)
	for state: Dictionary in data.units:
		var unit := Units.spawn(game, state)
		if unit == null:
			return false
		_register(unit)
	# Legacy saves omit computer visitors. Register only IDs actually written,
	# so a newly eligible market cannot shift later targets in orders or arrows.
	for i in data.structures.size():
		if data.structures[i].has("visit"):
			var market := game.structures[i]
			if not game._visits.has(market):
				return false
			_register(game._visits[market])
	# Rebuild reservations directly, without charging supplies, paying a
	# second recruitment fee, issuing new orders or advancing game time.
	for i in data.structures.size():
		if not World.restore_building(game, game.structures[i], data.structures[i], _resolve):
			return false
		var site := game.structures[i]
		if data.structures[i].has("visit"):
			game._visits[site].restore(data.structures[i].visit)
		if site.side > 0 and site.kind in ["arsenal", "shipyard"]:
			for job in site.queue:
				if site.kind == "arsenal" and not RtsMatch.Arsenal.unlocked(game, site.side, job.kind):
					return false
				if job.kind == "tower_ship" and not game.research_for(site.side).has_tower_ship():
					return false
		if site.kind == "shipyard":
			var dock: Vector2i = data.structures[i].get("dock", game.navy.NONE)
			if dock != game.navy.NONE and (not site.is_complete() or game.navy.shore(site, dock, 0) != dock):
				return false
			game.navy.set_dock(site, dock)
	game.exchange = Opening.Market.new()
	if data.get("avoided_until", 0) > 0:
		# Legacy saves stored one embargo for all player cities.
		for court in game.structures:
			if court.kind == "office" and court.side == 0:
				court.merchant_block_until = data.avoided_until
	if data.has("prices"):
		game.exchange.prices = data.prices.duplicate()
	var temple := game.temples
	var state: Dictionary = data.get("temple", {})
	temple.fortune = state.get("fortune", Temple.LEGACY_FORTUNE)
	temple.fallen = state.get("fallen", {}).duplicate()
	temple.revival_progress.assign(state.get("revival_progress", {}))
	temple.revival_ranks.assign(state.get("revival_ranks", {}).duplicate(true))
	for id in temple.revival_ranks:
		if not game.config.generals.has(id):
			return false
		var skills := RtsUnit.Skills.unlocked(id, game.config.generals[id].model_id, temple.revival_progress[id].x)
		for skill in temple.revival_ranks[id]:
			if skill not in skills:
				return false
	temple.bonuses = state.get("bonuses", {}).duplicate(true)
	temple.disasters = state.get("disasters", {}).duplicate(true)
	temple.relief = state.get("relief", {}).duplicate(true)
	temple.officer = _resolve(state.get("officer", -1)) as RtsUnit
	if state.get("officer", -1) != -1 and not temple.has_officer():
		return false
	for i in data.structures.size():
		var row: Dictionary = data.structures[i]
		if row.kind != "temple" or row.destroyed:
			continue
		var site := game.structures[i]
		site.incense = row.get("incense", 90)
		if row.has("rite"):
			var index: int = row.rite[0]
			var id: int = row.rite[1]
			var revive := index == Temple.REVIVE
			if revive and not game.config.generals.has(id):
				return false
			temple.jobs[site] = {"index": index, "person": id, "elapsed": row.rite[2],
					"ticks": 2000 if revive else Temple.RITES[index][2],
					"paid": {"gold": temple.revive_price(id)} if revive else Temple.cost(index)}
			site.set_temple_stage(Temple.stage(temple.jobs[site]))
	if game._gate_posts.size() != data.gates.size():
		return false
	for i in data.gates:
		if not game._gate_posts.has(i) or not World.restore_gate(game._gate_posts[i], data.gates[i], _resolve):
			return false
		game._gate_posts[i].battlements.refresh_banners()
	if not game.summons.restore(game, data.get("summons", [])):
		return false
	var mounted := {}
	for i in data.units.size():
		if data.units[i].has("mount"):
			var horse := _resolve(data.units[i].mount) as RtsUnit
			if horse == null or horse.kind != "horse" or horse.alive or horse.visible or horse.health <= 0 \
					or horse.side != game.units[i].side or mounted.has(horse):
				return false
			mounted[horse] = true
			game.units[i].set_mount(horse)
		Units.restore(game, game.units[i], data.units[i], _resolve)
		if game.units[i].alive and game.units[i].magic.effects.has(21):
			game.units[i].set_mirrors(true)
	Opening.PackHorses.restore(game, data.get("pack_horses", []))
	for i in data.units.size():
		var ship := game.units[i]
		if not ship.is_ship() and ship.kind not in ["kite_cart", "supply_cart"]:
			continue
		var seats: int = ship.data.berths if ship.is_ship() else (2 if ship.kind == "kite_cart" else RtsMatch.Siege.CAMP_SEATS)
		if ship.is_ship() and not game.navy.water(game.maps[1].world_to_cell(ship.position)):
			return false
		if ship.kind == "supply_cart" and not ship.deployed and not data.units[i].passengers.is_empty():
			return false
		if ship.kind == "kite_cart" and ship.flight > 0 and data.units[i].passengers.is_empty():
			return false
		if data.units[i].passengers.size() > seats:
			return false
		for ref in data.units[i].passengers:
			var passenger := _resolve(ref) as RtsUnit
			if passenger == null or passenger.is_ship() or not passenger.alive or not ship.alive or passenger.aboard != null \
					or not passenger.indoors or passenger.side != ship.side or passenger.map_index != ship.map_index or passenger.visible:
				return false
			var camp_general := ship.kind == "supply_cart" and passenger.kind == "general"
			if passenger.summon_id >= 0 or (not ship.is_ship() and (passenger.mount != null \
					or (passenger.kind not in RtsUnit.SOLDIERS and not camp_general))):
				return false
			passenger.aboard = ship
			ship.passengers.append(passenger)
	if not data.has("wall_layout"):
		for unit in game.units:
			if unit.alive and game._gate_posts.has(unit.map_index):
				game._gate_posts[unit.map_index].battlements.restore_legacy(unit)
	if research != null:
		research.officer = _resolve(data.research.officer) as RtsUnit
		for role in [RtsMatch.Office.SECURITY, RtsMatch.Office.ADMINISTRATION]:
			var key := "security" if role == RtsMatch.Office.SECURITY else "administration"
			var ref: Variant = data.research.get(key, -1)
			if not ref is int:
				return false
			game.set(key + "_officer", _resolve(ref) as RtsUnit)
			if ref != -1 and game.appointed(role) == null:
				return false
		research.revision = data.research.revision
		for entry in data.research.jobs:
			var site := _resolve(entry[0]) as RtsStructure
			if site == null or site.kind != "academy" or site.side != 0:
				return false
			research._set_job(site, entry[1])
	if not Rivals.restore_links(game, data.get("rival_factions", {}), _resolve):
		return false
	if not game.fields.restore(game, data.get("fields", [])):
		return false
	for arrow: Dictionary in data.arrows:
		var flight := arrow.duplicate()
		flight.target = _resolve(arrow.target)
		if arrow.has("shooter"):
			if not arrow.shooter is int:
				return false
			flight.shooter = _resolve(arrow.shooter) as RtsUnit
			if arrow.shooter != -1 and flight.shooter == null:
				return false
		if arrow.has("guard"):
			if not arrow.guard is int:
				return false
			flight.guard = _resolve(arrow.guard) as RtsUnit
		if flight.target != null or flight.has("trap_stamp"):
			game.combat._arrows.append(flight)
	if not data.get("statues", {}) is Dictionary or not game.statues.restore(data.get("statues", {}), _resolve):
		return false
	if _bad_ref:
		return false
	_recover_blocked_units(game)
	game._update_exploration()
	ui._switch(data.active)
	game.combat.restore_projectile_visuals()
	_restore_interface(ui, data.interface)
	return not _bad_ref


# Older foundations can have different shapes. Restore all links first so
# workers already following an approved construction exit keep that route.
func _recover_blocked_units(game: Opening) -> void:
	for unit in game.units:
		if not unit.on_ground() or unit.clearing_site != null:
			continue
		var region := game.maps[unit.map_index]
		var start := region.world_to_cell(unit.position)
		if region.is_open(start) or not game.structures.any(func(b: RtsStructure):
				return b.map_index == unit.map_index and not b.destroyed and b.covers(Rect2i(start, Vector2i.ONE))):
			continue
		var post := game._gate_posts.get(unit.map_index) as Opening.GatePost
		var outside := post != null and post.wall.is_exterior(unit.position)
		var eligible := func(cell: Vector2i) -> bool:
			if not region.is_open(cell):
				return false
			var point := region.cell_center(cell)
			if post != null and (post.wall.is_exterior(point) != outside or region.route(
					post.approach if outside else post.inside, cell).is_empty()):
				return false
			for other in game.units:
				if other != unit and other.map_index == unit.map_index and other.on_ground() \
						and game._flat_distance(point, other.position) < unit.collision_radius() + other.collision_radius():
					return false
			return true
		var cell := Opening.RecruitSearch.find_cell(region.playable_cells.size, start, eligible)
		if cell != Opening.RecruitSearch.MISSING:
			unit.position = region.cell_center(cell)
			unit._route.clear()
			unit._goal = Opening.RecruitSearch.MISSING
			unit._index = 0


func _restore_interface(ui: Control, state: Dictionary) -> void:
	for key in state.groups:
		var group: Array[RtsUnit] = []
		for id in state.groups[key]:
			var unit := _resolve(id) as RtsUnit
			if unit != null:
				group.append(unit)
		ui.groups[key] = group
	var selection: Array[RtsUnit] = []
	for id in state.units:
		var unit := _resolve(id) as RtsUnit
		if ui._selectable(unit):
			selection.append(unit)
	ui._choose(selection, false)
	ui.selected_building = _resolve(state.building) as RtsStructure
	ui.selected_resource = _resolve(state.resource) as WoodSource
	ui.worker_hud.city_selector.restore_slots(ui.source, state.get("city_slots", []))
	ui.selected_city = state.city
	var preview: Variant = state.get("city_preview", state.city)
	if preview is int and preview != RtsMatch.CityConnections.FIELD and ui.source.can_select_map(preview):
		ui._preview_city(preview)
	if state.gate:
		ui.prop_id = ui.GATE_ID
		for id in state.members:
			var unit := _resolve(id) as RtsUnit
			if unit != null:
				ui.gate_members.append(unit)
	if ui.selected_building != null and state.plot >= 0 and state.plot < ui.selected_building.plots.size():
		ui.selected_plot = ui.selected_building.plots[state.plot]
	ui.departing = _resolve(state.departing) as RtsUnit
	if state.commander and not ui.source.skirmish.is_empty():
		ui.worker_hud.show_commander(ui.source.player_name, ui.source.skirmish.portrait, ui.source.team_color)
	ui._state_key = ""
	ui._refresh_text()
