class_name RtsMatch
extends Control

signal notice(message: String)
signal ended(victory: bool)
signal structure_completed(building: RtsStructure)
signal unit_ready(unit: RtsUnit)
## Optional lobby animation between map loads. Scene previews initialize synchronously.
var loading_step: Callable

const CITY_COLORS := [Color("#72bce4"), Color("#db806c"), Color("#90b871"), Color("#d6b069")]
const CityConnections := preload("res://scripts/rts/map/city_connections.gd")
const SkirmishRegion := preload("res://scripts/rts/map/skirmish_region.gd")
const SimCity := preload("res://scripts/sim/sim_city.gd")
const RecruitSearch := preload("res://scripts/rts/map/opening_workers.gd")
const AcademyResearch := preload("res://scripts/rts/economy/academy_research.gd")
const RECRUIT_LIMIT := 10
const MAP_SCENE := preload("res://scenes/maps/skirmish_region.tscn")
@export_file("*.json") var mission_file := "res://data/mvp/mission.json"

@export var opening_seed := 0

var config: Dictionary
var passages: CityConnections
var _opening_random := RandomNumberGenerator.new()
var maps: Array[SkirmishRegion] = []
var views: Array[SubViewportContainer] = []
var units: Array[RtsUnit] = []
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
var research: AcademyResearch
var combat: RtsCombat
var _effects: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	economy = RtsEconomy.new(self)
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
		for n in 5:
			var worker := spawn_unit("worker", side, index, arch.position + Vector3(n - 2, 0, 6))
			if nearest_tree != null:
				command(worker, RtsOrder.new(RtsOrder.Kind.GATHER, index, nearest_tree.position, nearest_tree, "wood"), false, side)
		var offset := -2
		var guards := ["swordsman", "spearman", "archer"]
		if config.has("skirmish"):
			# Provisional local difficulty. High uses the six-unit computer opening sequence.
			guards = ["spearman", "archer", "swordsman", "archer", "archer", "archer"].slice(0, 2 + 2 * config.skirmish.difficulty)
		for kind in guards:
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


func advance(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	economy.builders.clear()
	combat.claimants.clear()
	combat.tick_arrows(delta)
	for unit in units:
		if unit.alive and not unit.in_training:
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
			maps[item.map_index].observe(item.position, item.data.get("sight", 26 if item.kind in ["arch", "office"] else 8))
	for unit in units:
		if unit.side == 0 and unit.alive and not unit.in_training and not unit.indoors:
			maps[unit.map_index].observe(unit.position, unit.sight_radius())
	for map in maps:
		map.refresh_overview()
	for unit in units:
		if unit.side > 0 and unit.alive:
			var position_to_check := unit.interior.position if is_instance_valid(unit.interior) else unit.position
			unit.visible = maps[unit.map_index].can_see(position_to_check)
	for item in structures:
		if item.side != 0 and not item.destroyed:
			item.visible = maps[item.map_index].is_explored(item.position)


func _tick_city(delta: float) -> void:
	_growth_time += delta
	if _growth_time >= 7.2:
		_growth_time -= 7.2
		var pop_state := {"population": residents, "morale": morale, "floor": 1000, "ceiling": 80000}
		SimCity.step_state(pop_state, {"type": "POP-R004"})
		residents = int(pop_state["population"])
		for item in structures:
			if item.kind == "village" and item.side >= 0:
				var fluctuation := randi_range(-1, 1) * 3
				item.villagers = clampi(item.villagers + 2 * (50 - item.tax_rate - fluctuation), 500, 40000)
	_tax_time += delta
	if _tax_time >= 50.0:
		_tax_time -= 50.0
		for entry in tax_ledger():
			treasury += int(entry.amount)
		morale = clampi(morale + 4, 0, 100)


func tax_ledger() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for item in structures:
		if item.destroyed or item.side != 0 or (item != home and item.kind != "village"):
			continue
		var city := item == home
		var population := residents if city else item.villagers
		var rate := tax_rate if city else item.tax_rate
		var row := {"population": population, "rate": rate, "taxBase": 50 if city else 0,
				"ownerKind": 0, "tax": 0, "lastRate": rate}
		SimCity.step_state(row, {"type": "ECON-R002"})
		var entry := {"item": item, "name": config.maps[0].label if city else "村庄",
				"population": population, "rate": rate, "amount": row.tax}
		if city:
			entries.push_front(entry)
		else:
			entries.append(entry)
	return entries


func can_view(index: int) -> bool:
	if index < 0 or index >= maps.size():
		return false
	if index == 0 or index == 1:
		return true
	for city: Dictionary in passages.cities:
		if city.map == index:
			return maps[1].is_explored(city.center)
	return false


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
	var origin := cam.project_ray_origin(screen)
	var direction := cam.project_ray_normal(screen)
	var depth := -origin.y / direction.y
	for i in 5:
		var sample := region.ground_position(origin + direction * depth)
		depth = (sample.y - origin.y) / direction.y
	return region.building_floor_hit(origin, direction, region.ground_position(origin + direction * depth))


func unit_count(side := 0) -> int:
	var count := 0
	for unit in units:
		if unit.alive and unit.side == side:
			count += 1
	return count


func worker_count() -> int:
	var count := 0
	for unit in units:
		if unit.alive and unit.side == 0 and unit.kind == "worker":
			count += 1
	return count


func can_pay(index: int, cost: Dictionary) -> bool:
	for key: String in cost:
		var available := treasury if key == "gold" else stocks[index].count(key)
		if available < int(cost[key]):
			return false
	return true


func pay(index: int, cost: Dictionary) -> bool:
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
		if key == "gold":
			treasury += amount
		else:
			stocks[index].add(key, amount)


func population_limit() -> int:
	var houses := 0
	for item in structures:
		if item.side == 0 and item.kind in ["house", "house_alt"] and item.is_complete():
			houses += 1
	var cap_state := {
		"hasBase": first_building("arch", 0, 0) != null,
		"baseWeight": int(config.base_population),
		"contributor": houses,
		"perWeight": int(config.house_capacity),
		"capacity": 0,
	}
	SimCity.step_state(cap_state, {"type": "POP-R003"})
	return int(cap_state["capacity"])


func is_idle(unit: RtsUnit) -> bool:
	return unit.alive and unit.side == 0 and unit.kind == "worker" and not unit.in_training and unit.orders.is_empty()


func command(unit: RtsUnit, order: RtsOrder, queue_order := false, side := 0) -> bool:
	if finished or not unit.alive or unit.side != side or unit.in_training:
		return false
	if order.map_index < 0 or order.map_index >= maps.size() or not order.point.is_finite():
		return false
	if order.kind in [RtsOrder.Kind.GATHER, RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP, RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR, RtsOrder.Kind.TRAIN,
			RtsOrder.Kind.LOAD_FOOD, RtsOrder.Kind.UNLOAD_FOOD, RtsOrder.Kind.RETURN_MATERIAL] and unit.kind != "worker":
		return false
	if order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE, RtsOrder.Kind.ATTACK_MOVE] and float(unit.data.damage) <= 0:
		return false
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


func worker_can_build(kind: String) -> bool:
	return kind in ["house", "barracks", "spear_barracks", "bow_barracks", "farm", "workshop", "warehouse", "market"]


func site_available(kind: String, map_index: int, point: Vector3) -> bool:
	if not config.buildings.has(kind) or not worker_can_build(kind):
		return false
	if map_index != 0 or not point.is_finite():
		return false
	var map := maps[map_index]
	if not map.is_explored(point):
		return false
	for area in build_areas(kind, map_index, point):
		if not map.is_free(area):
			return false
		if obstructs_passage(map_index, area):
			return false
		for unit in units:
			if unit.alive and not unit.in_training and unit.map_index == map_index and area.has_point(map.world_to_cell(unit.position)):
				return false
	return true


func obstructs_passage(map_index: int, area: Rect2i) -> bool:
	for link: Dictionary in passages.links:
		if int(link.from) == map_index and area.grow(2).has_point(maps[map_index].world_to_cell(link.entry)):
			return true
	return false


func can_build(kind: String, map_index: int, point: Vector3) -> bool:
	return site_available(kind, map_index, point) and can_pay(map_index, config.buildings[kind].cost)


func change_site(index: int, areas: Array[Rect2i], change: int) -> void:
	for area in areas:
		maps[index].occupy(area, change)


func build(kind: String, map_index: int, point: Vector3, workers: Array[RtsUnit], queue_order := false) -> RtsStructure:
	var qualified: Array[RtsUnit] = []
	for unit in workers:
		if unit.alive and unit.side == 0 and unit.kind == "worker" and not unit.in_training:
			qualified.append(unit)
	if finished or paused or qualified.is_empty() or not can_build(kind, map_index, point):
		notice.emit("无法放置：检查木材、道路、占地和民夫。")
		return null
	var map := maps[map_index]
	var location := map.cell_center(map.world_to_cell(point))
	var cells := build_bounds(kind, map_index, location)
	var areas := build_areas(kind, map_index, location)
	change_site(map_index, areas, 1)
	var origin := qualified[0].position
	if qualified[0].map_index != map_index:
		var approach_link := _choose_gate(qualified[0], map_index, location)
		if approach_link.is_empty():
			change_site(map_index, areas, -1)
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
	item.repeat_recruit = false
	var job: Dictionary = item.queue.pop_back()
	refund(item.map_index, job.cost)
	_release_trainee(item, job.unit as RtsUnit)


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
	return item


func spawn_unit(kind: String, side: int, index: int, point: Vector3) -> RtsUnit:
	var region := maps[index]
	var unit := RtsUnit.new()
	unit.configure(kind, side, index, config.units[kind])
	if side == 0 and research != null:
		unit.research = research
	if side > 0 and config.has("skirmish"):
		unit.set_team_color(city_color(index))
	unit.position = _arrival_position(region, index, point, unit)
	region.add_child(unit)
	units.append(unit)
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
	return maps[active_map].world_city_at(cam.project_ray_origin(screen), cam.project_ray_normal(screen))


func city_color(index: int) -> Color:
	for item in structures:
		if item.kind == "office" and item.map_index == index and not item.destroyed and item.side >= 0:
			if item.side == 0:
				return team_color
			if config.has("skirmish"):
				var palette := preload("res://scripts/rts/map/skirmish_maps.gd").COLORS
				return Color(palette[(config.skirmish.color + item.side) % palette.size()])
			return CITY_COLORS[item.side % CITY_COLORS.size()]
	return Color("#b7afa1")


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
		if maps[index].is_explored(city.center) and _flat_distance(city.center, point) < CityConnections.CITY_RADIUS:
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
	unit.cooldown = maxf(0.0, unit.cooldown - delta)
	if not unit.orders.is_empty() and unit.orders[0].map_index != unit.map_index:
		_travel(unit, unit.orders[0], delta)
		return
	if unit.orders.is_empty():
		if unit.kind == "worker" or not combat.opportunistic_attack(unit, delta):
			unit.intent = "闲置"
			unit.play("idle")
		return
	var order := unit.orders[0]
	match order.kind:
		RtsOrder.Kind.MOVE, RtsOrder.Kind.ATTACK_MOVE:
			if order.kind == RtsOrder.Kind.ATTACK_MOVE and combat.opportunistic_attack(unit, delta):
				return
			var map := maps[unit.map_index]
			unit.intent = "行军"
			_complete_walk(unit, unit.walk(map, map.nearest_open(order.point, unit.position), delta))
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
		var step: int = link.to
		if unit.map_index == 0 and step == CityConnections.FIELD and unit.side == 0 and unit.kind != "worker" and first_expedition < 0:
			first_expedition = elapsed
			notice.emit("首支部队已抵达战区。")
		unit.map_index = step
		var next_map := maps[step]
		unit.reparent(next_map, false)
		unit.position = _arrival_position(next_map, step, link.exit, unit)
		order.travel_link = {}
		unit.reset_path()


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
					if other != traveler and other.alive and not other.in_training and other.map_index == index and map.world_to_cell(other.position) == cell:
						taken = true
						break
				if not taken:
					return map.cell_center(cell)
	return map.cell_center(map.nearest_open(center, center))


func approach(unit: RtsUnit, cells: Rect2i, delta: float, areas: Array[Rect2i] = []) -> bool:
	var map := maps[unit.map_index]
	var goal := work_position(unit, cells, areas)
	if goal == Vector2i(-1, -1):
		blocked(unit)
		return false
	var result := unit.walk(map, goal, delta)
	if result == RtsUnit.Walk.BLOCKED:
		blocked(unit)
	return result == RtsUnit.Walk.ARRIVED


func work_position(unit: RtsUnit, cells: Rect2i, areas: Array[Rect2i] = []) -> Vector2i:
	var map := maps[unit.map_index]
	if unit.approach_area == cells and map.is_open(unit.approach_goal):
		return unit.approach_goal
	var used: Array[Vector2i] = []
	for other in units:
		if other != unit and other.alive and not other.in_training and other.map_index == unit.map_index and other.approach_area == cells:
			used.append(other.approach_goal)
	var goal := map.reachable_contact(cells, unit.position, used, areas)
	if goal == Vector2i(-1, -1) and not used.is_empty():
		goal = map.reachable_contact(cells, unit.position, [], areas)
	if goal != Vector2i(-1, -1):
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
		if local_jobs_only and not item.data.has("trains"):
			continue
		if item.kind == "office":
			combat.tick_capture(item, delta)
		elif item.kind == "village":
			combat.tick_village(item, delta)
		if not item.queue.is_empty():
			var head: Dictionary = item.queue[0]
			if item.kind == "arch":
				if worker_count() >= population_limit():
					continue
				if not head.started:
					var cost: Dictionary = config.units.worker.cost
					if not pay(item.map_index, cost):
						continue
					head.cost = cost
					head.started = true
			item.queue[0].remaining -= delta
			if float(item.queue[0].remaining) <= 0.0:
				var job: Dictionary = item.queue.pop_front()
				var unit := job.unit as RtsUnit
				if unit == null:
					var opening := item.entrance
					var spawn := _spawn_point(item)
					if item.kind == "arch" and opening != null:
						spawn = opening.model_to_world * Vector3(0.095, 0.022, 0)
					unit = spawn_unit(job.kind, item.side, item.map_index, spawn)
					if item.kind == "arch" and opening != null:
						var outside := opening.model_to_world * Vector3(-0.661, 0, 0)
						command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, item.map_index, outside), false, item.side)
				else:
					unit.change_role(job.kind, config.units[job.kind])
					_release_trainee(item, unit)
				unit_ready.emit(unit)
				if item.kind == "arch" and item.repeat_recruit:
					recruit(item)
				_send_to_rally(item, unit, item.kind == "arch" and item.entrance != null)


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
		if target.is_complete() and target.side == item.side and target.kind in ["farm", "workshop"]:
			var job := RtsOrder.Kind.FARM if target.kind == "farm" else RtsOrder.Kind.WORKSHOP
			if command(unit, RtsOrder.new(job, index, target.position, target), queued, item.side):
				return
			# A full facility keeps its rally, but this arrival waits on an open tile nearby.
		else:
			item.rally_target = null
	if item.kind != "arch":
		command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, index, item.rally), queued, item.side)
		return
	# The stored flag is one point. Reserve a separate reachable tile for each arrival.
	var region := maps[index]
	var reserved: Dictionary[Vector2i, bool] = {}
	for other in units:
		if other == unit or other.map_index != index or not other.alive or other.indoors or other.in_training:
			continue
		reserved[region.world_to_cell(other.position)] = true
		if not other.orders.is_empty() and other.orders.back().kind == RtsOrder.Kind.MOVE:
			reserved[other.approach_goal if other.approach_goal != RecruitSearch.MISSING else region.world_to_cell(other.orders.back().point)] = true
	var origin := region.playable_cells.position
	var eligible := func(local: Vector2i) -> bool:
		var cell := origin + local
		return not reserved.has(cell) and region.is_open(cell) and not region.route(unit.position, cell).is_empty()
	var slot := RecruitSearch.find_cell(region.playable_cells.size, region.world_to_cell(item.rally) - origin, eligible, 1, 10)
	if slot == RecruitSearch.MISSING:
		notice.emit("集结点附近没有可通行的空地。")
		return
	slot += origin
	var point := region.cell_center(slot) if queued else item.rally
	if command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, index, point), queued, item.side) and not queued:
		unit.approach_goal = slot


func _spawn_point(item: RtsStructure) -> Vector3:
	var region := maps[item.map_index]
	var fallback := item.position + Vector3(0, 0, 12)
	return region.cell_center(region.interaction_cell(item.occupied, fallback))


func _release_trainee(item: RtsStructure, unit: RtsUnit) -> void:
	if unit == null or not unit.alive:
		return
	unit.in_training = false
	unit.clear_interior_visual()
	unit.position = _spawn_point(item)
	unit.reset_path()
	unit.show()


func destroy_structure(item: RtsStructure) -> void:
	if item.destroyed:
		return
	for job in item.queue:
		_release_trainee(item, job.get("unit") as RtsUnit)
	item.queue.clear()
	item.repeat_recruit = false
	item.rally_target = null
	for worker: RtsUnit in item.reserved_jobs.keys():
		worker.finish_order()
	item.destroyed = true
	item.hide()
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
	flash(item.map_index, item.position + Vector3.UP, Color("#c3a180"), 0.9)
	notice.emit("%s已移除，通行区域已更新。" % item.data.label)


func flash(index: int, position: Vector3, color: Color, duration: float) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.18
	mesh.height = 0.36
	_effect(index, position, position + Vector3.UP * 0.9, color, duration, mesh)


func arrow(index: int, origin: Vector3, target: Vector3, duration: float) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.045, 0.045, 0.62)
	_effect(index, origin, target, Color("#f4d9a3"), duration, mesh)


func _effect(index: int, start: Vector3, target: Vector3, color: Color, duration: float, mesh: Mesh) -> void:
	if index != active_map:
		return
	var node := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	node.mesh = mesh
	node.material_override = material
	node.position = start
	maps[index].add_child(node)
	if absf((target - start).normalized().dot(Vector3.UP)) < 0.97:
		node.look_at(target)
	_effects.append({"node": node, "start": start, "end": target, "left": duration, "duration": duration})


func _tick_effects(delta: float) -> void:
	for i in range(_effects.size() - 1, -1, -1):
		var effect: Dictionary = _effects[i]
		effect.left -= delta
		if effect.left <= 0.0:
			effect.node.queue_free()
			_effects.remove_at(i)
		else:
			effect.node.position = effect.start.lerp(effect.end, 1.0 - effect.left / effect.duration)


func _point(pair: Array) -> Vector3:
	return Vector3(float(pair[0]), 0, float(pair[1]))


func _size(definition: Dictionary) -> Vector2i:
	return Vector2i(int(definition.footprint[0]), int(definition.footprint[1]))
