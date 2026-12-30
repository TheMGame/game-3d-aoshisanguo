extends RtsMatch
## Local simulation with separate manual inspection controls.

signal order_accepted(unit: RtsUnit)
signal placement_rejected
signal gate_toggled(index: int)
signal city_entered(unit: RtsUnit)
signal initialized

const Opponents := preload("res://scripts/rts/match/skirmish_opponents.gd")
const PackHorses := preload("res://scripts/rts/economy/pack_horses.gd")
var opponents := Opponents.new()
var statues := preload("res://scripts/rts/economy/statue_repair.gd").new()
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
const GatePost := preload("res://scripts/rts/map/city_gate_post.gd")
const Market := preload("res://scripts/rts/economy/market.gd")
const MerchantVisit := preload("res://scripts/rts/map/merchant_visit.gd")
const TempleDisasters := preload("res://scripts/rts/economy/temple_disasters.gd")
const Calendar := preload("res://scripts/rts/economy/skirmish_calendar.gd")
const InnRecruitment := preload("res://scripts/rts/economy/inn_recruitment.gd")
const SimMath := preload("res://scripts/sim/sim_math.gd")
const MineReserves := preload("res://scripts/rts/map/mine_reserves.gd")
const SimGrid := preload("res://scripts/sim/sim_grid.gd")
const GRID := "res://data/mvp/multi03.json"
const OBJECTS := "res://data/mvp/multi03_objects.json"
const ORIGINS := "res://data/mvp/model_mask_origins.json"
const FOUNDATIONS := "res://data/mvp/building_footprints.json"
const BUILD_KINDS := ["barracks", "spear_barracks", "bow_barracks", "warehouse",
		"academy", "house", "inn", "stable", "market", "workshop", "temple", "farm",
		"elite_barracks", "arsenal", "shipyard", "house_alt"]
const TRAINING := {"barracks": "swordsman", "spear_barracks": "spearman", "bow_barracks": "archer"}
const Haul := preload("res://scripts/rts/economy/warehouse_transport.gd")
const STORES := Market.GOODS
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
var _gate_posts: Dictionary[int, GatePost] = {}
var exchange := Market.new()
var _visits: Dictionary[RtsStructure, MerchantVisit] = {}
var inns := InnRecruitment.new(self)
var _opening_requests: Dictionary[String, PackedStringArray] = {}
# Retain the shared scenes and material variants only for this match.
var _opening_assets: Array[Resource] = []


func _ready() -> void:
	ice.fired.connect(_ice_fired)
	ice.impacted.connect(_ice_impacted)
	temples.inns = inns
	structure_completed.connect(_welcome_merchants)
	structure_completed.connect(inns.on_completed)
	loading = true
	await super._ready()
	_prepare_opening_buildings()
	_connect_gates()
	if not skirmish.is_empty():
		statues.setup(self)
		opponents.setup(self)
	_occlusion = BuildingOcclusion.new()
	_occlusion.enabled = occlusion_reveal_enabled
	add_child(_occlusion)
	loading = false
	initialized.emit()


func _request_opening_buildings() -> void:
	# Overlap model and texture decoding with map creation. Ignore initial
	# affordability so gathering enough wood doesn't cause a first-use stall.
	for kind: String in ConstructionRules.PLANS:
		if not ConstructionRules.requirement(self, kind).is_empty():
			continue
		var paths := PackedStringArray()
		for stage in range(-1, RtsStructure.STAGE_COUNT):
			var path := RtsStructure.scene_path(config.buildings[kind], stage)
			if not ResourceLoader.exists(path, "PackedScene"):
				continue
			# The dummy renderer can lose texture RIDs when map generation and
			# the loader thread initialize them concurrently. Keep the same
			# warm-up set but decode it serially in headless simulations.
			if DisplayServer.get_name() == "headless" or ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
				paths.append(path)
		_opening_requests[kind] = paths


func _prepare_opening_buildings() -> void:
	for kind in _opening_requests:
		var ready_count := 0
		for path in _opening_requests[kind]:
			var scene := (ResourceLoader.load(path, "PackedScene") if DisplayServer.get_name() == "headless" \
					else ResourceLoader.load_threaded_get(path)) as PackedScene
			if scene != null:
				_opening_assets.append(scene)
				ready_count += 1
		if ready_count == RtsStructure.STAGE_COUNT + 1:
			_opening_assets.append_array(RtsStructure.prepare_construction(kind, config.buildings[kind]))
	_opening_requests.clear()


func set_occlusion_reveal_enabled(value: bool) -> void:
	occlusion_reveal_enabled = value


func _ice_fired(index: int, origin: Vector3, goal: Vector3, steps: int) -> void:
	_animate_effect(index, SkillCast.Sigil.crystal(), origin + Vector3.UP * 1.5,
			goal + Vector3.UP * 0.3, steps * STEP_SECONDS, 0.65)


func _ice_impacted(index: int, goal: Vector3) -> void:
	var point := goal + Vector3.UP * 0.12
	_animate_effect(index, SkillCast.Sigil.new(40, true), point, point, 0.8)


func _draw_sample() -> int:
	var step := SimMath.rng_step(random_state)
	random_state = int(step["seed_state"])
	return int(step["value"])


func _load_layouts() -> Array:
	for stats: Dictionary in config.units.values():
		stats.multi03_occlusion = true
		stats.team_color = team_color
	mask_origins = JSON.parse_string(FileAccess.get_file_as_string(ORIGINS))
	var foundations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FOUNDATIONS))
	for kind: String in config.buildings:
		var definition: Dictionary = config.buildings[kind]
		var profile: Dictionary = config.profiles[definition.model_id]
		var mask: Dictionary = foundations[kind]
		definition.foundation_runs = _mask_runs(mask.rows, Vector2i(mask.offset[0], mask.offset[1]))
		if kind in BUILD_KINDS:
			definition.seconds = ceili((float(definition.hp) - 10.0) / 50.0) * 26 * STEP_SECONDS
			definition.staged_construction = true
		definition.class_index = profile.class_index
	for kind: String in TRAINING:
		config.buildings[kind].trains = TRAINING[kind]
		config.units[TRAINING[kind]].seconds = barracks.TRAIN_SECONDS
	for kind: String in barracks.UPGRADE_GOLD:
		config.units[kind].seconds = barracks.UPGRADE_SECONDS
		config.units[kind].cost = {"gold": barracks.UPGRADE_GOLD[kind]}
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
	config.starting_tax = start.tax
	config.starting_stock = {}
	for store: String in STORES:
		config.starting_stock[store] = start.store_each
	morale = start.morale
	tax_rate = start.tax
	config.base_population = 8
	config.house_capacity = 8
	if not skirmish.is_empty():
		public_order = 80 # 6289EB -> 44EDC4 -> 450670.
		temples.fortune = temples.START_FORTUNE
		research = AcademyResearch.new(self, int(skirmish.get("tech", 0)))
		opponents.setup_factions(self, skirmish)
		_request_opening_buildings()
		var layouts := preload("res://scripts/rts/map/skirmish_maps.gd").configure(config, skirmish)
		skirmish = config.skirmish.duplicate(true)
		Arsenal.configure(self, team_color)
		navy.configure()
		config.units.horse = {"label": "马匹", "model_id": "MODEL-027", "hp": 90, "model": "warhorse", "speed": 3.0,
				"damage": 0, "period": 1.0, "range": 0.0, "multi03_occlusion": true}
		return layouts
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


func _field_exit(field: RtsRegion, center: Vector3, outer: Vector3) -> Vector3:
	# On the southern map edge the open strip below a city can be a dead end.
	# Keep the usual exit when it connects to any village, otherwise try the
	# other faces of the same marker. Never cross water to reach an objective.
	if skirmish.is_empty():
		return outer
	var destinations: Array[Vector2i] = []
	for site in structures:
		if site.kind == "village" and site.map_index == CityConnections.FIELD:
			for offset: Vector2i in site.data.contacts:
				var cell := field.world_to_cell(site.position) + offset
				if field.is_open(cell):
					destinations.append(cell)
					break
	for axis in [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD]:
		var point := outer
		if axis != Vector3.ZERO:
			var edge: Vector3 = center + axis * (CityConnections.CITY_RADIUS + 1)
			point = field.cell_center(field.nearest_open(edge, center))
		for destination in destinations:
			if not field.route(point, destination).is_empty():
				return point
	return outer


func _connect_gates() -> void:
	combat.gate_hit.connect(damage_gate)
	var field := maps[CityConnections.FIELD]
	for city: Dictionary in passages.cities:
		var interior := maps[int(city.map)]
		var gate: Array = interior.layout.gates[0]
		var at := Vector3(gate[0]+0.5, 0, gate[1]+0.5)
		# These gates are connected after the base match reveals known exits.
		if skirmish.is_empty() or city.map == 0:
			interior.reveal(at, 8)
		var inner := interior.cell_center(interior.nearest_open(at, _point(interior.layout.office)))
		var landing := inner
		# Keep the field waypoint on open ground just outside the marker's footprint.
		var model: Dictionary = field.layout.source_objects.models["MODEL-048"]
		var outer_point: Vector3 = city.center + Vector3.BACK * (model.mask_rows.size() + int(model.mask_origin[1]) - int(model.anchor[1]))
		var outer := field.cell_center(field.nearest_open(outer_point, city.center))
		outer = _field_exit(field, city.center, outer)
		for placement in interior.placements.get_children():
			var visual := placement.get_node_or_null("Gate") as CityGate
			if visual != null:
				var post := GatePost.new(self, visual, city.map, outer)
				_gate_posts[int(city.map)] = post
				var marker: Node3D = field.city_markers.get(city.map)
				if marker != null:
					# The world city's central roof ridge is 14.6 units above its origin.
					var art := preload("res://scripts/rts/map/wall_access_art.gd")
					post.battlements.banners.append(art.add_banner(marker, Vector3.UP * 14.45, city_color(city.map)))
				post.toggled.connect(gate_toggled.emit.bind(city.map))
				inner = post.inside
				landing = post.land_goal
				break
		var key := "multi03-%d" % city.map
		passages._add_link(city.map, CityConnections.FIELD, inner, outer, key, city.label)
		passages._add_link(CityConnections.FIELD, city.map, outer, landing, key, city.label)
		passages.edges[city.map].append({"point": at, "axis": Vector3.BACK, "terrain":"road", "field":false, "label":"城门"})
	_update_exploration()


func city_gate(index: int) -> CityGate:
	return _gate_posts[index].gate if _gate_posts.has(index) else null


func exit_at(index: int, point: Vector3) -> Dictionary:
	if index == CityConnections.FIELD:
		var entrance := super.exit_at(index, point)
		if not entrance.is_empty() and maps[index].is_explored(entrance.entry):
			return entrance
	elif _gate_posts.has(index) and _gate_posts[index].wall.is_exit(point):
		return _city_gate(index, CityConnections.FIELD, point)
	return {}


func _cross_gate(unit: RtsUnit, order: RtsOrder, step: int, arrival: Vector3) -> void:
	super._cross_gate(unit, order, step, arrival)
	if step != CityConnections.FIELD and unit.side == 0 and not order.gate_key.is_empty():
		_update_exploration()
		city_entered.emit(unit)


func _update_exploration() -> void:
	for post: GatePost in _gate_posts.values():
		var gate := post.gate
		if gate.side != 0:
			continue
		var sight := 8
		var watch := 0
		for defender in gate.garrison:
			sight = maxi(sight, defender.sight_radius())
			if defender.kind in GatePost.TowerGuard.MARKSMEN and defender.alive:
				watch = maxi(watch, defender.sight_radius())
		post.region.observe(gate.global_position, sight)
		if watch > 0 and not gate.broken:
			post.guard.observe(post.region, watch)
	super._update_exploration()


func can_control_gate(index: int) -> bool:
	var gate := city_gate(index)
	return gate != null and gate.side == 0 and not paused and not finished


func toggle_city_gate(index: int) -> bool:
	return can_control_gate(index) and _gate_posts[index].toggle_lock()


func set_gate_rally(index: int, point: Vector3) -> bool:
	return can_control_gate(index) and _gate_posts[index].set_rally(point)


func release_gate(index: int, members: Array[RtsUnit] = []) -> bool:
	return can_control_gate(index) and _gate_posts[index].release(members)


func damage_gate(index: int, amount: float) -> void:
	if not paused and not finished and _gate_posts.has(index):
		_gate_posts[index].damage(amount)


func obstructs_passage(index: int, area: Rect2i, blocked: Dictionary = {}) -> bool:
	var reserved := super.obstructs_passage(index, area, blocked)
	if _gate_posts.has(index) and _gate_posts[index].blocks_site(area, blocked):
		return true
	return reserved


func _travel(unit: RtsUnit, order: RtsOrder, delta: float, preview_speed := -1.0) -> void:
	var index := order.map_index if unit.map_index == CityConnections.FIELD else unit.map_index
	if not _gate_posts.has(index):
		super._travel(unit, order, delta, preview_speed)
		return
	if order.travel_link.is_empty():
		# Each city has one land link. Troops outside a closed wall can retreat
		# to the border without first finding a path to the inner gate.
		if unit.map_index == CityConnections.FIELD:
			order.travel_link = _choose_gate(unit, order.map_index, order.point, order.gate_key)
		else:
			order.travel_link = _city_gate(unit.map_index, CityConnections.FIELD, unit.position)
	if order.travel_link.is_empty():
		blocked(unit)
		return
	_gate_posts[index].travel(unit, order, delta, preview_speed)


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
	structure.model_bounds = structure._mesh_bounds(structure._model, Transform3D.IDENTITY)
	definition.height = structure.model_bounds.end.y
	if kind == "office" and not skirmish.is_empty():
		structure.local_order = public_order
	if research_for(side) != null:
		_refresh_building_stats(structure)
	region.add_child(structure)
	region.cover_foundation(structure.foundation_bounds(), 1)
	if kind in ["office", "arch"]:
		# Reserve the whole foundation for building, but keep the steps and doors walkable.
		structure.open_entrance()
		var visual := structure.transform * structure.model_bounds
		var low := region.world_to_cell(visual.position) - Vector2i.ONE
		var high := region.world_to_cell(visual.end) + Vector2i(2, 2)
		structure.preview_access_bounds = Rect2i(low, high - low)
		region.change_preview_access(structure.entrance, structure.preview_access_bounds, 1)
	structures.append(structure)
	if kind == "village" and side >= 0:
		set_village_owner(structure, side)
	elif not skirmish.is_empty() and side >= 0:
		structure.apply_faction(city_color(index))
	if complete:
		_welcome_merchants(structure)
		inns.on_completed(structure)
		barracks.on_completed(structure)
	return structure


func _transfer_city(court: RtsStructure, former: int) -> void:
	# Manual 7.11. The city stock stays in place. Troops retain their allegiance.
	var index := court.map_index
	var owner := court.side
	if former >= 0:
		temples.clear_affliction(index, 3)
		temples.clear_affliction(index, 4)
		temples.disasters.erase(index)
		temples.relief.erase(index)
		temples.bonuses.erase(index)
	court.visible = owner == 0 or maps[index].is_explored(court.position)
	if _gate_posts.has(index):
		var post: GatePost = _gate_posts[index]
		post.gate.rally = Vector3.INF
		post.release([])
		post.gate.side = owner
		post.battlements.refresh_banners()
		post.gate.locked = false
	if former < 0:
		court.villagers = int(config.starting_residents)
		court.local_morale = morale
	elif former > 0 and rival_factions.has(former) and not structures.any(
			func(s): return s.kind == "office" and s.side == former and s.is_complete()):
		rival_factions[former].offices.clear()
		research_for(former).officer = null
	for site in structures:
		if site.map_index != index or site.destroyed or site.side != former or site.kind in ["office", "village"]:
			continue
		if site.is_barracks():
			barracks.evacuate(site)
		if site.kind == "academy" and research_for(former) != null:
			research_for(former).cancel(site)
		if site.kind == "temple":
			temples.cancel(site)
		if _visits.has(site):
			# A neutral caravan can stay. The previous owner's orders cannot.
			_visits[site].buy.fill(0)
			_visits[site].sell.fill(0)
		site.queue.clear()
		site.repeat_recruit = false
		site.rally_target = null
		site.rally = site.default_rally
		site.side = owner
		site.visible = owner == 0 or maps[index].is_explored(site.position)
		site.apply_faction(faction_color(owner))
		if site.kind == "shipyard" and site.dock_cell != navy.NONE:
			navy.set_dock(site, site.dock_cell)
		if research != null:
			_refresh_building_stats(site)
		if site.is_complete():
			_welcome_merchants(site)
	for worker in units:
		if worker.map_index != index or worker.side != former or not worker.alive or worker.kind != "worker" or worker.aboard != null:
			continue
		worker.clear_orders()
		worker.side = owner
		worker.home_city = index
		worker.research = research_for(owner)
		worker.set_team_color(faction_color(owner))
		worker.visible = owner == 0 or maps[index].can_see(worker.position)
		if worker.mount != null:
			worker.mount.side = owner
			worker.mount.research = research_for(owner)
			worker.mount.set_team_color(faction_color(owner))
	court.apply_faction(faction_color(owner))
	if research != null:
		_refresh_building_stats(court)
	_update_exploration()


func set_village_owner(item: RtsStructure, owner: int) -> void:
	super.set_village_owner(item, owner)
	if research != null:
		_refresh_building_stats(item)


func _refresh_building_stats(item: RtsStructure) -> void:
	# 42dc90 and 42dd30. Keep the original definition shared with
	# previews and other players unchanged.
	var base: Dictionary = config.buildings[item.kind]
	var lab := research_for(item.side)
	var hp_bonus := lab.modifier(9) if lab != null else 0
	var sight_bonus := lab.modifier(8) if lab != null else 0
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
	if market.kind != "market" or _visits.has(market) or (market.side != 0 and not rival_factions.has(market.side)):
		return
	var visit := MerchantVisit.new()
	visit.setup(market, maps[market.map_index], config.profiles)
	_visits[market] = visit


func _release_structure_space(item: RtsStructure) -> void:
	if item.kind == "academy" and research_for(item.side) != null:
		research_for(item.side).cancel(item)
	if item.kind == "shipyard":
		navy.set_dock(item, navy.NONE)
	if item.kind in ["stable", "shipyard", "arsenal"]:
		for worker in item.reserved_jobs.keys():
			if is_instance_valid(worker):
				worker.clear_orders()
		item.queue.clear()
	if item.kind == "temple":
		temples.cancel(item)
	if item.kind == "inn":
		item.inn_guests.clear()
		item.set_inn_lit(false)
	maps[item.map_index].cover_foundation(item.foundation_bounds(), -1)
	if _visits.has(item):
		_visits[item].queue_free()
		_visits.erase(item)
	super._release_structure_space(item)


func _worker_cells(region: RtsRegion, arch: Vector2i, office: Vector2i, occupied: Dictionary) -> Array[Vector2i]:
	# SCENARIO-R001. All active cities use the same five searches. Reserve the
	# result before the next search and before requesting any military unit.
	var cells: Array[Vector2i] = []
	var eligible := func(cell: Vector2i) -> bool: return region.is_open_without_preview_walls(cell) and not occupied.has(cell)
	var search := func(center: Vector2i) -> Vector2i:
		return Opening.find_cell(region.playable_cells.size, center, eligible)
	var reserve := func(cell: Vector2i) -> void:
		occupied[cell] = true
		cells.append(cell)
	Opening.populate(true, arch, office, search, reserve)
	return cells


func _spawn_starting_units() -> void:
	var region := maps[0]
	var gate := first_building("arch", 0, 0)
	var arch := region.world_to_cell(gate.position) if gate != null else Opening.MISSING
	var office := region.world_to_cell(home.position) if home != null else Opening.MISSING
	var reserved := {0: {}}
	var cells := _worker_cells(region, arch, office, reserved[0])
	var origin := Opening.search_center(arch, office)
	for i in cells.size():
		var landing := cells[i]
		if skirmish.is_empty():
			# Retain the staggered formation for the standalone model preview.
			var slot: Vector2i = origin + WORKER_SLOTS[i]
			if region.is_open(slot):
				landing = slot
		var worker := spawn_unit("worker", 0, 0, region.cell_center(landing))
		worker.rotation_degrees.y = [118, 55, 162, -38, -155][i]
		worker.set_meta("spawn_search_cell", cells[i])
	if gate != null:
		var muster := region.cell_center(origin + Vector2i(-2, 2))
		gate.rally = region.cell_center(region.nearest_open(muster, gate.position))
		gate.default_rally = gate.rally
	# The original queries dynamic flags 2 and 4. The map preview supplies its walkable cells.
	var pool: Array = JSON.parse_string(FileAccess.get_file_as_string(Troops.POOL_PATH))
	config.generals = Troops.general_definitions(pool, config, team_color)
	var factions := [{"map": 0, "side": 0, "office": office, "computer": false}]
	var enemy_workers := {}
	for index in range(2, 2 + int(skirmish.get("ai", 0))):
		var court := first_building("office", index, index - 1)
		var post := first_building("arch", index, index - 1)
		var court_cell := maps[index].world_to_cell(court.position) if court != null else Opening.MISSING
		var arch_cell := maps[index].world_to_cell(post.position) if post != null else Opening.MISSING
		factions.append({"map": index, "side": index - 1, "computer": true, "office": court_cell})
		reserved[index] = {}
		enemy_workers[index] = _worker_cells(maps[index], arch_cell, court_cell, reserved[index])
	var search_troop := func(index: int, center: Vector2i, _flag: int) -> Vector2i:
		var open := func(cell: Vector2i) -> bool:
			return maps[index].is_open_without_preview_walls(cell) and not reserved[index].has(cell)
		return Opening.find_cell(maps[index].playable_cells.size, center, open)
	var reserve := func(entry: Dictionary) -> void:
		reserved[entry.map][entry.cell] = true
	opening_trace = Troops.populate(factions, search_troop, reserve, _draw_sample, pool)
	# Keep player unit indices stable for selection groups, independently of draw order.
	for faction: Dictionary in factions:
		for entry in opening_trace:
			if entry.status != "requested" or entry.side != faction.side:
				continue
			if entry.unit_kind == "general" and entry.side == 0:
				config.units.general = config.generals[entry.person_id]
			var point := maps[entry.map].cell_center(entry.cell)
			var unit := spawn_unit(entry.unit_kind, entry.side, entry.map, point, entry.person_id)
			unit.set_meta("spawn_search_cell", entry.cell)
			if skirmish.is_empty():
				unit.add_general_nameplate()
	# Keep existing unit indices stable. spawn_unit resolves 3D walls and collisions.
	for index: int in enemy_workers:
		for cell: Vector2i in enemy_workers[index]:
			var worker := spawn_unit("worker", index - 1, index, maps[index].cell_center(cell))
			worker.set_meta("spawn_search_cell", cell)
	inns.populate(opening_trace)
	combat.general_fallen.connect(temples.on_fallen)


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
		if finished or paused:
			break


func _advance_research(lab: AcademyResearch, delta: float) -> void:
	var revision := lab.revision
	lab.advance(delta)
	if revision == lab.revision:
		return
	for unit in units:
		if unit.side == lab.side and unit.alive:
			unit.refresh_research()
	for item in structures:
		if item.side == lab.side and not item.destroyed:
			_refresh_building_stats(item)


func _advance_step(delta: float) -> void:
	combat.claimants.clear()
	statues.reconcile()
	elapsed += delta
	var step := roundi(elapsed / STEP_SECONDS)
	statues.tick(step)
	if step % InnRecruitment.PERIOD == 0:
		inns.refresh(_draw_sample)
	if step % TempleDisasters.PERIOD == 0:
		TempleDisasters.advance(self, step, _draw_sample)
	temples.tick(step)
	if not skirmish.is_empty():
		barracks.advance_supply(step)
	if research != null:
		_advance_research(research, delta)
		for side in rival_factions:
			_advance_research(research_for(side), delta)
	economy.advance_work_clock()
	_tick_effects(delta)
	for post: GatePost in _gate_posts.values():
		post.advance(delta)
	if not skirmish.is_empty():
		combat.tick_arrows(delta)
		ice.advance(self)
		fields.advance(self)
		summons.advance(self)
		diplomacy.deliver(self, step)
		if finished:
			return
		if auto_economy:
			diplomacy.advance(self, step)
			preload("res://scripts/rts/match/military_ai.gd").advance(self, step)
			opponents.advance(self, step)
			preload("res://scripts/rts/combat/skill_tactics.gd").advance(self, step)
	_prepare_crowds()
	for unit in units:
		if not unit.alive:
			if unit.pack_leader != null:
				PackHorses.unbind(unit)
			if not unit.pack_horses.is_empty():
				PackHorses.release(unit)
			unit.advance_remains(elapsed)
			continue
		if not skirmish.is_empty() and (unit.kind == "general" or unit.commander != null or not unit.magic.effects.is_empty()):
			unit.magic.advance(unit, step)
		if unit.combat_xp > 0 and not skirmish.is_empty():
			if unit.advance_combat_level() and unit.side == 0:
				notice.emit("%s升至%d级。" % [unit.data.label, unit.combat_level])
		if unit.stone_pose != null and unit.stone_pose.rising > 0.0:
			statues.advance_lift(unit, delta)
			continue
		if unit.in_training or unit.garrison_gate != null or unit.aboard != null or unit.magic.locked():
			continue
		if unit.pack_leader != null:
			PackHorses.follow(self, unit, delta, _gate_posts.get(unit.map_index))
			continue
		if not unit.pack_horses.is_empty() and not unit.orders.is_empty() and unit.orders[0].kind not in [
				RtsOrder.Kind.MOVE, RtsOrder.Kind.RETURN_MATERIAL, RtsOrder.Kind.MOUNT]:
			PackHorses.release(unit)
		if not unit.magic.effects.is_empty() and SkillCast.ControlEffects.advance(self, unit, delta):
			continue
		if not unit.magic.pending.is_empty():
			SkillCast.advance(self, unit, delta)
			continue
		if unit.kind in RtsUnit.UTILITY and Siege.advance(self, unit, delta):
			continue
		if unit.is_ship():
			navy.sail(unit, delta)
			continue
		if not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.BOARD:
			var carrier := unit.orders[0].target as RtsUnit
			if is_instance_valid(carrier) and carrier.kind in RtsUnit.UTILITY:
				Siege.board(self, unit, carrier, delta)
			else:
				navy.board(unit, carrier, delta)
			unit.advance_worker_motion(delta)
			continue
		if unit.clearing_site != null:
			unit.advance_clearance(maps[unit.map_index], delta)
			continue
		if not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.HAUL:
			if not Haul.prepare(unit, unit.orders[0]):
				unit.finish_order()
				continue
		var post := _gate_posts.get(unit.map_index) as GatePost
		if not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.RETURN_MATERIAL and unit.orders[0].option == PackHorses.RETURN:
			PackHorses.deliver(self, unit, unit.orders[0], delta, post)
			unit.advance_worker_motion(delta)
			continue
		if post != null and unit.wall_lane >= 0:
			post.battlements.advance(unit, delta)
			continue
		if post != null and not unit.orders.is_empty() and unit.orders[0].map_index == unit.map_index:
			var local := unit.orders[0]
			if post.approach_gate(unit, local, delta):
				if unit.stone_pose != null:
					unit.advance_worker_motion(delta)
				continue
			if local.kind == RtsOrder.Kind.WALL:
				post.battlements.advance(unit, delta)
				continue
			if local.target is CityGate:
				post.execute(unit, local, delta)
				if unit.kind == "worker":
					unit.advance_worker_motion(delta)
				continue
		if not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.MOUNT:
			Stable.approach_mount(self, unit, unit.orders[0].target as RtsUnit, delta)
			unit.advance_worker_motion(delta)
			continue
		if not skirmish.is_empty() and unit.kind != "worker":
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
		elif order.kind == RtsOrder.Kind.STATUE:
			statues.advance(unit, order, delta)
		elif order.kind == RtsOrder.Kind.HAUL:
			Haul.advance(self, unit, order, delta)
		elif order.kind in [RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR]:
			economy.build_work(unit, order, delta)
		elif order.kind in [RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP]:
			if order.target is RtsStructure and order.target.kind in ["stable", "shipyard", "arsenal"]:
				economy.tend_yard(unit, order.target, delta)
			else:
				economy.facility(unit, order, delta)
		elif order.kind == RtsOrder.Kind.TRAIN:
			economy.train(unit, order, delta)
		elif order.kind == RtsOrder.Kind.MOVE:
			unit.intent = "移动"
			var region := maps[unit.map_index]
			if unit.approach_goal == Opening.MISSING:
				unit.approach_goal = region.nearest_open(order.point, unit.position)
			var destination := region.crowd.destination(unit, region, unit.approach_goal)
			var result := unit.walk(region, destination, delta, movement_speed)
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
	# 607026 runs after the level check, once at each weekly rollover.
	if not skirmish.is_empty() and step % InnRecruitment.PERIOD == 0:
		preload("res://scripts/rts/units/general_titles.gd").weekly(self)
		var credited: Array[RtsUnit] = []
		for side in range(rival_factions.size() + 1):
			for role in Office.values():
				var holder := appointed(role, side)
				if holder != null and holder not in credited:
					holder.gain_combat_xp(3)
					credited.append(holder)
	_tick_structures(delta, true)
	if step % Market.MONTH == Market.WEEK:
		exchange.dispatch(self, step)
	for market: RtsStructure in _visits:
		var visit := _visits[market]
		var was_here := visit.present()
		visit.step(delta)
		if market.side == 0 and visit.present():
			if not was_here:
				notice.emit("商队到达市场！")
			if visit.buy != Market.EMPTY or visit.sell != Market.EMPTY:
				exchange.settle(self, market, visit)
	_tick_exploration(delta)
	if auto_economy:
		_tick_city(delta, step)
		for item in structures:
			if item.kind == "arch" and not item.destroyed and not item.queue.is_empty():
				if item.side == 0 or opponents.cities.has(item.map_index):
					_step_recruit(item)


func _tick_city(delta: float, step := -1) -> void:
	if skirmish.is_empty() or step < 0:
		super._tick_city(delta, step)
	elif step % Calendar.DAY == 0:
		Calendar.advance(self, step, _draw_sample)
		opponents.sync_capitals(self)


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


func can_target_unit(unit: RtsUnit, target: RtsUnit) -> bool:
	if not super.can_target_unit(unit, target) or (unit.side == 0 and not target.visible):
		return false
	if target.map_index == CityConnections.FIELD:
		return (not target.is_ship() or unit.is_ship() or unit.kind in RtsUnit.RANGED) and target.aboard == null
	if unit.map_index != target.map_index:
		return false
	if unit.on_wall():
		return true
	if target.on_wall():
		return unit.kind in RtsUnit.RANGED
	# An open door lets the owner's troops pass. Until a breach, soldiers on
	# opposite sides of the city wall must not chase each other through it.
	var post := _gate_posts.get(unit.map_index) as GatePost
	return post == null or post.gate.broken or post.wall.is_exterior(unit.position) == post.wall.is_exterior(target.position)


func can_attack_at(unit: RtsUnit, index: int, enemy: RtsUnit = null) -> bool:
	if unit.summon_id == 35 or unit.magic.anchored() or unit.magic.controlled():
		return false
	if skirmish.is_empty() or unit.kind == "worker" or not unit.alive or unit.in_training \
			or unit.indoors or unit.garrison_gate != null or unit.data.get("damage", 0) <= 0:
		return false
	if index != CityConnections.FIELD and unit.map_index != index:
		return false
	return enemy == null or (enemy.map_index == index and can_target_unit(unit, enemy))


func can_abandon_work(unit: RtsUnit) -> bool:
	return not paused and not finished and is_instance_valid(unit) and unit.alive and unit.side == 0 \
			and unit.kind == "worker" and not unit.in_training and unit.garrison_gate == null \
			and (not unit.orders.is_empty() or unit.assigned != null or unit.cargo_material > 0 or unit.cargo_food > 0 or statues.count(unit) > 0)


func abandon_work(unit: RtsUnit) -> bool:
	if not can_abandon_work(unit):
		return false
	unit.clear_orders()
	statues.drop(unit)
	unit.discard_load()
	return true


func _issue(unit: RtsUnit, order: RtsOrder, queued: bool, side: int, workplace: RtsStructure = null) -> bool:
	if not super.command(unit, order, queued, side):
		return false
	# Rejected orders and queued follow-ups must not consume the current load.
	if unit.kind == "worker" and unit.orders[0] == order and (unit.cargo_material > 0 or unit.cargo_food > 0):
		if order.kind == RtsOrder.Kind.GATHER:
			if unit.material_kind != order.target.resource_kind:
				unit.discard_load()
		elif order.kind in [RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR, RtsOrder.Kind.TRAIN,
				RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP]:
			unit.discard_load()
	if unit.kind == "worker" and unit.orders[0] == order and unit.cargo_material == 0 and owns_city(unit.map_index) \
			and order.kind in [RtsOrder.Kind.GATHER, RtsOrder.Kind.BUILD, RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP, RtsOrder.Kind.HAUL]:
		unit.home_city = unit.map_index
	if workplace != null:
		economy.reserve_job(workplace, unit)
	order_accepted.emit(unit)
	return true


func command(unit: RtsUnit, order: RtsOrder, queued := false, side := 0) -> bool:
	if unit.magic.anchored() or unit.magic.controlled() or unit.magic.locked():
		return false
	if paused or finished or not unit.alive or unit.side != side or unit.garrison_gate != null:
		return false
	if unit.has_meta("riot_city"):
		if side == 0:
			notice.emit("民夫参与暴乱，祭孔可解除本城暴乱。")
		return false
	if unit.aboard != null or unit.deployed or unit.flight > 0:
		return false
	if unit.pack_leader != null:
		if order.kind != RtsOrder.Kind.MOVE or queued:
			return false
		if not _issue(unit, order, false, side):
			return false
		PackHorses.unbind(unit)
		return true
	if unit.is_ship():
		if order.map_index != CityConnections.FIELD or not order.point.is_finite():
			return false
		if order.kind == RtsOrder.Kind.MOVE:
			var cell := navy.anchor(unit, order.point)
			if cell == navy.NONE:
				notice.emit("请选择相连的水域或岸边。")
				return false
			order.point = maps[CityConnections.FIELD].cell_center(cell)
		elif order.kind != RtsOrder.Kind.ATTACK or not order.target is RtsUnit or order.target.map_index != unit.map_index or not can_target_unit(unit, order.target):
			return false
		return _issue(unit, order, queued, side)
	if order.kind == RtsOrder.Kind.STATUE:
		return statues.valid(unit, order) and _issue(unit, order, queued, side)
	if order.kind == RtsOrder.Kind.ATTACK_TRAP:
		if order.map_index != unit.map_index or not unit.on_ground() or not can_attack_at(unit, unit.map_index) \
				or not order.point.is_finite() or unit.summon_id >= 0:
			return false
		var region := maps[unit.map_index]
		var cell := region.world_to_cell(order.point)
		var trap := fields.trap_at(self, unit.map_index, cell, side)
		if trap.is_empty() or not trap.visible or not hostile(side, trap.side):
			return false
		order.point = region.cell_center(cell)
		order.option = str(trap.stamp)
		return _issue(unit, order, queued, side)
	if order.kind == RtsOrder.Kind.HAUL:
		return Haul.accepts(unit, order) and _issue(unit, order, queued, side)
	if order.kind == RtsOrder.Kind.BOARD:
		if order.map_index == unit.map_index and Siege.accepts(unit, order.target as RtsUnit):
			return _issue(unit, order, queued, side)
		if order.map_index != CityConnections.FIELD or not navy.boardable(unit, order.target as RtsUnit):
			return false
		return _issue(unit, order, queued, side)
	if order.kind == RtsOrder.Kind.MOUNT:
		if order.map_index != unit.map_index or not Stable.accepts(unit, order.target as RtsUnit):
			return false
		return _issue(unit, order, queued, side)
	if unit.mount != null and (order.kind in [RtsOrder.Kind.WALL, RtsOrder.Kind.TRAIN, RtsOrder.Kind.GARRISON] or order.target is CityGate):
		notice.emit("请先下马或解马。")
		return false
	if order.kind == RtsOrder.Kind.WALL:
		if order.target != null or not _gate_posts.has(order.map_index) or not _gate_posts[order.map_index].battlements.assign(unit, order):
			return false
		return _issue(unit, order, queued, side)
	if order.target is CityGate:
		if not _gate_posts.has(order.map_index) or not _gate_posts[order.map_index].accepts(unit, order):
			return false
		return _issue(unit, order, queued, side)
	if order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE, RtsOrder.Kind.ATTACK_MOVE, RtsOrder.Kind.PATROL]:
		if not can_attack_at(unit, order.map_index, order.target as RtsUnit):
			return false
		if order.kind == RtsOrder.Kind.ATTACK and order.target is MerchantVisit:
			if unit.map_index != order.map_index or order.target.map_index != order.map_index or not order.target.attackable() \
					or not _visits.has(order.target.get_parent()) or not unit.on_ground() or unit.is_ship():
				return false
			return _issue(unit, order, queued, side)
		if order.target is RtsStructure and order.target.kind == "office":
			var court := order.target as RtsStructure
			if order.kind not in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE] or court.side == side or not court.is_complete() \
					or court.map_index != unit.map_index or court.map_index != order.map_index or court not in structures:
				return false
			if unit.kind in RtsUnit.ARTILLERY:
				if order.kind == RtsOrder.Kind.CAPTURE or RtsCombat._court_is_ready(court):
					return false
			elif not RtsCombat.can_take_village(unit) or unit.on_wall():
				return false
			return _issue(unit, order, queued, side)
		if order.kind == RtsOrder.Kind.ATTACK and order.target is RtsStructure and order.target.kind != "village":
			var building := order.target as RtsStructure
			if unit.kind not in RtsUnit.ARTILLERY or unit.map_index != building.map_index or order.map_index != building.map_index \
					or building.side < 0 or building.side == unit.side or building.destroyed or building not in structures:
				return false
			return _issue(unit, order, queued, side)
		if order.kind == RtsOrder.Kind.CAPTURE or order.target is RtsStructure:
			if order.map_index != CityConnections.FIELD or not order.target is RtsStructure or order.target.kind != "village":
				return false
		elif order.kind == RtsOrder.Kind.ATTACK and not order.target is RtsUnit:
			return false
		return _issue(unit, order, queued, side)
	if order.kind not in [RtsOrder.Kind.MOVE, RtsOrder.Kind.RETURN_MATERIAL] and order.map_index != unit.map_index:
		return false
	var workplace: RtsStructure
	if order.kind == RtsOrder.Kind.TRAIN:
		if unit.kind == "worker" and unit.cargo_material > 0 and (not queued or unit.orders.is_empty()) \
				and barracks.accepts(unit, order) and barracks.count(order.target, false) >= barracks.CAPACITY:
			notice.emit("训练队列已满。")
			return false
		return _issue(unit, order, queued, side)
	if order.kind in [RtsOrder.Kind.BUILD, RtsOrder.Kind.REPAIR, RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP]:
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
		elif item.kind not in (["farm"] if order.kind == RtsOrder.Kind.FARM else ["workshop", "stable", "shipyard", "arsenal"]):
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
	elif order.kind == RtsOrder.Kind.RETURN_MATERIAL:
		var depot := order.target as RtsStructure
		if unit.kind != "worker" or not is_instance_valid(depot):
			return false
		if depot.side != side or depot.map_index != unit.home_city or depot.map_index != order.map_index or depot.kind not in ["arch", "warehouse"] or not depot.is_complete():
			return false
		if PackHorses.loaded(unit) and depot.kind == "arch":
			order.option = PackHorses.RETURN
		elif unit.cargo_material <= 0:
			return false
	elif order.kind != RtsOrder.Kind.MOVE:
		notice.emit("此操作的原版调度尚待核实。")
		return false
	return _issue(unit, order, queued, side, workplace)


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


# The original anchor and fitting box still align the preview, stages and final mesh.
func build_bounds(kind: String, index: int, point: Vector3) -> Rect2i:
	var definition: Dictionary = config.buildings[kind]
	var offset: Array = mask_origins[definition.model_id]
	return Rect2i(maps[index].world_to_cell(point) + Vector2i(int(offset[0]), int(offset[1])), _size(definition))


func build_areas(kind: String, index: int, point: Vector3) -> Array[Rect2i]:
	var origin := build_bounds(kind, index, point).position
	var definition: Dictionary = config.buildings[kind]
	if kind == "village":
		return _mask_runs(definition.rows, origin)
	var areas: Array[Rect2i] = []
	for run: Rect2i in definition.foundation_runs:
		areas.append(Rect2i(origin + run.position, run.size))
	return areas


static func _mask_runs(rows: Array, origin: Vector2i) -> Array[Rect2i]:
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


func worker_can_build(kind: String, index := -1) -> bool:
	return kind in BUILD_KINDS and ConstructionRules.blocked_reason(self, kind, false, index).is_empty()


func build(kind: String, index: int, point: Vector3, workers: Array[RtsUnit], queued := false) -> RtsStructure:
	if kind in BUILD_KINDS:
		var reason := ConstructionRules.blocked_reason(self, kind, false, index)
		if not reason.is_empty():
			notice.emit("%s暂不可建。%s。" % [config.buildings[kind].label, reason])
			placement_rejected.emit()
			return null
	var local := workers.filter(func(u: RtsUnit): return u.map_index == index and not u.has_meta("riot_city"))
	var site := super.build(kind, index, point, local, queued)
	if site == null:
		placement_rejected.emit()
	return site


func step_population() -> void:
	var pop_state := {"population": residents, "morale": morale, "floor": 1000, "ceiling": 80000}
	SimCity.step_state(pop_state, {"type": "POP-R004"})
	residents = int(pop_state["population"])


func commit_tax(value: int, village: RtsStructure = null) -> void:
	if village != null and (village.kind not in ["village", "office"] or village.side != 0 or village.destroyed):
		return
	var tax_state := {"rate": village.tax_rate if village != null else tax_rate}
	SimCity.step_state(tax_state, {"type": "ECON-R001", "requested": value})
	if village != null:
		village.tax_rate = int(tax_state["rate"])
	else:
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
	if item.kind == "arsenal":
		Arsenal.cancel(self, item)
		return
	if item.is_barracks() and not paused:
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
	if item.side == 0:
		_step_recruit(item)


func _step_recruit(item: RtsStructure) -> void:
	if finished or paused or item.kind != "arch" or not item.is_complete() or item.queue.is_empty():
		return
	var job := item.queue[0]
	if not job.started:
		var full := worker_count(item.side, item.map_index) >= population_limit(item.side, item.map_index)
		if not full and pay(item.map_index, config.units.worker.cost):
			job.started = true
			if item.side == 0:
				_recruit_warning = ""
		elif item.side == 0 and not skirmish.is_empty():
			var reason := "民夫名额已满（%d/%d）。" % [worker_count(item.side, item.map_index), population_limit(item.side, item.map_index)] if full else (
					"谷物不足。" if stocks[item.map_index].count("grain") < config.units.worker.cost.grain else "木材不足。")
			if reason != _recruit_warning or elapsed >= _warning_until:
				notice.emit("%s　牌楼暂停招募，%s" % [config.maps[item.map_index].label, reason])
				_recruit_warning = reason
				_warning_until = elapsed + 7.0
		return
	var prev_progress := int(job.progress)
	var r_state := {
		"used": worker_count(item.side, item.map_index), "capacity": population_limit(item.side, item.map_index),
		"ownerKind": 0 if item.side == 0 else 3,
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
		if item.side == 0:
			notice.emit("牌楼附近没有可供民夫出现的空地。")
		return
	var worker := spawn_unit("worker", item.side, item.map_index, region.cell_center(cell))
	worker.set_meta("spawn_search_cell", cell)
	if item.side == 0:
		unit_ready.emit(worker)
	_send_to_rally(item, worker)


func _preview_eligible(cell: Vector2i, index: int) -> bool:
	if not maps[index].is_open_without_preview_walls(cell):
		return false
	for unit in units:
		if unit.alive and unit.map_index == index and maps[index].world_to_cell(unit.position) == cell:
			return false
	return true
