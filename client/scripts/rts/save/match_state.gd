extends RefCounted
## Save references as dense, file-local IDs. Register map objects, buildings,
## then units in the same order on both sides, before resolving any pointers.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Maps := preload("res://scripts/rts/map/skirmish_maps.gd")
const World := preload("res://scripts/rts/save/world_state.gd")
const Units := preload("res://scripts/rts/save/unit_state.gd")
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


func capture(ui: Control) -> Dictionary:
	var game := ui.get_node("Match") as Opening
	_register_map(game)
	for item in game.structures:
		_register(item)
	for unit in game.units:
		_register(unit)
	var data := {"initial": {}, "running": {}, "seed": game._opening_random.seed,
			"clock": game.clock.profile, "fraction": game.clock._fraction, "active": game.active_map,
			"inn_pool": game.inns.pool.duplicate(),
			"build_phase": game.economy._build_phase, "field_rng": game.economy._field_rng.state,
			"scouts": game.combat.scouts_dispatched, "alert_period": game.combat.alert_period,
			"arrows": [], "research": {}, "regions": [],
			"wall_layout": 2, "gates": {}, "structures": [], "units": [], "interface": _capture_interface(ui)}
	for key in INITIAL:
		data.initial[key] = game.get(key)
	for key in RUNNING:
		data.running[key] = game.get(key)
	for i in game.maps.size():
		data.regions.append(World.capture_region(game.maps[i], game.stocks[i]))
		if game._gate_posts.has(i):
			data.gates[i] = World.capture_gate(game._gate_posts[i], _id)
	for item in game.structures:
		data.structures.append(World.capture_building(item, _id))
	for unit in game.units:
		data.units.append(Units.capture(unit, _id))
	if game.research != null:
		var research := game.research
		for key in RESEARCH:
			data.research[key] = research.get(key)
		data.research.officer = _id(research.officer)
		data.research.jobs = []
		for site in research._jobs:
			data.research.jobs.append([_id(site), research._jobs[site].duplicate()])
	for arrow in game.combat._arrows:
		var flight := arrow.duplicate()
		flight.target = _id(arrow.target)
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
		if not settings.map is int or settings.map < 0 or settings.map >= Maps.missions().size():
			return false
		if settings.cities != count - 1 or settings.cities > (4 if settings.map < 12 else 8) or settings.ai < 0 or settings.ai >= settings.cities:
			return false
		if settings.color < 0 or settings.color >= Maps.COLORS.size() or settings.tech not in [0, 1, 2]:
			return false
		if not data.research.has_all(RESEARCH) or not data.research.has_all(["jobs", "officer"]):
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
	var listed := {}
	var trainees := {}
	for row in data.structures:
		if not row is Dictionary or not row.has_all(World.BUILDING_FIELDS):
			return false
		if not row.has_all(["kind", "position", "map_index", "queue", "jobs", "plots", "target", "destroyed"]):
			return false
		if row.map_index < 0 or row.map_index >= count or not row.position is Vector3 or not row.position.is_finite():
			return false
		if (row.kind in Opening.TRAINING or row.kind == "elite_barracks") and not World.valid_barracks(row, trainees):
			return false
		if row.kind == "arsenal" and not World.valid_arsenal(row):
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
	for row in data.units:
		if not row is Dictionary or not Units.valid(row, count) or row.get("fallen_at", 0.0) > data.running.elapsed:
			return false
		if row.kind == "general" and row.alive and pool.has(row.get("person_id")):
			return false
	return data.interface.has_all(["groups", "units", "building", "resource", "city", "gate", "members", "plot", "departing", "commander"])


func prepare(game: Opening, data: Dictionary) -> void:
	for key in INITIAL:
		game.set(key, data.initial[key])
	game.opening_seed = data.seed
	game.clock.profile = data.clock


func restore(ui: Control, data: Dictionary) -> bool:
	var game := ui.get_node("Match") as Opening
	if game.maps.size() != data.regions.size() or game.config.setup.size() > data.structures.size():
		return false
	ui._choose([] as Array[RtsUnit], false)
	# An in-place restore replaces the whole salvo. Old projectiles and
	# garrison references must not outlive the units they belong to.
	game.combat._arrows.clear()
	for effect in game._effects:
		if is_instance_valid(effect.node):
			effect.node.queue_free()
	game._effects.clear()
	for post in game._gate_posts.values():
		post.gate.garrison.clear()
		post.guard.reset()
	for unit in game.units:
		unit.free()
	game.units.clear()
	for key in RUNNING:
		game.set(key, data.running[key])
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
	for i in data.structures.size():
		var item := World.spawn_building(game, i, data.structures[i])
		if item == null:
			return false
		_register(item)
	for state: Dictionary in data.units:
		var unit := Units.spawn(game, state)
		if unit == null:
			return false
		_register(unit)
	# Rebuild reservations directly, without charging supplies, paying a
	# second recruitment fee, issuing new orders or advancing game time.
	for i in data.structures.size():
		if not World.restore_building(game, game.structures[i], data.structures[i], _resolve):
			return false
	if game._gate_posts.size() != data.gates.size():
		return false
	for i in data.gates:
		if not game._gate_posts.has(i) or not World.restore_gate(game._gate_posts[i], data.gates[i], _resolve):
			return false
	for i in data.units.size():
		Units.restore(game, game.units[i], data.units[i], _resolve)
	if not data.has("wall_layout"):
		for unit in game.units:
			if unit.alive and game._gate_posts.has(unit.map_index):
				game._gate_posts[unit.map_index].battlements.restore_legacy(unit)
	if research != null:
		research.officer = _resolve(data.research.officer) as RtsUnit
		research.revision = data.research.revision
		for entry in data.research.jobs:
			var site := _resolve(entry[0]) as RtsStructure
			if site == null or site.kind != "academy":
				return false
			research._set_job(site, entry[1])
	for arrow: Dictionary in data.arrows:
		var flight := arrow.duplicate()
		flight.target = _resolve(arrow.target)
		if arrow.has("guard"):
			if not arrow.guard is int:
				return false
			flight.guard = _resolve(arrow.guard) as RtsUnit
		if flight.target != null:
			game.combat._arrows.append(flight)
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
	ui.selected_city = state.city
	if state.city >= 0 and state.city < ui.source.maps.size():
		ui._preview_city(state.city)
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
