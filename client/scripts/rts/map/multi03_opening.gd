extends RtsMatch
## Local simulation with separate manual inspection controls.

signal order_accepted(unit: RtsUnit)
signal placement_rejected
signal gate_toggled(index: int)
signal initialized

var skirmish: Dictionary = {}
var loading := false

const Opening := preload("res://scripts/rts/map/opening_workers.gd")
const Troops := preload("res://scripts/rts/map/opening_troops.gd")
const Start := preload("res://scripts/rts/map/skirmish_start.gd")
const Harvest := preload("res://scripts/rts/map/harvest_step.gd")
const Clock := preload("res://scripts/rts/map/worker_clock.gd")
var clock := Clock.new()
var _last_draw_ms := -1
const STEP_SECONDS := Harvest.STEP_SECONDS # 4 wood in 60 frames at 24 fps. Recruitment ~6 s / 250.
const BuildingOcclusion := preload("res://scripts/rts/map/multi03_occlusion.gd")
const ConstructionRules := preload("res://scripts/rts/buildings/construction_rules.gd")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const MerchantVisit := preload("res://scripts/rts/map/merchant_visit.gd")
const SimMath := preload("res://scripts/sim/sim_math.gd")
const MineReserves := preload("res://scripts/rts/map/mine_reserves.gd")
const SimGrid := preload("res://scripts/sim/sim_grid.gd")
const GRID := "res://data/mvp/multi03.json"
const OBJECTS := "res://data/mvp/multi03_objects.json"
const ORIGINS := "res://data/mvp/model_mask_origins.json"
const BUILD_KINDS := ["barracks", "spear_barracks", "bow_barracks", "warehouse",
		"academy", "house", "inn", "stable", "market", "workshop", "temple", "farm",
		"elite_barracks", "arsenal", "shipyard", "house_alt"]
const TRAINING := {"barracks": "swordsman", "spear_barracks": "spearman", "bow_barracks": "archer"}
const STORES := ["grain", "meat", "wood", "iron", "food", "wine"]
# Keep one projected tile between rows at the opening camera's 30° pitch.
const WORKER_SLOTS := [Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, 3), Vector2i(-1, -1), Vector2i(-1, 1)]

## Scenario display value until public order has its own simulation rule.
@export_range(0, 100) var public_order := 77
@export_range(0, 2) var city_level := 0
@export_range(0, 2) var resource_level := 0
## When true (default in live play), city population/tax and arch recruitment advance automatically.
@export var auto_economy := true
## Reproducible input for this single city. Upstream original session seed and phase unknown.
@export var fixture_rng_state := 1
@export var fixed_mine_reserves := false
var _mine_reserves: MineReserves
var random_state: int
var _recruit_warning := ""
var _warning_until := 0.0
var opening_trace: Array[Dictionary] = []
var mask_origins: Dictionary
@export var occlusion_reveal_enabled := true:
	set(value):
		occlusion_reveal_enabled = value
		if _occlusion != null:
			_occlusion.enabled = value
var _occlusion: BuildingOcclusion
var _city_gates: Dictionary[int, CityGate] = {}
var _visits: Dictionary[RtsStructure, MerchantVisit] = {}


func _ready() -> void:
	structure_completed.connect(_welcome_merchants)
	loading = true
	await super._ready()
	_connect_gates()
	_occlusion = BuildingOcclusion.new()
	_occlusion.enabled = occlusion_reveal_enabled
	add_child(_occlusion)
	loading = false
	initialized.emit()


func set_occlusion_reveal_enabled(value: bool) -> void:
	occlusion_reveal_enabled = value


func _draw_sample() -> int:
	var step := SimMath.rng_step(random_state)
	random_state = int(step["seed_state"])
	return int(step["value"])


func _load_layouts() -> Array:
	for stats: Dictionary in config.units.values():
		stats.multi03_occlusion = true
		stats.team_color = team_color
	mask_origins = JSON.parse_string(FileAccess.get_file_as_string(ORIGINS))
	for kind: String in config.buildings:
		var definition: Dictionary = config.buildings[kind]
		var profile: Dictionary = config.profiles[definition.model_id]
		definition.rows = profile.geometry.mask_rows
		if kind in BUILD_KINDS:
			definition.seconds = ceili((float(definition.hp) - 10.0) / 50.0) * 26 * STEP_SECONDS
			definition.staged_construction = true
		definition.class_index = profile.class_index
	for kind: String in TRAINING:
		config.buildings[kind].trains = TRAINING[kind]
		config.units[TRAINING[kind]].seconds = 20
	config.units.worker.worker_hud = true
	config.buildings.office.sight = 17
	config.buildings.arch.sight = 19
	config.units.worker.speed = 3.0
	config.harvest_step_seconds = STEP_SECONDS
	config.facility_capacity = 5
	random_state = fixture_rng_state
	var start := SimGrid.skirmish_opening_params(city_level, resource_level, _draw_sample())
	config.starting_gold = start.gold
	config.starting_residents = start.residents
	config.starting_stock = {}
	for store: String in STORES:
		config.starting_stock[store] = start.store_each
	morale = start.morale
	tax_rate = start.tax
	config.base_population = 8
	config.house_capacity = 8
	if not skirmish.is_empty():
		research = AcademyResearch.new(self, int(skirmish.get("tech", 0)))
		return preload("res://scripts/rts/map/skirmish_maps.gd").configure(config, skirmish)
	return _fixture_layouts()


func _fixture_layouts() -> Array:
	var layouts: Array = JSON.parse_string(FileAccess.get_file_as_string(GRID))
	var city: Dictionary = layouts[0]
	city.source_objects = JSON.parse_string(FileAccess.get_file_as_string(OBJECTS))
	config.scenario_name = "Multi03"
	config.maps = [{"label": "阆中", "center": [92.5, 40.0], "camera_size": 18.75, "yaw": 0.0, "pitch": 30.0,
			"terrain_directory": "res://scenes/maps/langzhong_cells"}]
	var extra_maps := [["multi03_128(4)", "城外战场"], ["small08_hefei_128", "合肥"],
			["small21_mianzhu_128", "绵竹"], ["small28_wanchen2_128", "宛城"]]
	for i in extra_maps.size():
		var layout: Dictionary = layouts[i + 1]
		var stem: String = extra_maps[i][0]
		layout.ground_cache = "res://.godot/%s-ground.png" % stem
		layout.source_objects = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/%s_objects.json" % stem))
		config.maps.append({"label": extra_maps[i][1], "center": layout.get("office", [64, 64]),
				"camera_size": 44, "yaw": 0.0, "pitch": 30.0, "terrain_directory": ""})
	config.cities = []
	config.setup = []
	for kind: String in ["office", "arch"]:
		var cell: Array = city[kind]
		config.setup.append({"kind": kind, "map": 0, "side": 0, "at": [cell[0] + 0.5, cell[1] + 0.5]})
	for i in range(2, layouts.size()):
		for kind: String in ["office", "arch"]:
			var cell: Array = layouts[i][kind]
			config.setup.append({"map": i, "kind": kind, "side": -1, "at": [cell[0]+0.5, cell[1]+0.5]})
	return layouts


# Marker slot order follows the level's four interior map slots.
const SLOT_TO_MAP := [2, 0, 3, 4]

func _load_map(index: int, definition: Dictionary, layout: Dictionary) -> void:
	# The original session's RNG phase is unknown. Clone the opening seed only,
	# so the deposit draws never advance city placement or population rolls.
	if index == 0:
		_mine_reserves = MineReserves.new(_opening_random.seed, fixed_mine_reserves)
	layout.mine_reserves = _mine_reserves
	# The direct Multi03 inspection scene keeps unowned interiors visible.
	layout.scouting = index in [0, CityConnections.FIELD] if skirmish.is_empty() else skirmish.fog
	if index == CityConnections.FIELD:
		for row: Array in layout.cities:
			var city_index: int = SLOT_TO_MAP[int(row[2])] if skirmish.is_empty() else int(row[2])
			passages.cities.append({"map": city_index, "center": Vector3(row[0]+0.5, 0, row[1]+0.5),
					"label": config.maps[city_index].label, "yaw": 0.0})
		for city: Dictionary in passages.cities:
			if city.map == 0:
				var edge: int = layout.ground.size()
				# The lower HUD covers part of the field, so the south needs less margin.
				var north := 17 if skirmish.is_empty() else 24
				definition.center = [clampf(city.center.x, 19, edge - 19), clampf(city.center.z, north, edge - 17)]
	super._load_map(index, definition, layout)
	if not skirmish.is_empty():
		maps[index].get_node("CameraRig").zoom_min = 11.0
	if layout.scouting or not skirmish.is_empty():
		# The overhead orthographic camera sits well beyond the near cascades.
		var sun: DirectionalLight3D = maps[index].get_node("Sun")
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.rotation_degrees = Vector3(-49, -58, 0)
		sun.shadow_bias = 0.025
		sun.shadow_normal_bias = 0.5
		sun.shadow_blur = 0.45


func _connect_gates() -> void:
	var field := maps[CityConnections.FIELD]
	for city: Dictionary in passages.cities:
		var interior := maps[int(city.map)]
		for placement in interior.placements.get_children():
			var visual := placement.get_node_or_null("Gate") as CityGate
			if visual != null:
				_city_gates[int(city.map)] = visual
				break
		var gate: Array = interior.layout.gates[0]
		var at := Vector3(gate[0]+0.5, 0, gate[1]+0.5)
		# These gates are connected after the base match reveals known exits.
		if skirmish.is_empty() or city.map == 0:
			interior.reveal(at, 8)
		var inner := interior.cell_center(interior.nearest_open(at, _point(interior.layout.office)))
		# Arrival is a presentation choice outside the city's recovered model mask.
		var model: Dictionary = field.layout.source_objects.models["MODEL-048"]
		var outer_point: Vector3 = city.center + Vector3.BACK * (model.mask_rows.size() + int(model.mask_origin[1]) - int(model.anchor[1]))
		var outer := field.cell_center(field.nearest_open(outer_point, city.center))
		var key := "multi03-%d" % city.map
		passages._add_link(city.map, CityConnections.FIELD, inner, outer, key, city.label)
		passages._add_link(CityConnections.FIELD, city.map, outer, inner, key, city.label)
		passages.edges[city.map].append({"point": at, "axis": Vector3.BACK, "terrain":"road", "field":false, "label":"城门 · 出城"})
	_update_exploration()


func city_gate(index: int) -> CityGate:
	return _city_gates.get(index)


func toggle_city_gate(index: int) -> void:
	var gate := city_gate(index)
	if gate != null and not paused and not finished:
		gate.set_open(not gate.is_open)
		gate_toggled.emit(index)
		notice.emit("城门已打开。" if gate.is_open else "城门已关闭。")


func _travel_gate_is_closed(from: int, destination: int) -> bool:
	var gate := city_gate(destination if from == CityConnections.FIELD else from)
	return gate != null and not gate.is_open


func _travel(unit: RtsUnit, order: RtsOrder, delta: float, preview_speed := -1.0) -> void:
	if _travel_gate_is_closed(unit.map_index, order.map_index):
		unit.intent = "等待开门"
		unit.play("idle")
		return
	super._travel(unit, order, delta, preview_speed)


func can_view(index: int) -> bool:
	return index >= 0 and index < maps.size()


func spawn_structure(kind: String, side: int, index: int, point: Vector3, complete := true) -> RtsStructure:
	var region := maps[index]
	var definition: Dictionary = config.buildings[kind]
	var structure := RtsStructure.new()
	structure.configure(kind, side, index, definition, complete)
	if not complete:
		structure.health = 10.0
		structure.progress = structure.health / float(definition.hp)
	structure.position = region.ground_position(point)
	structure.occupied = build_bounds(kind, index, point)
	var center := Vector2(structure.occupied.position) + Vector2(structure.occupied.size) * 0.5
	var shift := Vector3(center.x - point.x, 0, center.y - point.z)
	structure._model.position += shift
	if structure._foundation != null:
		structure._foundation.position += shift
	structure.areas = build_areas(kind, index, point)
	if kind in BUILD_KINDS or kind == "village":
		change_site(index, structure.areas, 1)
	definition.height = structure._mesh_bounds(structure._model, Transform3D.IDENTITY).end.y
	if side == 0 and research != null:
		_refresh_building_stats(structure)
	region.add_child(structure)
	if kind in ["office", "arch"]:
		# These floors describe the displayed GLB. Keep the original mask and search coordinates independent.
		structure.open_entrance()
		var visual := structure._mesh_bounds(structure._model, structure.transform)
		var low := region.world_to_cell(visual.position) - Vector2i.ONE
		var high := region.world_to_cell(visual.end) + Vector2i(2, 2)
		structure.preview_access_bounds = Rect2i(low, high - low)
		region.change_preview_access(structure.entrance, structure.preview_access_bounds, 1)
	structures.append(structure)
	if not skirmish.is_empty() and side >= 0:
		structure.apply_faction(city_color(index))
	if complete:
		_welcome_merchants(structure)
	return structure


func _refresh_building_stats(item: RtsStructure) -> void:
	# 42dc90 and 42dd30. Keep the original definition shared with
	# previews and other players unchanged.
	var base: Dictionary = config.buildings[item.kind]
	var hp_bonus := research.modifier(9) if item.side == 0 else 0
	var sight_bonus := research.modifier(8) if item.side == 0 else 0
	var previous := int(item.data.hp)
	var sight := int(base.get("sight", 8)) + sight_bonus
	if previous == int(base.hp) + hp_bonus and sight == int(item.data.get("sight", 8)):
		return
	item.data = base.duplicate()
	item.data.sight = sight
	if previous != int(base.hp) + hp_bonus:
		var stats := RtsStructure.SimRules.building_refresh_hp(previous, int(item.health), int(base.hp), int(base.class_index), hp_bonus)
		item.health = stats.current
		item.data.hp = stats.max
	else:
		item.data.hp = previous


func _welcome_merchants(market: RtsStructure) -> void:
	if market.kind != "market" or market.side != 0 or _visits.has(market):
		return
	var visit := MerchantVisit.new()
	visit.setup(market, maps[market.map_index], config.profiles)
	_visits[market] = visit


func destroy_structure(item: RtsStructure) -> void:
	if _visits.has(item):
		_visits[item].queue_free()
		_visits.erase(item)
	super.destroy_structure(item)


func _spawn_starting_units() -> void:
	var region := maps[0]
	var gate := first_building("arch", 0, 0)
	var arch := region.world_to_cell(gate.position)
	var office := region.world_to_cell(home.position)
	var occupied: Dictionary[Vector2i, bool] = {}
	var eligible := func(cell: Vector2i) -> bool: return region.is_open_without_preview_walls(cell) and not occupied.has(cell)
	var search := func(center: Vector2i) -> Vector2i:
		return Opening.find_cell(region.playable_cells.size, center, eligible)
	var origin := Opening.search_center(arch, office)
	var create_worker := func(cell: Vector2i) -> void:
		# Preserve the recovered search sequence separately from the staggered 3D formation.
		var slot: Vector2i = origin + WORKER_SLOTS[occupied.size()]
		var worker := spawn_unit("worker", 0, 0, region.cell_center(slot if region.is_open(slot) else cell))
		worker.rotation_degrees.y = [118, 55, 162, -38, -155][occupied.size()]
		worker.set_meta("spawn_search_cell", cell)
		occupied[cell] = true
	Opening.populate(true, arch, office, search, create_worker)
	# Keep the marker clear of the five starting workers.
	var muster := region.cell_center(Opening.search_center(arch, office) + Vector2i(-2, 2))
	gate.rally = region.cell_center(region.nearest_open(muster, gate.position))
	gate.default_rally = gate.rally
	# The original queries dynamic flags 2 and 4. The map preview supplies its walkable cells.
	var search_troop := func(_map: int, center: Vector2i, _flag: int) -> Vector2i: return search.call(center)
	var create_troop := func(entry: Dictionary) -> void:
		var kind: String = entry.unit_kind
		if kind == "general":
			var id := "MODEL-%03d" % int(entry.model_id)
			var profile: Dictionary = config.profiles[id]
			config.units[kind] = {"model_id": id, "label": entry.label, "multi03_occlusion": true, "team_color": team_color,
					"model": profile.get("character_asset", ""), "hp": profile.hp,
					"display_scale": profile.get("display_scale", 1.0)}
			if not skirmish.is_empty():
				config.units[kind].merge(config.commander_stats)
		var unit := spawn_unit(kind, 0, 0, region.cell_center(entry.cell))
		unit.set_meta("spawn_search_cell", entry.cell)
		unit.set_meta("person_id", entry.person_id)
		if kind == "general" and unit._model.skeleton != null and skirmish.is_empty():
			var nameplate := Label3D.new()
			nameplate.text = unit.data.label
			nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			nameplate.font_size = 32
			nameplate.pixel_size = 0.019
			nameplate.position.y = 2.4 * unit.display_scale
			unit.add_child(nameplate)
		occupied[entry.cell] = true
	opening_trace = Troops.populate([{"map": 0, "side": 0, "office": office, "computer": false}],
			search_troop, create_troop, _draw_sample)


func _physics_process(delta: float) -> void:
	if clock.profile == Clock.Profile.RECORDING:
		super._physics_process(delta)


func _process(_delta: float) -> void:
	if clock.profile == Clock.Profile.RECORDING or not is_physics_processing() or loading or paused or finished:
		_last_draw_ms = -1
		return
	var now := Time.get_ticks_msec()
	var elapsed_ms := 0 if _last_draw_ms < 0 else now - _last_draw_ms
	_last_draw_ms = now
	if clock.take_frame(elapsed_ms * 0.001 * speed):
		advance(STEP_SECONDS)


func advance(delta: float) -> void:
	if paused or finished:
		return
	for i in clock.steps(delta):
		_advance_step(STEP_SECONDS)


func _advance_step(delta: float) -> void:
	elapsed += delta
	if research != null:
		var revision := research.revision
		research.advance(delta)
		if revision != research.revision:
			for unit in units:
				if unit.side == 0 and unit.alive:
					unit.refresh_research()
			for item in structures:
				if item.side == 0 and not item.destroyed:
					_refresh_building_stats(item)
	economy.advance_work_clock()
	_tick_effects(delta)
	if not skirmish.is_empty():
		combat.tick_arrows(delta)
		combat.send_scouts()
	for unit in units:
		if not unit.alive or unit.in_training:
			continue
		if not skirmish.is_empty() and unit.kind != "worker" and (unit.map_index == CityConnections.FIELD or not unit.orders.is_empty()):
			_tick_unit(unit, delta)
			continue
		if unit.orders.is_empty():
			if unit.kind == "worker" and unit.visible:
				unit.advance_worker_motion(delta)
			continue
		var order := unit.orders[0]
		var movement_speed := float(unit.data.get("speed", 4.0))
		if order.map_index != unit.map_index:
			_travel(unit, order, delta, movement_speed)
		elif order.kind in [RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR]:
			economy.build_work(unit, order, delta)
		elif order.kind in [RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP]:
			economy.facility(unit, order, delta)
		elif order.kind == RtsOrder.Kind.TRAIN:
			if unit.cargo_material > 0:
				economy._deliver(unit, delta)
			else:
				economy.train(unit, order, delta)
				if unit.in_training:
					unit.orders.clear()
		elif order.kind == RtsOrder.Kind.MOVE:
			unit.intent = "移动"
			var region := maps[unit.map_index]
			if unit.approach_goal == Opening.MISSING:
				unit.approach_goal = region.nearest_open(order.point, unit.position)
			var result := unit.walk(region, unit.approach_goal, delta, movement_speed)
			if result != RtsUnit.Walk.MOVING:
				unit.finish_order()
		elif order.kind == RtsOrder.Kind.GATHER and order.option in ["wood", "iron"]:
			economy.gather(unit, order, delta)
		elif order.kind == RtsOrder.Kind.GATHER and unit.intent != "采集步进":
			var target := order.target as WoodSource
			if not is_instance_valid(target) or target.remaining <= 0:
				unit.finish_order()
				continue
			if unit.cargo_material > 0 and unit.material_kind != target.resource_kind:
				unit.finish_order()
				unit.intent = "待交回"
				continue
			var region := maps[unit.map_index]
			if unit.approach_goal == Opening.MISSING:
				unit.approach_goal = region.reachable_contact(target.work_area(region), unit.position)
			if unit.approach_goal == Opening.MISSING:
				unit.finish_order()
				continue
			var result := unit.walk(region, unit.approach_goal, delta, movement_speed)
			if result == RtsUnit.Walk.ARRIVED:
				unit.intent = "采集步进"
				unit.play("idle")
			elif result == RtsUnit.Walk.BLOCKED:
				unit.finish_order()
		elif order.kind == RtsOrder.Kind.RETURN_MATERIAL:
			economy._deliver(unit, delta)
		if unit.kind == "worker":
			unit.advance_worker_motion(delta)
	_tick_structures(delta, true)
	if not skirmish.is_empty():
		for site in structures:
			if site.kind == "village" and not site.destroyed:
				var previous := site.side
				combat.tick_village(site, delta)
				if site.side != previous:
					_refresh_building_stats(site)
					site.apply_faction(city_color(0 if site.side == 0 else site.side + 1))
	for visit: MerchantVisit in _visits.values():
		visit.step(delta)
	_tick_exploration(delta)
	if auto_economy:
		_tick_city(delta)
		for item in structures:
			if item.kind == "arch" and item.side == 0 and not item.destroyed and not item.queue.is_empty():
				step_recruit(item)


func _reachable_work_cell(region: RtsRegion, origin: Vector3, contact: Vector2i, gather: bool) -> Vector2i:
	var candidates: Array[Vector2i] = []
	var radius := 1 if gather else 4
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			if (gather and x == 0 and y == 0) or (not gather and absi(x) + absi(y) >= 5):
				continue
			var cell := contact + Vector2i(x, y)
			if region.is_open(cell):
				candidates.append(cell)
	var start := region.world_to_cell(origin)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if not gather and contact.distance_squared_to(a) != contact.distance_squared_to(b):
			return contact.distance_squared_to(a) < contact.distance_squared_to(b)
		return start.distance_squared_to(a) < start.distance_squared_to(b))
	for cell in candidates:
		if not region.route(origin, cell).is_empty():
			return cell
	return Opening.MISSING


func command(unit: RtsUnit, order: RtsOrder, queued := false, side := 0) -> bool:
	if paused or finished or not unit.alive or unit.side != side:
		return false
	if not skirmish.is_empty() and unit.kind != "worker" and order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE, RtsOrder.Kind.ATTACK_MOVE]:
		if order.map_index != CityConnections.FIELD or _travel_gate_is_closed(unit.map_index, order.map_index):
			return false
		if order.target is RtsStructure and order.target.kind != "village":
			return false
		if not super.command(unit, order, queued, side):
			return false
		order_accepted.emit(unit)
		return true
	if order.kind not in [RtsOrder.Kind.MOVE, RtsOrder.Kind.RETURN_MATERIAL] and order.map_index != unit.map_index:
		return false
	var workplace: RtsStructure
	if order.kind in [RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR, RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP, RtsOrder.Kind.TRAIN]:
		var item := order.target as RtsStructure
		if unit.kind != "worker" or not is_instance_valid(item) or item.destroyed or item.side != side or item.map_index != order.map_index:
			return false
		if order.kind == RtsOrder.Kind.BUILD:
			if item.is_complete() or item.kind not in BUILD_KINDS:
				return false
		elif not item.is_complete():
			return false
		elif order.kind == RtsOrder.Kind.REPAIR:
			if item.health >= item.data.hp:
				return false
		elif order.kind == RtsOrder.Kind.TRAIN:
			if not TRAINING.has(item.kind) or TRAINING[item.kind] != order.option:
				return false
		elif item.kind != ("farm" if order.kind == RtsOrder.Kind.FARM else "workshop"):
			return false
		elif not skirmish.is_empty() and (not queued or unit.orders.is_empty()):
			# The opening video shows all five cards while workers are still walking in.
			if unit.assigned == item:
				return true
			if item.reserved_jobs.size() >= int(config.facility_capacity):
				notice.emit("%s的工位已满。" % item.data.label)
				return false
			workplace = item
	elif order.kind == RtsOrder.Kind.GATHER:
		var target := order.target as WoodSource
		if unit.kind != "worker" or not is_instance_valid(target) or target.remaining <= 0:
			return false
		if target.get_parent() != maps[unit.map_index].wood_sources:
			return false
		# Only the inspection scene exposes manual single-step extraction.
		if not skirmish.is_empty() or not order.option.is_empty():
			order.option = target.resource_kind
		if order.option.is_empty() and unit.cargo_material > 0 and unit.material_kind != target.resource_kind:
			notice.emit("先交回随身物资，再切换材料。")
			return false
	elif order.kind == RtsOrder.Kind.RETURN_MATERIAL:
		var depot := order.target as RtsStructure
		if unit.kind != "worker" or unit.cargo_material <= 0 or not is_instance_valid(depot):
			return false
		if depot.side != side or depot.map_index != unit.home_city or depot.map_index != order.map_index or depot.kind not in ["arch", "warehouse"] or not depot.is_complete():
			return false
	elif order.kind != RtsOrder.Kind.MOVE:
		notice.emit("此操作的原版调度尚待核实。")
		return false
	elif order.map_index != unit.map_index and _travel_gate_is_closed(unit.map_index, order.map_index):
		notice.emit("城门已关闭，开门后可通行。")
		return false
	if not super.command(unit, order, queued, side):
		return false
	if workplace != null:
		economy.reserve_job(workplace, unit)
	order_accepted.emit(unit)
	return true


func step_harvest(unit: RtsUnit, until_unit := false) -> void:
	if paused or unit.orders.is_empty() or unit.orders[0].kind != RtsOrder.Kind.GATHER or unit.intent != "采集步进":
		return
	var target := unit.orders[0].target as WoodSource
	if not is_instance_valid(target):
		unit.finish_order()
		return
	if unit.cargo_material >= unit.carry_capacity() or (unit.cargo_material > 0 and unit.material_kind != target.resource_kind):
		unit.finish_order()
		unit.intent = "待交回"
		return
	# The UI supplies one dispatch or repeats until the next item / state exit.
	var budget := Harvest.steps_per_item(target.resource_kind == "wood", unit.labor_level)
	if target.resource_kind == "wood":
		budget += target.felling_hits * Harvest.CUT_STEPS + 1
	for i in (budget if until_unit else 1):
		var before := unit.cargo_material
		var status := economy.extract_one_step(unit, target)
		if status not in ["working", "harvested"]:
			unit.finish_order()
			unit.intent = "待交回" if unit.cargo_material else ""
			break
		if unit.cargo_material > before:
			break


func build_bounds(kind: String, index: int, point: Vector3) -> Rect2i:
	var definition: Dictionary = config.buildings[kind]
	var offset: Array = mask_origins[definition.model_id]
	return Rect2i(maps[index].world_to_cell(point) + Vector2i(int(offset[0]), int(offset[1])), _size(definition))


# Contiguous marked runs keep empty corners available for nearby structures.
func build_areas(kind: String, index: int, point: Vector3) -> Array[Rect2i]:
	var origin := build_bounds(kind, index, point).position
	var rows: Array = config.buildings[kind].rows
	var areas: Array[Rect2i] = []
	for y in rows.size():
		var row: String = rows[y] + "."
		var start := -1
		for x in row.length():
			if row[x] != ".":
				if start < 0:
					start = x
			elif start >= 0:
				areas.append(Rect2i(origin + Vector2i(start, y), Vector2i(x - start, 1)))
				start = -1
	return areas


func worker_can_build(kind: String) -> bool:
	return kind in BUILD_KINDS and ConstructionRules.requirement(self, kind).is_empty()


func site_available(kind: String, index: int, point: Vector3) -> bool:
	if not super.site_available(kind, index, point):
		return false
	# Starting landmarks retain walkable entrances but reserve their building area.
	var bounds := build_bounds(kind, index, point)
	for item in structures:
		if item.destroyed or item.map_index != index or item.entrance == null or not item.occupied.intersects(bounds):
			continue
		for area in build_areas(kind, index, point):
			if item.covers(area):
				return false
	return true


func build(kind: String, index: int, point: Vector3, workers: Array[RtsUnit], queued := false) -> RtsStructure:
	if kind in BUILD_KINDS and not worker_can_build(kind):
		notice.emit("%s尚未解锁。需要%s。" % [config.buildings[kind].label, ConstructionRules.requirement(self, kind)])
		placement_rejected.emit()
		return null
	if kind in BUILD_KINDS and index == 0 and not can_pay(index, config.buildings[kind].cost):
		var cost: Dictionary = config.buildings[kind].cost
		var hint := "可通过赋税获得金钱。" if treasury < int(cost.get("gold", 0)) else "右键树木或铁矿可采集。"
		notice.emit("资源不足，无法建造%s。%s" % [config.buildings[kind].label, hint])
		placement_rejected.emit()
		return null
	var local := workers.filter(func(u: RtsUnit): return u.map_index == index)
	var site := super.build(kind, index, point, local, queued)
	if site == null:
		placement_rejected.emit()
	return site


func trade(kind: String, market: RtsStructure) -> void:
	if paused or finished or market.kind != "market" or not market.is_complete() or market.side != 0:
		return
	var price := 20
	if kind not in ["wood", "iron", "grain"] or not pay(market.map_index, {kind: price}):
		notice.emit("库存不足，无法交易。")
		return
	treasury += 10
	if _visits.has(market):
		_visits[market].sold()
	notice.emit("交易完成，获得 10 金钱。")


func step_population() -> void:
	var pop_state := {"population": residents, "morale": morale, "floor": 1000, "ceiling": 80000}
	SimCity.step_state(pop_state, {"type": "POP-R004"})
	residents = int(pop_state["population"])


func commit_tax(value: int) -> void:
	var tax_state := {"rate": tax_rate}
	SimCity.step_state(tax_state, {"type": "ECON-R001", "requested": value})
	tax_rate = int(tax_state["rate"])


func recruit(item: RtsStructure) -> bool:
	if finished or paused or item.side != 0 or item.kind != "arch" or not item.is_complete():
		return false
	var q_state := {"count": item.queue.size(), "accepted": false}
	SimCity.step_state(q_state, {"type": "PROD-R001"})
	if not bool(q_state["accepted"]):
		return false
	item.queue.append({"kind": "worker", "started": false, "progress": 0})
	return true


func cancel_job(item: RtsStructure) -> void:
	if item.kind in TRAINING and not paused:
		super.cancel_job(item)
		return
	if finished or paused or item.side != 0 or item.kind != "arch" or item.queue.is_empty():
		return
	item.repeat_recruit = false
	var head_active := bool(item.queue[0].started)
	var q_state := {"count": item.queue.size(), "active": head_active, "progress": int(item.queue[0].progress)}
	SimCity.step_state(q_state, {"type": "PROD-R002"})
	if item.queue.size() == 1 and head_active and not bool(q_state["active"]):
		refund(item.map_index, config.units.worker.cost)
	item.queue.pop_back()


func step_recruit(item: RtsStructure) -> void:
	if finished or paused or item.kind != "arch" or item.side != 0 or not item.is_complete() or item.queue.is_empty():
		return
	var job := item.queue[0]
	if not job.started:
		var full := worker_count() >= population_limit()
		if not full and pay(item.map_index, config.units.worker.cost):
			job.started = true
			_recruit_warning = ""
		elif not skirmish.is_empty():
			var reason := "民居不足。" if full else ("谷物不足。" if stocks[item.map_index].count("grain") < config.units.worker.cost.grain else "木材不足。")
			if reason != _recruit_warning or elapsed >= _warning_until:
				notice.emit("%s　%s" % [config.maps[item.map_index].label, reason])
				_recruit_warning = reason
				_warning_until = elapsed + 7.0
		return
	var prev_progress := int(job.progress)
	var r_state := {
		"used": worker_count(), "capacity": population_limit(), "ownerKind": 0,
		"speedParameter": 0, "fast": false, "progress": prev_progress,
		"active": true, "keepCount": item.repeat_recruit, "count": item.queue.size(),
	}
	SimCity.step_state(r_state, {"type": "PROD-R003", "delivery_succeeded": true})
	# A looping head completes without changing the queue length.
	if r_state["active"]:
		job.progress = int(r_state["progress"])
		return
	var region := maps[item.map_index]
	# Recruit delivery uses point 2 minus point 0. The five starting workers use point 8.
	var center := region.world_to_cell(item.position) + Vector2i(-2, -1)
	var cell := Opening.find_cell(region.playable_cells.size, center, _preview_eligible.bind(item.map_index), 1, 15)
	# The concrete Multi03 delivery consumes a completed job even if its search finds no cell.
	if int(r_state["count"]) < item.queue.size():
		item.queue.pop_front()
	else:
		job.started = false
		job.progress = 0
	if cell == Opening.MISSING:
		notice.emit("牌楼附近没有可供民夫出现的空地。")
		return
	var worker := spawn_unit("worker", item.side, item.map_index, region.cell_center(cell))
	worker.set_meta("spawn_search_cell", cell)
	unit_ready.emit(worker)
	_send_to_rally(item, worker)


func _preview_eligible(cell: Vector2i, index: int) -> bool:
	if not maps[index].is_open_without_preview_walls(cell):
		return false
	for unit in units:
		if unit.alive and unit.map_index == index and maps[index].world_to_cell(unit.position) == cell:
			return false
	return true
