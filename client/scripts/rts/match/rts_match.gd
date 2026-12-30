class_name RtsMatch
extends Control

signal notice(message: String)
signal ended(victory: bool)
signal structure_completed(building: RtsStructure)
signal village_captured(village: RtsStructure)
signal unit_ready(unit: RtsUnit)
## Optional lobby animation between map loads. Scene previews initialize synchronously.
var loading_step: Callable

const CITY_COLORS := [Color("#72bce4"), Color("#db806c"), Color("#90b871"), Color("#d6b069")]
const CityConnections := preload("res://scripts/rts/map/city_connections.gd")
const SkirmishRegion := preload("res://scripts/rts/map/skirmish_region.gd")
const SimCity := preload("res://scripts/sim/sim_city.gd")
const RecruitSearch := preload("res://scripts/rts/map/opening_workers.gd")
const AcademyResearch := preload("res://scripts/rts/economy/academy_research.gd")
const Stable := preload("res://scripts/rts/economy/stable.gd")
const Siege := preload("res://scripts/rts/economy/siege_operations.gd")
const Arsenal := preload("res://scripts/rts/economy/arsenal_production.gd")
const CrossbowFX := preload("res://scripts/rts/combat/crossbow_fx.gd")
const SkillCast := preload("res://scripts/rts/combat/skill_cast.gd")
const RECRUIT_LIMIT := 10
const MAP_SCENE := preload("res://scenes/maps/skirmish_region.tscn")
@export_file("*.json") var mission_file := "res://data/mvp/mission.json"

@export var opening_seed := 0

var config: Dictionary
var passages: CityConnections
var _city_revision := -1
var _explored_cities: Dictionary[int, bool] = {}
var _opening_random := RandomNumberGenerator.new()
var maps: Array[SkirmishRegion] = []
var views: Array[SubViewportContainer] = []
var units: Array[RtsUnit] = []
enum Office { SECURITY, SCIENCE, RITUAL, ADMINISTRATION }
const OFFICE_NAMES := ["治安", "科技", "祭祀", "政务"]
var security_officer: RtsUnit
var administration_officer: RtsUnit
var structures: Array[RtsStructure] = []
var stocks: Dictionary[int, RtsStock] = {}
var team_color: Color = CITY_COLORS[0]
var player_name := "主公"
var treasury := 0
var residents := 0
var morale := 90
var tax_rate := 10
var _growth_time := 0.0
var _tax_time := 0.0
var _scout_time := 0.0
var first_expedition := -1.0
var home: RtsStructure
var active_map := 0
var elapsed := 0.0
var finished := false
var paused := false
var speed := 1.0
var economy: RtsEconomy
var barracks := preload("res://scripts/rts/economy/barracks_training.gd").new(self)
var research: AcademyResearch
# Computer factions outlive individual city ownership. City stocks stay on the map.
var rival_factions: Dictionary[int, Dictionary] = {}
var navy := preload("res://scripts/rts/economy/shipyard.gd").new(self)
var temples := preload("res://scripts/rts/economy/temple.gd").new(self)
var combat: RtsCombat
const Diplomacy := preload("res://scripts/rts/match/diplomacy.gd")
var diplomacy := Diplomacy.new()
var ice := preload("res://scripts/rts/combat/ice_projectile.gd").new()
const Summons := preload("res://scripts/rts/combat/summoned_units.gd")
var summons := Summons.new()
var fields := preload("res://scripts/rts/combat/spell_fields.gd").new()
var _effects: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if DisplayServer.get_name() != "headless":
		RtsEconomy.FelledTree.prepare_meshes()
	economy = RtsEconomy.new(self)
	structure_completed.connect(barracks.on_completed)
	combat = RtsCombat.new(self)
	config = JSON.parse_string(FileAccess.get_file_as_string(mission_file))
	var layouts := _load_layouts()
	passages = CityConnections.new(config)
	if opening_seed == 0:
		_opening_random.randomize()
	else:
		_opening_random.seed = opening_seed
	for index in config.maps.size():
		_load_map(index, config.maps[index], layouts[index])
		var stocked: bool = index == 0 or (config.has("skirmish") and index >= 2 and index <= config.skirmish.ai + 1)
		stocks[index] = RtsStock.new(config.starting_stock if stocked else {})
		if loading_step.is_valid():
			await loading_step.call(index + 1, config.maps.size())
	treasury = int(config.starting_gold)
	residents = int(config.starting_residents)
	for entry: Dictionary in config.setup:
		var item := spawn_structure(entry.kind, int(entry.side), int(entry.map), _point(entry.at))
		if entry.kind == "office" and item.side == 0:
			home = item
	_spawn_starting_units()
	for index in range(2, maps.size()):
		var side := index - 1
		var office := first_building("office", index, side)
		var arch := first_building("arch", index, side)
		if office == null or arch == null:
			continue
		var nearest_tree: WoodSource
		for tree: WoodSource in maps[index].wood_sources.get_children():
			if tree.resource_kind == "wood" and (nearest_tree == null or arch.position.distance_to(tree.position) < arch.position.distance_to(nearest_tree.position)):
				nearest_tree = tree
		# The generated skirmish already chose each worker's cell before the
		# officer and soldier searches. Story scenarios retain their formation.
		var workers: Array[RtsUnit] = []
		if config.has("skirmish"):
			for unit in units:
				if unit.kind == "worker" and unit.side == side and unit.map_index == index:
					workers.append(unit)
		else:
			for n in 5:
				workers.append(spawn_unit("worker", side, index, arch.position + Vector3(n - 2, 0, 6)))
		if nearest_tree != null:
			for worker in workers:
				command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, index, nearest_tree.position, nearest_tree, "wood"), false, side)
		if config.has("skirmish"):
			continue # The shared officer draw and soldier attempts are in opening_troops.gd.
		var offset := -2
		for kind in ["swordsman", "spearman", "archer"]:
			spawn_unit(kind, side, index, office.position + Vector3(offset, 0, 0.5 * office.occupied.size.y + 2))
			offset += 2
	for edge: Dictionary in passages.edges[0]:
		maps[0].reveal(edge.point, 8)
	for city: Dictionary in passages.cities:
		if city.map == 0:
			maps[1].reveal(city.center, 18)
			break
	_update_exploration()
	switch_view(0)


func _load_layouts() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(config.layout))


func _spawn_starting_units() -> void:
	for entry: Dictionary in config.starting_units:
		var origin := Vector3.ZERO
		var building_kind: String = entry.get("relative_to", "")
		if not building_kind.is_empty():
			origin = first_building(building_kind, int(entry.map), int(entry.side)).position
		for position: Array in entry.positions:
			spawn_unit(entry.kind, int(entry.side), int(entry.map), origin + _point(position))


func _physics_process(delta: float) -> void:
	if not paused and not finished:
		advance(delta * speed)


func _prepare_crowds() -> void:
	for region in maps:
		region.crowd.begin_step(region.playable_cells)
	for unit in units:
		if unit.on_ground():
			maps[unit.map_index].crowd.add(unit)
	for region in maps:
		region.crowd.settle(region)


func advance(delta: float) -> void:
	if paused or finished:
		return
	elapsed += delta
	economy.builders.clear()
	combat.claimants.clear()
	combat.tick_arrows(delta)
	_prepare_crowds()
	for unit in units:
		if not unit.alive:
			unit.advance_remains(elapsed)
			continue
		if unit.in_training:
			continue
		if unit.clearing_site != null:
			unit.advance_clearance(maps[unit.map_index], delta)
		else:
			_tick_unit(unit, delta)
	_tick_structures(delta)
	_tick_exploration(delta)
	_tick_city(delta)
	economy.tick_supply(delta)
	combat.send_scouts()
	_tick_effects(delta)


func _tick_exploration(delta: float) -> void:
	_scout_time += delta
	if _scout_time >= 0.25:
		_scout_time = 0.0
		_update_exploration()


func _update_exploration() -> void:
	for item in structures:
		if item.side == 0 and not item.destroyed:
			if item.kind == "shipyard" and is_instance_valid(item.pier):
				maps[1].observe(item.pier.position, 8)
			maps[item.map_index].observe(item.position, item.data.get("sight", 26 if item.kind in ["arch", "office"] else 8))
	for unit in units:
		if unit.side == 0 and unit.alive and not unit.in_training and not unit.indoors:
			maps[unit.map_index].observe(unit.position, unit.sight_radius())
			if unit.flight > 0.0:
				maps[unit.map_index].observe(unit._model.payload.global_position, 12 if unit.kind == "lantern_cart" else 2)
	for map in maps:
		map.refresh_overview()
	for unit in units:
		if unit.side > 0 and (unit.alive or unit.remains != null) and unit.garrison_gate == null and not unit.in_training:
			var position_to_check := unit.interior.position if is_instance_valid(unit.interior) else unit.position
			unit.visible = not unit.magic.effects.has(37) and maps[unit.map_index].can_see(position_to_check)
	for item in structures:
		if item.side != 0 and not item.destroyed:
			item.visible = maps[item.map_index].is_explored(item.position)
			if item.kind == "shipyard" and is_instance_valid(item.pier):
				item.pier.visible = maps[1].is_explored(item.pier.position)


func _tick_city(delta: float, step := -1) -> void:
	# 0x471561 and 0x429D7E. The skirmish clock rolls over every 26 x 12
	# simulation steps. The free-running mission uses the city growth clock.
	var update_villages := step > 0 and step % (26 * 12) == 0
	_growth_time += delta
	if _growth_time >= 7.2:
		_growth_time -= 7.2
		var pop_state := {"population": residents, "morale": morale, "floor": 1000, "ceiling": 80000}
		SimCity.step_state(pop_state, {"type": "POP-R004"})
		residents = int(pop_state["population"])
		if step < 0:
			update_villages = true
		for court in structures:
			if court != home and court.kind == "office" and court.side == 0 and court.is_complete():
				pop_state.population = court.villagers
				pop_state.morale = court.local_morale
				SimCity.step_state(pop_state, {"type": "POP-R004"})
				court.villagers = pop_state.population
	if update_villages:
		for item in structures:
			if item.kind == "village" and not item.destroyed:
				economy.advance_village_population(item)
	_tax_time += delta
	if _tax_time >= 50.0:
		_tax_time -= 50.0
		for entry in tax_ledger():
			treasury += int(entry.amount)
			if entry.item.kind == "office" and entry.item != home:
				entry.item.local_morale = mini(100, entry.item.local_morale + 4)
		morale = clampi(morale + 4, 0, 100)


func tax_ledger() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for item in structures:
		if item.destroyed or item.side != 0 or item.kind not in ["office", "village"]:
			continue
		var city := item.kind == "office"
		var population := residents if item == home else item.villagers
		var rate := tax_rate if item == home else item.tax_rate
		var row := {"population": population, "rate": rate, "taxBase": 50 if city else 0,
				"ownerKind": 0, "tax": 0, "lastRate": rate}
		SimCity.step_state(row, {"type": "ECON-R002"})
		var entry := {"item": item, "name": config.maps[item.map_index].label if city else "村庄",
				"population": population, "rate": rate, "amount": row.tax}
		if item == home:
			entries.push_front(entry)
		else:
			entries.append(entry)
	return entries


func can_view(index: int) -> bool:
	if index < 0 or index >= maps.size():
		return false
	return index == CityConnections.FIELD or city_discovered(index)


func can_select_map(index: int) -> bool:
	# Keep unrestricted map inspection in the standalone Multi03 scene.
	return can_view(index) and (index == CityConnections.FIELD or not config.has("skirmish") or city_discovered(index))


func city_discovered(index: int) -> bool:
	if index == 0:
		return true
	if index <= CityConnections.FIELD or index >= maps.size():
		return false
	# 4AC187..4AC1B6 also marks the landmark on first sight inside a city.
	if maps[index].has_exploration:
		return true
	# A wall can be discovered on the field before the center or interior.
	var field := maps[CityConnections.FIELD]
	if _city_revision != field.minimap_revision:
		_city_revision = field.minimap_revision
		_explored_cities.clear()
		for city in passages.cities:
			if field.is_world_city_explored(city):
				_explored_cities[city.map] = true
	return _explored_cities.has(index) or owns_city(index)


func end_match(victory: bool) -> void:
	finished = true
	ended.emit(victory)


func switch_view(index: int) -> void:
	if not can_view(index):
		return
	if active_map != index:
		camera_rig().stop_pan()
	active_map = index
	for i in views.size():
		views[i].visible = i == index
		views[i].get_node("Viewport").render_target_update_mode = SubViewport.UPDATE_ALWAYS if i == index else SubViewport.UPDATE_DISABLED


func camera() -> Camera3D:
	return camera_rig().camera


func camera_rig() -> RtsCameraRig:
	return maps[active_map].get_node("CameraRig") as RtsCameraRig


func center_camera(point: Vector3) -> void:
	camera_rig().focus(point)


func set_zoom(factor: float) -> void:
	camera_rig().zoom(factor)


func ground_point(screen: Vector2, index := active_map) -> Vector3:
	var region := maps[index]
	var cam := region.get_node("CameraRig/Camera3D") as Camera3D
	return region.ground_hit(cam.project_ray_origin(screen), cam.project_ray_normal(screen))


func unit_count(side := 0) -> int:
	var count := 0
	for unit in units:
		if unit.alive and unit.side == side:
			count += 1
	return count


func worker_count(side := 0, index := -1) -> int:
	var count := 0
	for unit in units:
		if unit.alive and unit.side == side and unit.kind == "worker" and (index < 0 or unit.home_city == index):
			count += 1
	return count


func can_pay(index: int, cost: Dictionary) -> bool:
	if index >= 2 and config.has("skirmish") and not owns_city(index):
		return stocks[index].can_pay(cost)
	for key: String in cost:
		var available := treasury if key == "gold" else stocks[index].count(key)
		if available < int(cost[key]):
			return false
	return true


func pay(index: int, cost: Dictionary) -> bool:
	if index >= 2 and config.has("skirmish") and not owns_city(index):
		return stocks[index].pay(cost)
	if not can_pay(index, cost):
		return false
	for key: String in cost:
		if key == "gold":
			treasury -= int(cost[key])
		else:
			stocks[index].add(key, -int(cost[key]))
	return true


func refund(index: int, cost: Dictionary, ratio := 1.0) -> void:
	for key: String in cost:
		var amount := floori(float(cost[key]) * ratio)
		if key == "gold" and not (index >= 2 and config.has("skirmish") and not owns_city(index)):
			treasury += amount
		else:
			stocks[index].add(key, amount)


func population_limit(side := 0, index := 0) -> int:
	var houses := 0
	for item in structures:
		if item.side == side and item.map_index == index and item.kind in ["house", "house_alt"] and item.is_complete():
			houses += 1
	var cap_state := {
		"hasBase": first_building("arch", index, side) != null,
		"baseWeight": int(config.base_population),
		"contributor": houses,
		"perWeight": int(config.house_capacity),
		"capacity": 0,
	}
	SimCity.step_state(cap_state, {"type": "POP-R003"})
	return int(cap_state["capacity"])


func is_idle(unit: RtsUnit) -> bool:
	return unit.alive and unit.side == 0 and unit.kind == "worker" and not unit.in_training \
			and not unit.has_meta("riot_city") and unit.clearing_site == null and unit.orders.is_empty()


func hostile(a: int, b: int) -> bool:
	return diplomacy.hostile(a, b)


func can_target_unit(unit: RtsUnit, target: RtsUnit) -> bool:
	return hostile(unit.side, target.side) and target.alive and not target.magic.effects.has(37) and not target.indoors and not target.in_training \
			and target.garrison_gate == null and not target.inside_mine()


func command(unit: RtsUnit, order: RtsOrder, queue_order := false, side := 0) -> bool:
	if unit.magic.controlled() or unit.magic.anchored():
		return false
	if unit.summon_id >= 0 and (order.kind not in [RtsOrder.Kind.MOVE, RtsOrder.Kind.ATTACK, RtsOrder.Kind.ATTACK_MOVE] \
			or (unit.summon_id == 35 and order.kind != RtsOrder.Kind.MOVE)):
		return false
	if finished or not unit.alive or unit.side != side or unit.in_training or unit.garrison_gate != null or unit.magic.locked():
		return false
	if order.map_index < 0 or order.map_index >= maps.size() or not order.point.is_finite():
		return false
	if order.kind == RtsOrder.Kind.PATROL:
		if not config.has("skirmish") or not unit.can_patrol() or unit.map_index != order.map_index or order.target != null:
			return false
		var region := maps[order.map_index]
		var cell := region.world_to_cell(order.point)
		if not region.is_open(cell) or region.route(unit.position, cell).is_empty():
			return false
		order.point = region.cell_center(cell)
		if queue_order and not unit.orders.is_empty():
			var last := unit.orders.back() as RtsOrder
			if last.map_index != order.map_index:
				return false
			if last.kind == RtsOrder.Kind.PATROL:
				# Insert before the return leg, preserving the current walk.
				if last.patrol_home > 0:
					last.patrol_path.insert(last.patrol_home - 1, order.point)
					last.patrol_home += 1
				else:
					last.patrol_path.append(order.point)
				return true
		elif region.world_to_cell(unit.position) == cell:
			return false
		else:
			order.patrol_path.append(unit.position)
			order.patrol_home = 1
	if order.kind == RtsOrder.Kind.TRAIN and not barracks.accepts(unit, order):
		return false
	if order.kind in [RtsOrder.Kind.GATHER, RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP, RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR,
			RtsOrder.Kind.LOAD_FOOD, RtsOrder.Kind.UNLOAD_FOOD, RtsOrder.Kind.RETURN_MATERIAL] and unit.kind != "worker":
		return false
	if order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE, RtsOrder.Kind.ATTACK_MOVE] and float(unit.data.damage) <= 0 and not unit.is_ship():
		return false
	if order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE] and is_instance_valid(order.target) \
			and not hostile(side, order.target.side):
		return false
	if order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE] and order.target is RtsStructure and order.target.kind == "village":
		if order.target.side == side or order.target.destroyed or order.target.map_index != order.map_index:
			return false
		if not RtsCombat.can_take_village(unit) and not RtsCombat.village_requires_attack(order.target):
			return false
	if not queue_order:
		unit.magic.pending.clear()
	if unit.stance == RtsUnit.Stance.REST:
		unit.stance = RtsUnit.Stance.MANUAL
	unit.guard_map = -1
	unit.returning_to_post = false
	if queue_order:
		unit.orders.append(order)
	elif not unit.orders.is_empty() and _same_move(unit.orders[0], order):
		# A normal click still cancels any queued waypoints, but keeps the active route.
		unit.orders.resize(1)
	else:
		unit.orders.assign([order])
		unit.reset_task()
	return true


func _same_move(active: RtsOrder, order: RtsOrder) -> bool:
	if order.kind not in [RtsOrder.Kind.MOVE, RtsOrder.Kind.ATTACK_MOVE] or active.kind != order.kind:
		return false
	if active.map_index != order.map_index or active.gate_key != order.gate_key:
		return false
	var map := maps[order.map_index]
	return map.world_to_cell(active.point) == map.world_to_cell(order.point)


func build_bounds(kind: String, index: int, point: Vector3) -> Rect2i:
	return maps[index].footprint(point, _size(config.buildings[kind]))


func build_areas(kind: String, index: int, point: Vector3) -> Array[Rect2i]:
	return [build_bounds(kind, index, point)]


func worker_can_build(kind: String, _index := -1) -> bool:
	return kind in ["house", "barracks", "spear_barracks", "bow_barracks", "farm", "workshop", "warehouse", "market"]


func site_available(kind: String, map_index: int, point: Vector3) -> bool:
	return placement_info(kind, map_index, point).site_available


func can_build(kind: String, map_index: int, point: Vector3) -> bool:
	return placement_info(kind, map_index, point).reason.is_empty()


func placement_info(kind: String, index: int, point: Vector3) -> Dictionary:
	var areas: Array[Rect2i] = []
	var blocked: Dictionary[Vector2i, bool] = {}
	var info := {"areas": areas, "blocked": blocked, "exits": {}, "reason": "", "site_available": false}
	if not config.buildings.has(kind) or not worker_can_build(kind, index):
		info.reason = "该建筑尚未解锁"
		return info
	if index < 0 or index >= maps.size() or not point.is_finite():
		info.reason = "超出地图边界"
		return info
	var region := maps[index]
	info.areas = build_areas(kind, index, point)
	if not owns_city(index):
		info.reason = "只能在己方城内建造"
	elif not region.playable_cells.has_point(region.world_to_cell(point)):
		info.reason = "超出地图边界"
	elif not region.is_explored(point):
		info.reason = "请先探索这片区域"
	else:
		info.reason = _site_conflicts(index, info.areas, blocked, info.exits)
		info.site_available = info.reason.is_empty()
		if info.site_available and not can_pay(index, config.buildings[kind].cost):
			info.reason = _missing_materials(index, config.buildings[kind].cost)
	return info


func _missing_materials(index: int, cost: Dictionary) -> String:
	const LABELS := {"gold": "金钱", "wood": "木材", "iron": "铁", "food": "粮食", "wine": "酒", "meat": "生肉"}
	var missing := PackedStringArray()
	for key: String in cost:
		var available := treasury if key == "gold" else stocks[index].count(key)
		var shortage := int(cost[key]) - available
		if shortage > 0:
			missing.append("%d %s" % [shortage, LABELS.get(key, key)])
	return "还缺 " + "、".join(missing)


func _site_conflicts(index: int, areas: Array[Rect2i], blocked: Dictionary, exits: Dictionary) -> String:
	var region := maps[index]
	var reason := ""
	var bounds := Rect2i()
	for area in areas:
		bounds = bounds.merge(area) if bounds.has_area() else area
		for z in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var cell := Vector2i(x, z)
				if not region.is_free_cell(cell):
					blocked[cell] = true
		if obstructs_passage(index, area, blocked):
			reason = "请留出城门通道"
	for item in structures:
		if item.destroyed or item.map_index != index:
			continue
		# The landmark's floor can be walked on, but belongs to the building.
		var reserve := item.entrance != null and not item.areas.is_empty()
		if (not reserve and blocked.is_empty()) or not bounds.intersects(item.foundation_bounds()):
			continue
		for area in areas:
			if item.covers(area):
				reason = ("与%s重叠" if item.is_complete() else "与%s工地重叠") % item.data.label
				if not reserve:
					break
				for run in item.areas:
					_mark_cells(area.intersection(run), blocked)
	if reason.is_empty() and not blocked.is_empty():
		reason = region.site_obstacle(blocked)
	var movers: Array[RtsUnit] = []
	for unit in units:
		if not unit.alive or unit.in_training or unit.indoors or unit.map_index != index:
			continue
		var cell := unit.clearance_cell(region)
		if not bounds.has_point(cell):
			continue
		for area in areas:
			if area.has_point(cell):
				if unit.side == 0 and not unit.inside_mine():
					movers.append(unit)
				elif unit.side != 0:
					blocked[cell] = true
					if reason.is_empty():
						reason = "地基上有敌方单位"
				break
	if not reason.is_empty() or movers.is_empty():
		return reason
	var taken: Dictionary[Vector2i, bool] = {}
	for area in areas:
		_mark_cells(area, taken)
	for unit in units:
		if unit.alive and not unit.in_training and unit.map_index == index:
			taken[unit.clearance_cell(region)] = true
	for unit in movers:
		var start := unit.clearance_cell(region)
		var path := region.clearance_path(start, taken)
		if path.is_empty():
			blocked[start] = true
			return "周围没有可供让位的空地"
		exits[unit] = path
		taken[path.back()] = true
	return ""


func _mark_cells(area: Rect2i, marked: Dictionary) -> void:
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			marked[Vector2i(x, z)] = true


func obstructs_passage(map_index: int, area: Rect2i, blocked: Dictionary = {}) -> bool:
	var obstructed := false
	for link: Dictionary in passages.links:
		if int(link.from) != map_index:
			continue
		var gate := Rect2i(maps[map_index].world_to_cell(link.entry), Vector2i.ONE).grow(2)
		if area.intersects(gate):
			_mark_cells(area.intersection(gate), blocked)
			obstructed = true
	return obstructed


func change_site(index: int, areas: Array[Rect2i], change: int) -> void:
	for area in areas:
		maps[index].occupy(area, change)


func build(kind: String, map_index: int, point: Vector3, workers: Array[RtsUnit], queue_order := false) -> RtsStructure:
	var qualified: Array[RtsUnit] = []
	for unit in workers:
		if unit.alive and unit.side == 0 and unit.kind == "worker" and not unit.in_training:
			qualified.append(unit)
	if finished or paused:
		notice.emit("对局已结束。" if finished else "请先恢复游戏。")
		return null
	var info := placement_info(kind, map_index, point)
	if not info.reason.is_empty():
		notice.emit(info.reason + "。")
		return null
	if qualified.is_empty():
		notice.emit("请选择本城的民夫施工。")
		return null
	var map := maps[map_index]
	var location := map.cell_center(map.world_to_cell(point))
	var cells := build_bounds(kind, map_index, location)
	var areas: Array[Rect2i] = info.areas
	change_site(map_index, areas, 1)
	var origin := qualified[0].position
	if info.exits.has(qualified[0]):
		origin = map.cell_center(info.exits[qualified[0]].back())
	elif qualified[0].clearing_site != null and qualified[0].map_index == map_index:
		origin = map.cell_center(qualified[0].clearance_cell(map))
	if qualified[0].map_index != map_index:
		var approach_link := _choose_gate(qualified[0], map_index, location)
		if approach_link.is_empty():
			change_site(map_index, areas, -1)
			notice.emit("民夫无法到达本城。")
			return null
		origin = approach_link.exit
		if qualified[0].map_index != CityConnections.FIELD:
			for link: Dictionary in passages.links:
				if link.from == map_index and link.to == CityConnections.FIELD:
					origin = link.entry
					break
	var access := map.reachable_contact(cells, origin, [], areas)
	change_site(map_index, areas, -1)
	if access == Vector2i(-1, -1):
		notice.emit("工地缺少可达的施工位置。")
		return null
	var item := spawn_structure(kind, 0, map_index, location, false)
	pay(map_index, config.buildings[kind].cost)
	for unit in qualified:
		command(unit, RtsOrder.new(RtsOrder.Kind.BUILD, map_index, item.position, item), queue_order)
	# No movement, job resets or resource changes during preview or a rejected click.
	for unit: RtsUnit in info.exits:
		unit.clear_site(map, item, info.exits[unit])
	return item


func cancel_structure(item: RtsStructure) -> void:
	if item.side != 0 or item.destroyed or item.is_complete():
		return
	refund(item.map_index, item.data.cost, 1.0 - item.progress)
	destroy_structure(item)


func recruit(item: RtsStructure) -> bool:
	if finished or paused or item.kind != "arch" or not item.is_complete() or item.side != 0:
		return false
	if item.queue.size() >= RECRUIT_LIMIT:
		notice.emit("牌楼的十个招募名额已排满。")
		return false
	item.queue.append({"kind": "worker", "unit": null, "remaining": float(config.worker_seconds), "cost": {}, "started": false})
	return true


func toggle_recruit_loop(item: RtsStructure) -> void:
	if finished or paused or item.kind != "arch" or item.side != 0 or not item.is_complete():
		return
	if not item.repeat_recruit:
		# Add only unpaid tail entries. The current head keeps its progress and payment.
		while item.queue.size() < RECRUIT_LIMIT:
			if not recruit(item):
				return
	item.repeat_recruit = not item.repeat_recruit
	notice.emit("已开启无限招募。" if item.repeat_recruit else "已关闭无限招募，剩余队列继续招募。")


func cancel_job(item: RtsStructure) -> void:
	if paused or finished or item.queue.is_empty() or item.side != 0:
		return
	if item.is_barracks():
		barracks.release(item, item.queue.back().unit)
		return
	item.repeat_recruit = false
	var job: Dictionary = item.queue.pop_back()
	refund(item.map_index, job.cost)


func spawn_structure(kind: String, side: int, index: int, position: Vector3, complete := true) -> RtsStructure:
	var definition: Dictionary = config.buildings[kind]
	var region := maps[index]
	var item := RtsStructure.new()
	item.configure(kind, side, index, definition, complete)
	item.position = region.surface_position(position)
	item.occupied = region.footprint(item.position, _size(definition))
	region.add_child(item)
	if definition.get("walkthrough", false):
		item.open_entrance()
	region.occupy(item.occupied, 1, item.entrance)
	if kind == "arch":
		var muster := item.entrance.model_to_world * Vector3(-0.83, 0, 0) if item.entrance != null else _spawn_point(item)
		item.rally = region.cell_center(region.nearest_open(muster, item.position))
		item.default_rally = item.rally
	structures.append(item)
	if kind == "village" and side >= 0:
		set_village_owner(item, side)
	if complete:
		barracks.on_completed(item)
	return item


func spawn_unit(kind: String, side: int, index: int, point: Vector3, person_id := -1) -> RtsUnit:
	var region := maps[index]
	var unit := RtsUnit.new()
	var stats: Dictionary = config.units[kind]
	if kind == "general" and person_id >= 0:
		stats = config.generals[person_id]
	if person_id >= 0:
		unit.set_meta("person_id", person_id)
	unit.configure(kind, side, index, stats)
	unit.research = research_for(side)
	if side > 0 and config.has("skirmish"):
		unit.set_team_color(faction_color(side))
	unit.position = point if unit.is_ship() else _arrival_position(region, index, point, unit)
	region.add_child(unit)
	units.append(unit)
	combat.targets.track(unit, units.size() - 1)
	return unit


func exit_at(index: int, position: Vector3) -> Dictionary:
	for link: Dictionary in passages.links:
		if link.from == index and _flat_distance(link.entry, position) < 3.5:
			return link
	return {}


func city_at_screen(screen: Vector2) -> int:
	if active_map != CityConnections.FIELD:
		return -1
	var cam := camera()
	return maps[active_map].world_city_at(cam.project_ray_origin(screen), cam.project_ray_normal(screen), city_discovered)


func city_morale(index: int) -> int:
	if index >= 2:
		for court in structures:
			if court.map_index == index and court.kind == "office" and court.side >= 0 and court.is_complete():
				return court.local_morale
	return morale


func local_city() -> int:
	return active_map if owns_city(active_map) else 0


func research_for(side: int) -> AcademyResearch:
	if side == 0:
		return research
	return rival_factions[side].research if rival_factions.has(side) else null


func can_hold_office(unit: RtsUnit, side := 0) -> bool:
	return is_instance_valid(unit) and unit.alive and unit.side == side and unit.kind == "general"


func office_rating(role: Office, unit: RtsUnit) -> int:
	# 602BE0, 602AC0, 602B50, 602C70. Ordinary generals' scores include loyalty.
	if not is_instance_valid(unit):
		return 0
	var weights: Vector3i = [Vector3i(10, 50, 40), Vector3i(60, 15, 25),
			Vector3i(40, 30, 30), Vector3i(30, 20, 50)][role]
	var stats := unit.data
	var weighted := weights.x * int(stats.get("intelligence", 0)) + weights.y * int(stats.get("strength", 0)) \
			+ weights.z * int(stats.get("leadership", 0))
	return floori(weighted * int(stats.get("loyalty", 100)) / 10000.0)


func appointed(role: Office, side := 0) -> RtsUnit:
	var unit: RtsUnit
	if side != 0:
		if not rival_factions.has(side):
			return null
		unit = rival_factions[side].research.officer if role == Office.SCIENCE else rival_factions[side].offices.get(role)
		return unit if can_hold_office(unit, side) else null
	match role:
		Office.SECURITY: unit = security_officer
		Office.SCIENCE: unit = research.officer if research != null else null
		Office.RITUAL: unit = temples.officer if temples != null else null
		Office.ADMINISTRATION: unit = administration_officer
	return unit if can_hold_office(unit) else null


func appoint_officer(role: Office, unit: RtsUnit, side := 0) -> bool:
	if paused or finished or research_for(side) == null or role not in Office.values() \
			or not can_hold_office(unit, side) or unit not in units or appointed(role, side) == unit:
		return false
	# 0x460AD0 replaces the incumbent and releases the general's previous post.
	# A legacy save can have more than one previous post for the same general.
	for i in OFFICE_NAMES.size():
		if i != role and appointed(i, side) != unit:
			continue
		var holder := unit if i == role else null
		if side != 0:
			if i == Office.SCIENCE:
				rival_factions[side].research.officer = holder
			else:
				rival_factions[side].offices[i] = holder
			continue
		match i:
			Office.SECURITY: security_officer = holder
			Office.SCIENCE: research.officer = holder
			Office.RITUAL: temples.officer = holder
			Office.ADMINISTRATION: administration_officer = holder
	return true


func owns_city(index: int) -> bool:
	return index != CityConnections.FIELD and first_building("office", index, 0) != null


func _transfer_city(_court: RtsStructure, _former: int) -> void:
	pass


func take_city(court: RtsStructure, owner: int) -> void:
	if court.kind != "office" or not court.is_complete() or not hostile(court.side, owner) or owner < 0:
		return
	var former := court.side
	court.side = owner
	court.capture = 0.0
	_transfer_city(court, former)
	notice.emit("%s占领了%s。" % [player_name if owner == 0 else "敌军", config.maps[court.map_index].label])
	if config.has("skirmish"):
		if former > 0 and not diplomacy.active(self, former):
			diplomacy.retire(former)
		if former >= 0:
			check_court_victory()
		return
	if court == home and owner != 0:
		end_match(false)
	elif owner == 0 and former > 0:
		for other in structures:
			if other.kind == "office" and other.side > 0 and not other.destroyed:
				return
		end_match(true)


func check_court_victory() -> void:
	if finished or home == null:
		return
	if home.side != 0 or home.destroyed:
		end_match(false)
	elif not structures.any(func(site): return site.kind == "office" and site.side > 0 and site.is_complete()):
		end_match(true)


func city_owner(index: int) -> int:
	for item in structures:
		if item.kind == "office" and item.map_index == index and not item.destroyed:
			return item.side
	return -1


func city_color(index: int) -> Color:
	var owner := city_owner(index)
	return faction_color(owner) if owner >= 0 else Color("#b7afa1")


func faction_color(side: int) -> Color:
	if side == 0:
		return team_color
	if config.has("skirmish"):
		var palette := preload("res://scripts/rts/map/skirmish_maps.gd").COLORS
		return Color(palette[(config.skirmish.color + side) % palette.size()])
	return CITY_COLORS[side % CITY_COLORS.size()]


# Ownership is also restored from saves. Only combat awards health and reports success.
func set_village_owner(item: RtsStructure, owner: int) -> void:
	item.side = owner
	item.capture = 0.0
	item.apply_faction(faction_color(owner) if owner >= 0 else Color.WHITE)
	if owner == 0:
		item.show()


func city_entry_at(index: int, screen: Vector2, position: Vector3) -> Dictionary:
	if index != CityConnections.FIELD:
		return {}
	var city := city_at_screen(screen)
	return {} if city < 0 else _city_gate(index, city, position)


func minimap_entry_at(index: int, point: Vector3) -> Dictionary:
	var link := exit_at(index, point)
	if not link.is_empty() or index != CityConnections.FIELD:
		return link
	for city: Dictionary in passages.cities:
		if _flat_distance(city.center, point) < CityConnections.CITY_RADIUS and city_discovered(city.map):
			return _city_gate(index, city.map, point)
	return {}


func _city_gate(index: int, city: int, position: Vector3) -> Dictionary:
	var nearest: Dictionary
	var distance := INF
	for link: Dictionary in passages.links:
		if link.from != index or link.to != city:
			continue
		var candidate := _flat_distance(link.entry, position)
		if candidate < distance:
			nearest = link
			distance = candidate
	return nearest


func blocked_edge_at(index: int, position: Vector3) -> String:
	for edge: Dictionary in passages.edges[index]:
		if edge.terrain != "road" and _flat_distance(edge.point, position) < 6.0:
			return edge.label
	return ""


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func first_building(kind: String, index: int, side: int) -> RtsStructure:
	for item in structures:
		if item.kind == kind and item.map_index == index and item.side == side and item.is_complete():
			return item
	return null


func _load_map(index: int, definition: Dictionary, layout: Dictionary) -> void:
	var container := SubViewportContainer.new()
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.stretch = true
	add_child(container)
	var viewport := SubViewport.new()
	viewport.name = "Viewport"
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	viewport.size = Vector2i(1600, 900)
	viewport.msaa_3d = Viewport.MSAA_2X
	container.add_child(viewport)
	var region := MAP_SCENE.instantiate() as SkirmishRegion
	region.layout = layout
	if layout.has("ground"):
		region.playable_cells = Rect2i(Vector2i.ZERO, Vector2i.ONE * layout.ground.size())
	region.get_node("Terrain").data_directory = definition.get("terrain_directory", "res://scenes/maps/lanxi/region_%d" % index)
	var original_court := Vector3.ZERO
	for entry: Dictionary in config.setup:
		if int(entry.map) != index:
			continue
		if entry.kind in ["office", "arch"]:
			region.opening_sites.append(entry)
			if entry.kind == "office":
				original_court = _point(entry.at)
		elif entry.kind == "village":
			region.clearings.append(Vector3(entry.at[0], 10.0, entry.at[1] + 4.0))
	if not region.opening_sites.is_empty() and config.get("random_city_sites", false):
		region.building_types = config.buildings
		region.site_random = _opening_random
	region.map_edges = passages.edges[index]
	if index == CityConnections.FIELD:
		region.world_cities = passages.cities
	var rig := region.get_node("CameraRig") as RtsCameraRig
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	rig.position = _point(definition.center)
	rig.yaw_degrees = definition.get("yaw", rig.yaw_degrees)
	rig.pitch_degrees = definition.get("pitch", rig.pitch_degrees)
	var bounds := region.playable_cells.grow(-4)
	rig.ground_bounds = Rect2(bounds)
	rig.get_node("Camera3D").size = float(definition.get("camera_size", 31.0))
	viewport.add_child(region)
	if region.randomized_opening:
		for entry in region.opening_sites:
			if entry.kind == "office":
				rig.focus(_point(definition.center) + _point(entry.at) - original_court)
	maps.append(region)
	views.append(container)
	# The private viewport retains geometry and tasks across camera changes.
	container.visible = index == active_map


func _tick_unit(unit: RtsUnit, delta: float) -> void:
	if unit.cooldown > 0.0 and combat.action_step(unit):
		unit.cooldown = maxf(0.0, unit.cooldown - delta)
	if not unit.orders.is_empty() and unit.orders[0].map_index != unit.map_index:
		_travel(unit, unit.orders[0], delta)
		return
	if unit.orders.is_empty():
		if (unit.has_stances() or unit.commander != null) and combat.idle_command(unit, delta):
			return
		if unit.kind == "worker" or not combat.opportunistic_attack(unit, delta):
			unit.intent = "闲置"
			unit.play("idle")
		return
	var order := unit.orders[0]
	match order.kind:
		RtsOrder.Kind.PATROL:
			combat.patrol(unit, order, delta)
		RtsOrder.Kind.MOVE, RtsOrder.Kind.ATTACK_MOVE:
			if order.kind == RtsOrder.Kind.ATTACK_MOVE and combat.opportunistic_attack(unit, delta):
				return
			var map := maps[unit.map_index]
			unit.intent = "行军"
			var goal := map.crowd.destination(unit, map, map.nearest_open(order.point, unit.position))
			_complete_walk(unit, unit.walk(map, goal, delta))
		RtsOrder.Kind.GATHER:
			economy.gather(unit, order, delta)
		RtsOrder.Kind.RETURN_MATERIAL:
			economy._deliver(unit, delta)
		RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP:
			economy.facility(unit, order, delta)
		RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR:
			economy.build_work(unit, order, delta)
		RtsOrder.Kind.TRAIN:
			economy.train(unit, order, delta)
		RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE:
			combat.execute(unit, order, delta)
		RtsOrder.Kind.ATTACK_TRAP:
			combat.dismantle(unit, order, delta)
		RtsOrder.Kind.LOAD_FOOD, RtsOrder.Kind.UNLOAD_FOOD:
			economy.transport(unit, order, delta)


func _travel(unit: RtsUnit, order: RtsOrder, delta: float, preview_speed := -1.0) -> void:
	if order.travel_link.is_empty():
		order.travel_link = _choose_gate(unit, order.map_index, order.point, order.gate_key)
	var link := order.travel_link
	if link.is_empty():
		blocked(unit)
		return
	var region := maps[unit.map_index]
	unit.intent = "跨图行军"
	var outcome := unit.walk(region, region.world_to_cell(link.entry), delta, preview_speed)
	if outcome == RtsUnit.Walk.BLOCKED:
		blocked(unit)
	elif outcome == RtsUnit.Walk.ARRIVED:
		_cross_gate(unit, order, link.to, link.exit)


func _cross_gate(unit: RtsUnit, order: RtsOrder, step: int, arrival: Vector3) -> void:
	if unit.map_index == 0 and step == CityConnections.FIELD and unit.side == 0 and unit.kind != "worker" and first_expedition < 0:
		first_expedition = elapsed
		notice.emit("首支部队已抵达战区。")
	unit.map_index = step
	var next_map := maps[step]
	unit.reparent(next_map, false)
	unit.position = _arrival_position(next_map, step, arrival, unit)
	for passenger in unit.passengers:
		passenger.map_index = step
		passenger.reparent(next_map, false)
		passenger.position = unit.position
	order.travel_link = {}
	unit.reset_path()
	next_map.crowd.add(unit)


func _choose_gate(unit: RtsUnit, destination: int, goal: Vector3, preferred := "") -> Dictionary:
	var step := destination if unit.map_index == CityConnections.FIELD else CityConnections.FIELD
	var region := maps[unit.map_index]
	var nearest: Dictionary
	var cost := INF
	var specific: Dictionary
	for link: Dictionary in passages.links:
		if link.from == unit.map_index and link.to == step and link.key == preferred:
			specific = link
			break
	if not specific.is_empty():
		return specific
	for link: Dictionary in passages.links:
		if link.from != unit.map_index or link.to != step:
			continue
		var path := region.route(unit.position, region.world_to_cell(link.entry))
		if path.is_empty():
			continue
		var estimate := path.size() + (_flat_distance(link.exit, goal) if step == destination else 0.0)
		if estimate < cost:
			nearest = link
			cost = estimate
	return nearest


func _arrival_position(map: RtsRegion, index: int, center: Vector3, traveler: RtsUnit) -> Vector3:
	var origin := map.world_to_cell(center)
	for radius in range(4):
		for z in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if maxi(absi(x), absi(z)) != radius:
					continue
				var cell := origin + Vector2i(x, z)
				if not map.is_open(cell):
					continue
				var taken := false
				for other in units:
					if other == traveler or other.map_index != index or not other.on_ground():
						continue
					var gap := traveler.collision_radius() + other.collision_radius()
					var p := Vector2(other.position.x, other.position.z)
					if map.world_to_cell(other.position) == cell or p.distance_squared_to(Vector2(cell) + Vector2.ONE * 0.5) < gap * gap:
						taken = true
						break
				if not taken:
					return map.cell_center(cell)
	return map.cell_center(map.nearest_open(center, center))


func approach(unit: RtsUnit, cells: Rect2i, delta: float, areas: Array[Rect2i] = [], preferred := Vector2i(-1, -1)) -> bool:
	var map := maps[unit.map_index]
	var goal := work_position(unit, cells, areas, preferred)
	if unit.work_retry_at > 0.0:
		economy.wait_turn(unit, goal, delta)
		return false
	if goal == Vector2i(-1, -1):
		blocked(unit)
		return false
	var result := unit.walk(map, goal, delta)
	if result == RtsUnit.Walk.BLOCKED:
		blocked(unit)
	return result == RtsUnit.Walk.ARRIVED


func work_position(unit: RtsUnit, cells: Rect2i, areas: Array[Rect2i] = [], preferred := Vector2i(-1, -1)) -> Vector2i:
	var map := maps[unit.map_index]
	if unit.work_retry_at > elapsed:
		return unit._goal
	var taken := economy.contacts(unit.map_index)
	if unit.approach_area == cells and map.is_open(unit.approach_goal) and taken.get(unit.approach_goal) == unit:
		return unit.approach_goal
	var goal := preferred
	if map.is_open(preferred) and not map.route(unit.position, preferred).is_empty():
		if taken.has(preferred) and taken[preferred] != unit:
			return economy.standby(unit, preferred, taken)
	else:
		goal = map.reachable_contact(cells, unit.position, taken.keys(), areas)
		if goal == RtsEconomy.MISSING and not taken.is_empty():
			# Distinguish a temporarily full site from a sealed one.
			var busy := map.reachable_contact(cells, unit.position, [], areas)
			if busy != RtsEconomy.MISSING:
				return economy.standby(unit, busy, taken)
	unit.work_retry_at = 0.0
	if goal != RtsEconomy.MISSING:
		taken[goal] = unit
		unit.approach_area = cells
		unit.approach_goal = goal
	return goal


func _complete_walk(unit: RtsUnit, result: RtsUnit.Walk) -> void:
	if result == RtsUnit.Walk.BLOCKED:
		blocked(unit)
	elif result == RtsUnit.Walk.ARRIVED:
		unit.finish_order()


func blocked(unit: RtsUnit) -> void:
	unit.finish_order()
	if unit.side == 0:
		notice.emit("前方不可通行，请换一个目标或先打开通路。")


func _tick_structures(delta: float, local_jobs_only := false) -> void:
	for item in structures:
		if item.destroyed:
			continue
		var builders := mini(3, int(economy.builders.get(item, 0)))
		var work: float = delta * [0.0, 1.0, 1.6, 2.0][builders]
		var was_complete := item.is_complete()
		if economy.work_hp.has(item):
			item.health = minf(float(item.data.hp), item.health + economy.work_hp[item])
			if not was_complete:
				item.progress = item.health / float(item.data.hp)
				item._update_visuals()
		if not was_complete:
			if item.is_complete() or (builders > 0 and item.advance_work(work)):
				structure_completed.emit(item)
				if item.side == 0:
					notice.emit("%s已完工。" % item.data.label)
					flash(item.map_index, item.position + Vector3.UP, Color("#ffe3a2"), 0.55)
			continue
		if builders > 0 and item.health < item.data.hp:
			# Local repair rate follows construction time, including its cooperation cap.
			var seconds := float(item.data.get("seconds", 60.0))
			item.health = minf(item.data.hp, item.health + work * item.data.hp / seconds)
		if item.chimney != null:
			item.advance_kiln(delta, item.facility_running())
		if item.kind == "farm" and not item.plots.is_empty():
			economy.retire_plots(item)
		if item.farm_water != null:
			item.farm_water.advance(delta, item.facility_running(), item.reserved_jobs.is_empty())
		if item.is_barracks():
			barracks.advance(item, delta)
			continue
		if item.kind == "shipyard":
			navy.advance(item)
			continue
		if item.kind == "stable":
			Stable.advance(self, item)
			continue
		if item.kind == "arsenal":
			Arsenal.advance(self, item, delta)
			continue
		if item.kind == "office":
			combat.tick_capture(item, delta)
		if local_jobs_only:
			continue
		if item.kind != "arch" or item.queue.is_empty() or worker_count() >= population_limit():
			continue
		var head := item.queue[0]
		if not head.started:
			var cost: Dictionary = config.units.worker.cost
			if not pay(item.map_index, cost):
				continue
			head.cost = cost
			head.started = true
		head.remaining -= delta
		if head.remaining <= 0.0:
			item.queue.pop_front()
			var opening := item.entrance
			var spawn := _spawn_point(item)
			if opening != null:
				spawn = opening.model_to_world * Vector3(0.095, 0.022, 0)
			var unit := spawn_unit(head.kind, item.side, item.map_index, spawn)
			if opening != null:
				var outside := opening.model_to_world * Vector3(-0.661, 0, 0)
				command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, item.map_index, outside), false, item.side)
			unit_ready.emit(unit)
			if item.repeat_recruit:
				recruit(item)
			_send_to_rally(item, unit, opening != null)


func _send_to_rally(item: RtsStructure, unit: RtsUnit, queued := false) -> void:
	if not item.rally.is_finite():
		return
	var index := item.map_index
	var target := item.rally_target
	if is_instance_valid(target) and target is WoodSource:
		if target.remaining <= 0:
			target = economy._nearest_source(unit, target.resource_kind, target.position)
			item.rally_target = target
		if target != null:
			item.rally = target.position
			command(unit, RtsOrder.new(RtsOrder.Kind.GATHER, index, target.position, target, target.resource_kind), queued, item.side)
			return
	elif is_instance_valid(target) and target is RtsStructure:
		if target.is_complete() and target.side == item.side and target.data.has("trains"):
			var train := RtsOrder.new(RtsOrder.Kind.TRAIN, index, target.position, target, target.data.trains)
			if command(unit, train, queued, item.side):
				return
		elif target.is_complete() and target.side == item.side and target.kind in ["farm", "workshop"]:
			var job := RtsOrder.Kind.FARM if target.kind == "farm" else RtsOrder.Kind.WORKSHOP
			if command(unit, RtsOrder.new(job, index, target.position, target), queued, item.side):
				return
			# A full facility keeps its rally, but this arrival waits on an open tile nearby.
		else:
			item.rally_target = null
	if item.kind != "arch":
		command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, index, item.rally), queued, item.side)
		return
	send_to_rally_point(unit, item.rally, queued, item.side)


func send_to_rally_point(unit: RtsUnit, rally: Vector3, queued: bool, side: int, leaving_gate := false) -> void:
	var slot := rally_slot(unit, rally, 1, leaving_gate)
	if slot == RecruitSearch.MISSING:
		notice.emit("集结点附近没有可通行的空地。")
		return
	var point := maps[unit.map_index].cell_center(slot) if queued else rally
	if command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, unit.map_index, point), queued, side) and not queued:
		unit.approach_goal = slot


func rally_slot(unit: RtsUnit, rally: Vector3, first_radius := 1, leaving_gate := false) -> Vector2i:
	# The shared flag or gate is one point. Reserve a reachable tile per arrival.
	var index := unit.map_index
	var region := maps[index]
	var reserved: Dictionary[Vector2i, bool] = {}
	for other in units:
		if other == unit or other.map_index != index or not other.alive or other.indoors or other.in_training:
			continue
		reserved[region.world_to_cell(other.position)] = true
		if other.approach_goal != RecruitSearch.MISSING:
			reserved[other.approach_goal] = true
		elif not other.orders.is_empty() and other.orders.back().kind == RtsOrder.Kind.MOVE and other.orders.back().map_index == index:
			reserved[region.world_to_cell(other.orders.back().point)] = true
	var origin := region.playable_cells.position
	var eligible := func(local: Vector2i) -> bool:
		var cell := origin + local
		return not reserved.has(cell) and region.is_open(cell) and not region.route(unit.position, cell).is_empty()
	# A defender approaching an occupied flag from the gate should join
	# the near edge, without trying to squeeze through the waiting squad.
	if leaving_gate:
		var nearest := RecruitSearch.MISSING
		var distance := INF
		var center := region.world_to_cell(rally)
		for y in range(-1, 2):
			for x in range(-1, 2):
				var cell := center + Vector2i(x, y)
				var d := cell.distance_squared_to(region.world_to_cell(unit.position))
				if d < distance and eligible.call(cell - origin):
					nearest = cell
					distance = d
		if nearest != RecruitSearch.MISSING:
			return nearest
	var slot := RecruitSearch.find_cell(region.playable_cells.size, region.world_to_cell(rally) - origin, eligible, first_radius, 10)
	return slot if slot == RecruitSearch.MISSING else slot + origin


func _spawn_point(item: RtsStructure) -> Vector3:
	var region := maps[item.map_index]
	var fallback := item.position + Vector3(0, 0, 12)
	return region.cell_center(region.interaction_cell(item.occupied, fallback))


func destroy_structure(item: RtsStructure) -> void:
	if item.destroyed:
		return
	if item.is_barracks():
		barracks.evacuate(item)
	if item.kind == "elite_barracks":
		for source in structures:
			if source.rally_target == item:
				source.rally_target = null
				source.rally = source.default_rally
	item.queue.clear()
	item.repeat_recruit = false
	item.rally_target = null
	for worker: RtsUnit in item.reserved_jobs.keys():
		worker.finish_order()
	item.destroyed = true
	item.hide()
	_release_structure_space(item)
	flash(item.map_index, item.position + Vector3.UP, Color("#c3a180"), 0.9)
	notice.emit("%s已移除，通行区域已更新。" % item.data.label)


func _release_structure_space(item: RtsStructure) -> void:
	for plot: Dictionary in item.plots:
		maps[item.map_index].reserve_plot(plot.cells, -1)
		if plot.job == "meat":
			maps[item.map_index].occupy(plot.cells.grow(-1), -1)
	var region := maps[item.map_index]
	if item.preview_access_bounds.has_area():
		region.change_preview_access(item.entrance, item.preview_access_bounds, -1)
		for unit in units:
			if unit.map_index == item.map_index and item.preview_access_bounds.has_point(region.world_to_cell(unit.position)):
				unit.position = region.surface_position(unit.position)
	else:
		if item.areas.is_empty():
			region.occupy(item.occupied, -1, item.entrance)
		else:
			change_site(item.map_index, item.areas, -1)


func flash(index: int, position: Vector3, color: Color, duration: float) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.18
	mesh.height = 0.36
	_effect(index, position, position + Vector3.UP * 0.9, color, duration, mesh)


func arrow(index: int, origin: Vector3, target: Vector3, duration: float,
		bolt := false, heavy := false, rise := 0.0) -> void:
	if index != active_map:
		return
	if bolt:
		var shaft := CrossbowFX.bolt()
		if heavy:
			shaft.scale = Vector3(1.65, 1.65, 3.0)
		_animate_effect(index, shaft, origin, target, duration, rise)
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.045, 0.045, 0.62)
	_effect(index, origin, target, Color("#f4d9a3"), duration, mesh, rise)


func stone(index: int, origin: Vector3, target: Vector3, duration: float, rise: float, fiery := false) -> void:
	if index != active_map:
		return
	var mesh := SphereMesh.new()
	mesh.radial_segments = 7
	mesh.rings = 3
	mesh.radius = 0.154
	mesh.height = 0.265
	var rock := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#ff912e") if fiery else Color("#91806b")
	if fiery:
		material.emission_enabled = true
		material.emission = Color("#ff4a0c")
		material.emission_energy_multiplier = 2.4
		rock.scale = Vector3.ONE * 1.3
	material.roughness = 1.0
	rock.mesh = mesh
	rock.material_override = material
	_animate_effect(index, rock, origin, target, duration, rise)


func bolt_impact(index: int, point: Vector3) -> void:
	if index == active_map:
		_animate_effect(index, CrossbowFX.impact(), point, point, 0.48)


func _effect(index: int, start: Vector3, target: Vector3, color: Color, duration: float, mesh: Mesh, rise := 0.0) -> void:
	if index != active_map:
		return
	var node := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	node.mesh = mesh
	node.material_override = material
	_animate_effect(index, node, start, target, duration, rise)


func _animate_effect(index: int, node: Node3D, start: Vector3, target: Vector3, duration: float, rise := 0.0) -> void:
	node.position = start
	maps[index].add_child(node)
	if start != target and absf((target - start).normalized().dot(Vector3.UP)) < 0.97:
		node.look_at(target)
	_effects.append({"node": node, "start": start, "end": target, "left": duration, "duration": duration, "rise": rise})


func _tick_effects(delta: float) -> void:
	for i in range(_effects.size() - 1, -1, -1):
		var effect: Dictionary = _effects[i]
		effect.left -= delta
		if effect.left <= 0.0:
			effect.node.queue_free()
			_effects.remove_at(i)
		else:
			var progress := 1.0 - float(effect.left) / float(effect.duration)
			effect.node.position = effect.start.lerp(effect.end, progress)
			if effect.rise > 0.0:
				effect.node.position.y += 4.0 * effect.rise * progress * (1.0 - progress)
				var tangent: Vector3 = effect.end - effect.start
				tangent.y += 4.0 * effect.rise * (1.0 - 2.0 * progress)
				if tangent.x * tangent.x + tangent.z * tangent.z > 0.001:
					effect.node.look_at(effect.node.global_position + tangent)
			if effect.node is CrossbowFX or effect.node is SkillCast.Sigil:
				effect.node.advance(progress)


func _point(pair: Array) -> Vector3:
	return Vector3(float(pair[0]), 0, float(pair[1]))


func _size(definition: Dictionary) -> Vector2i:
	return Vector2i(int(definition.footprint[0]), int(definition.footprint[1]))
