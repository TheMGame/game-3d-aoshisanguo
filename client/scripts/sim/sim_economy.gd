extends RefCounted
## Pure-logic P4 single-city economy, gathering, construction, farm/workshop,
## arch recruitment and barracks conversion systems operating on SimWorld.

const SimMath := preload("res://scripts/sim/sim_math.gd")
const SimGrid := preload("res://scripts/sim/sim_grid.gd")
const SimCity := preload("res://scripts/sim/sim_city.gd")
const SimRules := preload("res://scripts/sim/sim_rules.gd")

# Timing constants explicitly tagged PLACEHOLDER until measured in the original executable.
const WORKER_SPEED := 3.6
const SOLDIER_SPEED := 4.0
const GATHER_TICK_SEC := 0.85
const GATHER_PER_TICK := 6
const BUILD_HP_PER_SEC := 110.0
const FARM_CYCLE_SEC := 12.0
const FARM_OUTPUT := 10
const WORKSHOP_CYCLE_SEC := 10.0
const TRAIN_SEC := 8.0
const CITY_CYCLE_SEC := 20.0
const RECRUIT_TICK_SEC := 0.08

const BUILDABLE_MODELS := [
	"MODEL-008", # 民居
	"MODEL-005", # 仓库
	"MODEL-035", # 农场
	"MODEL-034", # 作坊
	"MODEL-016", # 市场
	"MODEL-001", # 刀兵营
	"MODEL-002", # 枪兵营
	"MODEL-003", # 弓兵营
]

const BARRACKS_TO_UNIT := {
	"MODEL-001": "MODEL-020", # 刀兵
	"MODEL-002": "MODEL-022", # 枪兵
	"MODEL-003": "MODEL-021", # 弓兵
}


static func setup_langzhong_skirmish(world, city_level: int = 0, resource_level: int = 1) -> bool:
	world.reset(world.rng_seed)
	if not world.load_original_scene("small17_langzhong_128", 1, 0):
		return false
	var mission: Dictionary = world.data.load_mission("Multi03(4)")
	if mission.is_empty():
		return false
	var arch_pos: Variant = null
	var office_pos: Variant = null
	for obj: Dictionary in mission.get("objects", []):
		if str(obj.get("scene", "")) == "small17_langzhong_128":
			var eid: int = world._spawn_from_record("small17_langzhong_128", obj, 0)
			var ent: Dictionary = world.entities[eid]
			ent["under_construction"] = false
			ent["stage"] = 2
			if ent["model_id"] == "MODEL-037":
				arch_pos = ent["origin"]
			elif ent["model_id"] == "MODEL-007":
				office_pos = ent["origin"]

	# Initialize mine reserves (8000/9000/10000 via RNG mod 3).
	for eid in world.entities.keys():
		var ent: Dictionary = world.entities[eid]
		if int(ent["class_index"]) == 9:
			var roll: int = world.next_rand() % 3
			ent["capacity"] = [8000, 9000, 10000][roll]
			ent["resource_type"] = "iron"
		elif int(ent["class_index"]) == 30:
			ent["resource_type"] = "wood"

	# SCENARIO-R302 opening resources & city state.
	var opening := SimGrid.skirmish_opening_params(city_level, resource_level, world.next_rand())
	var city: SimCity = world.cities[1]
	city.owner_side = 0
	city.population = int(opening["residents"])
	city.morale = int(opening["morale"])
	city.rate = int(opening["tax"])
	city.draft = int(opening["tax"])
	city.last_rate = int(opening["tax"])
	city.has_base = true
	city.base_weight = 8
	city.per_weight = 4
	city.contributor = 0
	for k in city.stocks.keys():
		city.stocks[k] = int(opening["store_each"])
	world.factions[0] = {
		"side": 0,
		"gold": int(opening["gold"]),
		"carry_bonus": 0,
		"city_timer": 0.0,
		"recruit_timer": 0.0,
	}

	# SCENARIO-R001 + WORLD-R001: spawn 5 opening workers around recruitment arch.
	var grid: SimGrid = world.maps["small17_langzhong_128"]
	var search := SimGrid.startup_worker_search(true, arch_pos, office_pos, [true, true, true, true, true])
	var centers: Array = search["search_centers"]
	for center in centers:
		var spot: Variant = _find_walkable_ring_cell(grid, center, 1, 20)
		if spot != null:
			spawn_unit(world, "small17_langzhong_128", "MODEL-017", 0, Vector2i(int(spot[0]), int(spot[1])))

	recompute_labor_cap(world, 1)
	return true


static func _find_walkable_ring_cell(grid: SimGrid, center: Array, r_first: int, r_last: int) -> Variant:
	var cx := int(center[0])
	var cy := int(center[1])
	for radius in range(r_first, r_last + 1):
		var l := maxi(0, cx - radius)
		var r := mini(grid.width - 1, cx + radius)
		var t := maxi(0, cy - radius)
		var b := mini(grid.height - 1, cy + radius)
		if r < grid.width - 1:
			for y in range(t, b + 1):
				if grid.is_walkable(Vector2i(r, y)):
					return [r, y]
		if t > 0:
			for x in range(l, r + 1):
				if grid.is_walkable(Vector2i(x, t)):
					return [x, t]
		if l > 0:
			for y in range(t, b + 1):
				if grid.is_walkable(Vector2i(l, y)):
					return [l, y]
		if b < grid.height - 1:
			for x in range(l, r + 1):
				if grid.is_walkable(Vector2i(x, b)):
					return [x, b]
	return null


static func spawn_unit(world, map_id: String, model_id: String, side: int, cell: Vector2i) -> int:
	var mdef: Dictionary = world.data.models_by_id.get(model_id, {})
	var eid: int = world._next_entity_id
	world._next_entity_id += 1
	var ent := {
		"id": eid,
		"map_id": map_id,
		"model_id": model_id,
		"name": str(mdef.get("name", model_id)),
		"class_index": int(mdef.get("class_index", 100)),
		"side": side,
		"hp": int(mdef.get("hp", 200)),
		"max_hp": int(mdef.get("hp", 200)),
		"origin": [cell.x, cell.y],
		"at": [float(cell.x) + 0.5, float(cell.y) + 0.5],
		"unit": "cell",
		"alive": true,
		"is_unit": true,
		"state": "idle",
		"path": PackedVector2Array(),
		"path_index": 0,
		"target_id": 0,
		"target_cell": cell,
		"level": 1,
		"xp": 0,
		"cargo_type": "",
		"cargo_amount": 0,
		"work_timer": 0.0,
		"indoor_building_id": 0,
	}
	world.entities[eid] = ent
	world.events.append({"type": "entity_spawned", "tick": world.tick, "entity_id": eid,
		"map_id": map_id, "model_id": model_id})
	return eid


static func recompute_labor_cap(world, city_id: int) -> void:
	if not world.cities.has(city_id):
		return
	var city: SimCity = world.cities[city_id]
	var houses := 0
	var workers := 0
	for eid in world.entities.keys():
		var ent: Dictionary = world.entities[eid]
		if not bool(ent.get("alive", true)) or str(ent.get("map_id", "")) != city.map_id:
			continue
		if int(ent.get("side", -1)) != city.owner_side:
			continue
		if str(ent.get("model_id", "")) == "MODEL-008" and not bool(ent.get("under_construction", false)):
			houses += 1
		elif str(ent.get("model_id", "")) == "MODEL-017":
			workers += 1
	city.contributor = houses
	city.used = workers
	var st := city.to_rule_state()
	SimCity.step_state(st, {"type": "POP-R003"})
	city.apply_rule_state(st)


static func can_afford(world, city_id: int, cost: Dictionary) -> bool:
	var city: SimCity = world.cities[city_id]
	var faction: Dictionary = world.factions[city.owner_side]
	for k in cost.keys():
		var need := int(cost[k])
		if k == "gold":
			if int(faction["gold"]) < need:
				return false
		else:
			if int(city.stocks.get(k, 0)) < need:
				return false
	return true


static func pay_cost(world, city_id: int, cost: Dictionary) -> void:
	var city: SimCity = world.cities[city_id]
	var faction: Dictionary = world.factions[city.owner_side]
	for k in cost.keys():
		var need := int(cost[k])
		if k == "gold":
			faction["gold"] = int(faction["gold"]) - need
		else:
			city.stocks[k] = int(city.stocks.get(k, 0)) - need


static func refund_cost(world, city_id: int, cost: Dictionary, ratio: float = 1.0) -> void:
	var city: SimCity = world.cities[city_id]
	var faction: Dictionary = world.factions[city.owner_side]
	for k in cost.keys():
		var back := int(floor(float(cost[k]) * ratio))
		if back <= 0:
			continue
		if k == "gold":
			faction["gold"] = int(faction["gold"]) + back
		else:
			city.stocks[k] = int(city.stocks.get(k, 0)) + back


static func building_footprint_cells(world, model_id: String, anchor: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var mdef: Dictionary = world.data.models_by_id.get(model_id, {})
	var geom: Variant = mdef.get("geometry")
	if geom is Dictionary:
		var off: Array = geom.get("origin_offset", [0, 0])
		for y in int(geom["height"]):
			var row: String = geom["mask_rows"][y]
			for x in int(geom["width"]):
				if row[x] != ".":
					cells.append(anchor + Vector2i(int(off[0]) + x, int(off[1]) + y))
	else:
		cells.append(anchor)
	return cells


static func can_place_building(world, map_id: String, model_id: String, anchor: Vector2i) -> bool:
	var grid: SimGrid = world.maps.get(map_id)
	if grid == null:
		return false
	var cells := building_footprint_cells(world, model_id, anchor)
	if cells.is_empty():
		return false
	for c: Vector2i in cells:
		if not grid.is_walkable(c):
			return false
	return true


static func place_building(world, city_id: int, model_id: String, anchor: Vector2i, worker_ids: Array = []) -> Dictionary:
	if not world.cities.has(city_id):
		return {"ok": false, "reason": "unknown_city"}
	var city: SimCity = world.cities[city_id]
	var mdef: Dictionary = world.data.models_by_id.get(model_id, {})
	if mdef.is_empty():
		return {"ok": false, "reason": "unknown_model"}
	var cost: Dictionary = mdef.get("cost", {})
	if not can_afford(world, city_id, cost):
		return {"ok": false, "reason": "insufficient_resources"}
	if not can_place_building(world, city.map_id, model_id, anchor):
		return {"ok": false, "reason": "blocked_site"}
	pay_cost(world, city_id, cost)

	var eid: int = world._next_entity_id
	world._next_entity_id += 1
	var max_hp := maxi(100, int(mdef.get("hp", 1000)))
	var ent := {
		"id": eid,
		"map_id": city.map_id,
		"model_id": model_id,
		"name": str(mdef.get("name", model_id)),
		"class_index": int(mdef.get("class_index", 0)),
		"side": city.owner_side,
		"hp": 1,
		"max_hp": max_hp,
		"origin": [anchor.x, anchor.y],
		"at": [float(anchor.x) + 0.5, float(anchor.y) + 0.5],
		"unit": "cell",
		"alive": true,
		"is_unit": false,
		"under_construction": true,
		"stage": 0,
		"cost_paid": cost.duplicate(),
		"work_mode": "grain" if model_id == "MODEL-035" else ("food" if model_id == "MODEL-034" else ""),
		"staff_ids": [],
		"work_timer": 0.0,
	}
	world.entities[eid] = ent
	var grid: SimGrid = world.maps[city.map_id]
	for c: Vector2i in building_footprint_cells(world, model_id, anchor):
		grid.set_occupied(c, eid)
	world.events.append({"type": "entity_spawned", "tick": world.tick, "entity_id": eid,
		"map_id": city.map_id, "model_id": model_id})
	for wid in worker_ids:
		assign_worker_build(world, int(wid), eid)
	return {"ok": true, "entity_id": eid}


static func cancel_building(world, city_id: int, entity_id: int) -> Dictionary:
	if not world.entities.has(entity_id):
		return {"ok": false, "reason": "unknown_entity"}
	var ent: Dictionary = world.entities[entity_id]
	if not bool(ent.get("under_construction", false)):
		return {"ok": false, "reason": "already_complete"}
	var ratio := clampf(1.0 - float(ent["hp"]) / float(maxi(1, int(ent["max_hp"]))), 0.0, 1.0)
	refund_cost(world, city_id, ent.get("cost_paid", {}), ratio)
	var grid: SimGrid = world.maps[str(ent["map_id"])]
	var orig: Array = ent["origin"]
	for c: Vector2i in building_footprint_cells(world, str(ent["model_id"]), Vector2i(int(orig[0]), int(orig[1]))):
		grid.clear_occupied(c)
	ent["alive"] = false
	for uid in world.entities.keys():
		var u: Dictionary = world.entities[uid]
		if int(u.get("target_id", 0)) == entity_id:
			u["state"] = "idle"
			u["target_id"] = 0
			u["path"] = PackedVector2Array()
	world.entities.erase(entity_id)
	world.events.append({"type": "entity_removed", "tick": world.tick, "entity_id": entity_id})
	return {"ok": true, "refund_ratio": ratio}


static func _leave_indoor_if_needed(world, ent: Dictionary) -> void:
	var bid := int(ent.get("indoor_building_id", 0))
	if bid != 0 and world.entities.has(bid):
		var b: Dictionary = world.entities[bid]
		var staff: Array = b.get("staff_ids", [])
		staff.erase(int(ent["id"]))
	ent["indoor_building_id"] = 0


static func _adjacent_walkable_cell(world, grid: SimGrid, from_cell: Vector2i, target_ent: Dictionary) -> Vector2i:
	var orig: Array = target_ent["origin"]
	var anchor := Vector2i(int(orig[0]), int(orig[1]))
	var footprint := building_footprint_cells(world, str(target_ent["model_id"]), anchor)
	var best := Vector2i(-1, -1)
	var best_d := 1e9
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	for c: Vector2i in footprint:
		for d: Vector2i in dirs:
			var n: Vector2i = c + d
			if grid.is_walkable(n):
				var dist := float((n - from_cell).length_squared())
				if dist < best_d:
					best_d = dist
					best = n
	if best.x >= 0:
		return best
	var ring: Variant = _find_walkable_ring_cell(grid, [anchor.x, anchor.y], 1, 12)
	if ring != null:
		return Vector2i(int(ring[0]), int(ring[1]))
	return from_cell


static func order_move(world, unit_id: int, dest: Vector2i) -> Dictionary:
	if not world.entities.has(unit_id):
		return {"ok": false, "reason": "unknown_unit"}
	var u: Dictionary = world.entities[unit_id]
	if not bool(u.get("is_unit", false)):
		return {"ok": false, "reason": "not_unit"}
	_leave_indoor_if_needed(world, u)
	var grid: SimGrid = world.maps[str(u["map_id"])]
	var target := dest
	if not grid.is_walkable(target):
		var ring: Variant = _find_walkable_ring_cell(grid, [dest.x, dest.y], 1, 8)
		if ring == null:
			return {"ok": false, "reason": "unreachable"}
		target = Vector2i(int(ring[0]), int(ring[1]))
	var cur := Vector2i(int(floor(float(u["at"][0]))), int(floor(float(u["at"][1]))))
	u["path"] = grid.find_path(cur, target)
	u["path_index"] = 0
	u["state"] = "move"
	u["target_id"] = 0
	u["target_cell"] = target
	return {"ok": true}


static func assign_worker_gather(world, unit_id: int, resource_id: int) -> Dictionary:
	if not world.entities.has(unit_id) or not world.entities.has(resource_id):
		return {"ok": false, "reason": "missing_entity"}
	var u: Dictionary = world.entities[unit_id]
	var r: Dictionary = world.entities[resource_id]
	if str(u.get("model_id", "")) != "MODEL-017":
		return {"ok": false, "reason": "not_worker"}
	if int(r.get("class_index", 0)) not in [9, 30]:
		return {"ok": false, "reason": "not_resource"}
	_leave_indoor_if_needed(world, u)
	var grid: SimGrid = world.maps[str(u["map_id"])]
	var cur := Vector2i(int(floor(float(u["at"][0]))), int(floor(float(u["at"][1]))))
	var adj := _adjacent_walkable_cell(world, grid, cur, r)
	u["path"] = grid.find_path(cur, adj)
	u["path_index"] = 0
	u["state"] = "gather"
	u["target_id"] = resource_id
	u["target_cell"] = adj
	u["work_timer"] = 0.0
	return {"ok": true}


static func assign_worker_build(world, unit_id: int, building_id: int) -> Dictionary:
	if not world.entities.has(unit_id) or not world.entities.has(building_id):
		return {"ok": false, "reason": "missing_entity"}
	var u: Dictionary = world.entities[unit_id]
	var b: Dictionary = world.entities[building_id]
	if str(u.get("model_id", "")) != "MODEL-017":
		return {"ok": false, "reason": "not_worker"}
	if not bool(b.get("under_construction", false)):
		return {"ok": false, "reason": "not_under_construction"}
	_leave_indoor_if_needed(world, u)
	var grid: SimGrid = world.maps[str(u["map_id"])]
	var cur := Vector2i(int(floor(float(u["at"][0]))), int(floor(float(u["at"][1]))))
	var adj := _adjacent_walkable_cell(world, grid, cur, b)
	u["path"] = grid.find_path(cur, adj)
	u["path_index"] = 0
	u["state"] = "build"
	u["target_id"] = building_id
	u["target_cell"] = adj
	return {"ok": true}


static func assign_worker_staff(world, unit_id: int, building_id: int) -> Dictionary:
	if not world.entities.has(unit_id) or not world.entities.has(building_id):
		return {"ok": false, "reason": "missing_entity"}
	var u: Dictionary = world.entities[unit_id]
	var b: Dictionary = world.entities[building_id]
	if str(u.get("model_id", "")) != "MODEL-017":
		return {"ok": false, "reason": "not_worker"}
	var mid := str(b.get("model_id", ""))
	if bool(b.get("under_construction", false)) or mid not in ["MODEL-035", "MODEL-034"]:
		return {"ok": false, "reason": "not_staffable"}
	_leave_indoor_if_needed(world, u)
	var grid: SimGrid = world.maps[str(u["map_id"])]
	var cur := Vector2i(int(floor(float(u["at"][0]))), int(floor(float(u["at"][1]))))
	var adj := _adjacent_walkable_cell(world, grid, cur, b)
	u["path"] = grid.find_path(cur, adj)
	u["path_index"] = 0
	u["state"] = "staff"
	u["target_id"] = building_id
	u["target_cell"] = adj
	return {"ok": true}


static func assign_worker_train(world, city_id: int, unit_id: int, barracks_id: int) -> Dictionary:
	if not world.entities.has(unit_id) or not world.entities.has(barracks_id):
		return {"ok": false, "reason": "missing_entity"}
	var u: Dictionary = world.entities[unit_id]
	var b: Dictionary = world.entities[barracks_id]
	if str(u.get("model_id", "")) != "MODEL-017":
		return {"ok": false, "reason": "not_worker"}
	var bmid := str(b.get("model_id", ""))
	if bool(b.get("under_construction", false)) or not BARRACKS_TO_UNIT.has(bmid):
		return {"ok": false, "reason": "not_barracks"}
	var target_model: String = BARRACKS_TO_UNIT[bmid]
	var tdef: Dictionary = world.data.models_by_id.get(target_model, {})
	if not can_afford(world, city_id, tdef.get("cost", {})):
		return {"ok": false, "reason": "insufficient_resources"}
	_leave_indoor_if_needed(world, u)
	var grid: SimGrid = world.maps[str(u["map_id"])]
	var cur := Vector2i(int(floor(float(u["at"][0]))), int(floor(float(u["at"][1]))))
	var adj := _adjacent_walkable_cell(world, grid, cur, b)
	u["path"] = grid.find_path(cur, adj)
	u["path_index"] = 0
	u["state"] = "train"
	u["target_id"] = barracks_id
	u["target_cell"] = adj
	u["work_timer"] = 0.0
	return {"ok": true}


static func queue_arch_recruit(world, city_id: int) -> Dictionary:
	if not world.cities.has(city_id):
		return {"ok": false, "reason": "unknown_city"}
	var city: SimCity = world.cities[city_id]
	var wdef: Dictionary = world.data.models_by_id.get("MODEL-017", {})
	var cost: Dictionary = wdef.get("cost", {})
	if city.recruit_count == 0 and not can_afford(world, city_id, cost):
		return {"ok": false, "reason": "insufficient_resources"}
	var st := city.to_rule_state()
	SimCity.step_state(st, {"type": "PROD-R001"})
	city.apply_rule_state(st)
	if not city.recruit_accepted:
		return {"ok": false, "reason": "queue_full"}
	if not city.recruit_active and can_afford(world, city_id, cost):
		pay_cost(world, city_id, cost)
		city.recruit_active = true
		city.recruit_progress = 0
	return {"ok": true, "count": city.recruit_count}


static func cancel_arch_recruit(world, city_id: int) -> Dictionary:
	if not world.cities.has(city_id):
		return {"ok": false, "reason": "unknown_city"}
	var city: SimCity = world.cities[city_id]
	var was_last_active := (city.recruit_count == 1 and city.recruit_active)
	var st := city.to_rule_state()
	SimCity.step_state(st, {"type": "PROD-R002"})
	city.apply_rule_state(st)
	if was_last_active:
		var wdef: Dictionary = world.data.models_by_id.get("MODEL-017", {})
		refund_cost(world, city_id, wdef.get("cost", {}), 1.0)
	return {"ok": true, "count": city.recruit_count}


static func trade_market(world, city_id: int, resource: String, sell: bool) -> Dictionary:
	if not world.cities.has(city_id):
		return {"ok": false, "reason": "unknown_city"}
	var city: SimCity = world.cities[city_id]
	var faction: Dictionary = world.factions[city.owner_side]
	if sell:
		if int(city.stocks.get(resource, 0)) < 50:
			return {"ok": false, "reason": "insufficient_stock"}
		city.stocks[resource] = int(city.stocks[resource]) - 50
		faction["gold"] = int(faction["gold"]) + 25
	else:
		if int(faction["gold"]) < 40:
			return {"ok": false, "reason": "insufficient_gold"}
		faction["gold"] = int(faction["gold"]) - 40
		city.stocks[resource] = int(city.stocks.get(resource, 0)) + 50
	return {"ok": true}


static func _find_dropoff(world, map_id: String, side: int, pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 1e9
	for eid in world.entities.keys():
		var ent: Dictionary = world.entities[eid]
		if not bool(ent.get("alive", true)) or str(ent.get("map_id", "")) != map_id:
			continue
		if int(ent.get("side", -1)) != side or bool(ent.get("under_construction", false)):
			continue
		var mid := str(ent.get("model_id", ""))
		if mid == "MODEL-037" or mid == "MODEL-005":
			var d := Vector2(float(ent["at"][0]), float(ent["at"][1])).distance_squared_to(pos)
			if d < best_d:
				best_d = d
				best = ent
	return best


static func step_all(world, dt: float) -> void:
	# 1. Step units (move, gather, return, build, staff, train).
	var unit_ids: Array = []
	for eid in world.entities.keys():
		if bool(world.entities[eid].get("is_unit", false)):
			unit_ids.append(eid)
	for uid in unit_ids:
		if not world.entities.has(uid):
			continue
		_step_unit(world, world.entities[uid], dt)

	# 2. Step staffed farms & workshops.
	for eid in world.entities.keys():
		var b: Dictionary = world.entities[eid]
		if bool(b.get("is_unit", false)) or bool(b.get("under_construction", false)):
			continue
		var staff: Array = b.get("staff_ids", [])
		if staff.is_empty():
			continue
		var mid := str(b.get("model_id", ""))
		if mid == "MODEL-035": # 农场
			b["work_timer"] = float(b.get("work_timer", 0.0)) + dt * staff.size()
			if float(b["work_timer"]) >= FARM_CYCLE_SEC:
				b["work_timer"] = float(b["work_timer"]) - FARM_CYCLE_SEC
				var city := _city_for_map(world, str(b["map_id"]))
				if city != null:
					var mode: String = str(b.get("work_mode", "grain"))
					city.stocks[mode] = int(city.stocks.get(mode, 0)) + FARM_OUTPUT
		elif mid == "MODEL-034": # 作坊
			b["work_timer"] = float(b.get("work_timer", 0.0)) + dt * staff.size()
			if float(b["work_timer"]) >= WORKSHOP_CYCLE_SEC:
				b["work_timer"] = float(b["work_timer"]) - WORKSHOP_CYCLE_SEC
				var city := _city_for_map(world, str(b["map_id"]))
				if city != null:
					var mode: String = str(b.get("work_mode", "food"))
					if mode == "food" and int(city.stocks["grain"]) >= 3 and int(city.stocks["meat"]) >= 1:
						city.stocks["grain"] -= 3
						city.stocks["meat"] -= 1
						city.stocks["food"] += 4
					elif mode == "wine" and int(city.stocks["grain"]) >= 2:
						city.stocks["grain"] -= 2
						city.stocks["wine"] += 2

	# 3. Step cities (POP-R004 + ECON-R002 periodic cycle, PROD-R003 recruitment).
	for cid in world.cities.keys():
		_step_city(world, world.cities[cid], dt)


static func _city_for_map(world, map_id: String) -> SimCity:
	for cid in world.cities.keys():
		var c: SimCity = world.cities[cid]
		if c.map_id == map_id:
			return c
	return null


static func _step_city(world, city: SimCity, dt: float) -> void:
	if not world.factions.has(city.owner_side):
		return
	var faction: Dictionary = world.factions[city.owner_side]
	faction["city_timer"] = float(faction.get("city_timer", 0.0)) + dt
	if float(faction["city_timer"]) >= CITY_CYCLE_SEC:
		faction["city_timer"] = float(faction["city_timer"]) - CITY_CYCLE_SEC
		var st := city.to_rule_state()
		SimCity.step_state(st, {"type": "POP-R004"})
		SimCity.step_state(st, {"type": "POP-R002"})
		SimCity.step_state(st, {"type": "ECON-R002"})
		city.apply_rule_state(st)
		faction["gold"] = int(faction["gold"]) + city.tax
		world.events.append({"type": "city_cycle", "tick": world.tick, "city_id": city.city_id,
			"population": city.population, "tax": city.tax})

	# Recruitment arch progression (PROD-R003).
	if city.recruit_count > 0:
		if not city.recruit_active:
			var wdef: Dictionary = world.data.models_by_id.get("MODEL-017", {})
			if can_afford(world, city.city_id, wdef.get("cost", {})):
				pay_cost(world, city.city_id, wdef.get("cost", {}))
				city.recruit_active = true
				city.recruit_progress = 0
		if city.recruit_active:
			faction["recruit_timer"] = float(faction.get("recruit_timer", 0.0)) + dt
			while float(faction["recruit_timer"]) >= RECRUIT_TICK_SEC and city.recruit_active:
				faction["recruit_timer"] = float(faction["recruit_timer"]) - RECRUIT_TICK_SEC
				recompute_labor_cap(world, city.city_id)
				var st := city.to_rule_state()
				var prev_progress := int(st["progress"])
				SimCity.step_state(st, {"type": "PROD-R003", "delivery_succeeded": true})
				city.apply_rule_state(st)
				if prev_progress >= 250 and not city.recruit_active:
					_deliver_recruited_worker(world, city)


static func _deliver_recruited_worker(world, city: SimCity) -> void:
	var grid: SimGrid = world.maps[city.map_id]
	var center := [64, 64]
	for eid in world.entities.keys():
		var ent: Dictionary = world.entities[eid]
		if str(ent.get("model_id", "")) == "MODEL-037" and str(ent.get("map_id", "")) == city.map_id:
			center = [int(ent["origin"][0]) - 8, int(ent["origin"][1]) + 4]
			break
	var spot: Variant = _find_walkable_ring_cell(grid, center, 1, 20)
	if spot != null:
		var wid := spawn_unit(world, city.map_id, "MODEL-017", city.owner_side, Vector2i(int(spot[0]), int(spot[1])))
		recompute_labor_cap(world, city.city_id)
		world.events.append({"type": "recruit_delivered", "tick": world.tick, "city_id": city.city_id, "entity_id": wid})


static func _move_along_path(u: Dictionary, dt: float) -> bool:
	var path: PackedVector2Array = u.get("path", PackedVector2Array())
	var idx := int(u.get("path_index", 0))
	if idx >= path.size():
		return true
	var speed := WORKER_SPEED if str(u.get("model_id", "")) == "MODEL-017" else SOLDIER_SPEED
	var pos := Vector2(float(u["at"][0]), float(u["at"][1]))
	var step := speed * dt
	while idx < path.size() and step > 0.0:
		var wp := path[idx] + Vector2(0.5, 0.5)
		var dist := pos.distance_to(wp)
		if dist <= step:
			pos = wp
			step -= dist
			idx += 1
		else:
			pos = pos.move_toward(wp, step)
			step = 0.0
	u["at"] = [pos.x, pos.y]
	u["origin"] = [int(floor(pos.x)), int(floor(pos.y))]
	u["path_index"] = idx
	return idx >= path.size()


static func _step_unit(world, u: Dictionary, dt: float) -> void:
	var state: String = str(u.get("state", "idle"))
	if state == "idle" or state == "indoor":
		return
	var arrived := _move_along_path(u, dt)
	if not arrived:
		return

	if state == "move":
		u["state"] = "idle"
		return

	var map_id := str(u["map_id"])
	var city := _city_for_map(world, map_id)
	var faction: Dictionary = world.factions.get(int(u["side"]), {"carry_bonus": 0})
	var tid := int(u.get("target_id", 0))

	if state == "gather":
		if not world.entities.has(tid):
			u["state"] = "idle"
			return
		var res: Dictionary = world.entities[tid]
		var rtype := str(res.get("resource_type", "wood"))
		var cap := SimRules.worker_carry_capacity(int(u["level"]), int(faction.get("carry_bonus", 0)))
		u["work_timer"] = float(u.get("work_timer", 0.0)) + dt
		if float(u["work_timer"]) >= GATHER_TICK_SEC:
			u["work_timer"] = float(u["work_timer"]) - GATHER_TICK_SEC
			var remain := int(res.get("capacity", 0))
			var take := mini(GATHER_PER_TICK, mini(remain, cap - int(u["cargo_amount"])))
			if take > 0:
				res["capacity"] = remain - take
				u["cargo_type"] = rtype
				u["cargo_amount"] = int(u["cargo_amount"]) + take
				var lvl_res := SimRules.worker_gain_xp(int(u["level"]), int(u["xp"]), take)
				u["level"] = int(lvl_res["level"])
				u["xp"] = int(lvl_res["experience"])
			if int(res.get("capacity", 0)) <= 0:
				var grid: SimGrid = world.maps[map_id]
				var orig: Array = res["origin"]
				for c: Vector2i in building_footprint_cells(world, str(res["model_id"]), Vector2i(int(orig[0]), int(orig[1]))):
					grid.clear_occupied(c)
				world.entities.erase(tid)
				world.events.append({"type": "entity_removed", "tick": world.tick, "entity_id": tid})
			if int(u["cargo_amount"]) >= cap or not world.entities.has(tid):
				var drop := _find_dropoff(world, map_id, int(u["side"]), Vector2(float(u["at"][0]), float(u["at"][1])))
				if not drop.is_empty():
					var grid: SimGrid = world.maps[map_id]
					var cur := Vector2i(int(floor(float(u["at"][0]))), int(floor(float(u["at"][1]))))
					var adj := _adjacent_walkable_cell(world, grid, cur, drop)
					u["return_resource_id"] = tid
					u["target_id"] = int(drop["id"])
					u["path"] = grid.find_path(cur, adj)
					u["path_index"] = 0
					u["state"] = "return"
				else:
					u["state"] = "idle"
		return

	if state == "return":
		if city != null and int(u["cargo_amount"]) > 0 and not str(u["cargo_type"]).is_empty():
			var ctype := str(u["cargo_type"])
			city.stocks[ctype] = int(city.stocks.get(ctype, 0)) + int(u["cargo_amount"])
			world.events.append({"type": "cargo_delivered", "tick": world.tick, "unit_id": int(u["id"]),
				"resource": ctype, "amount": int(u["cargo_amount"])})
			u["cargo_amount"] = 0
		var prev_res := int(u.get("return_resource_id", 0))
		if prev_res != 0 and world.entities.has(prev_res):
			assign_worker_gather(world, int(u["id"]), prev_res)
		else:
			u["state"] = "idle"
		return

	if state == "build":
		if not world.entities.has(tid):
			u["state"] = "idle"
			return
		var b: Dictionary = world.entities[tid]
		if not bool(b.get("under_construction", false)):
			u["state"] = "idle"
			return
		b["hp"] = mini(int(b["max_hp"]), int(b["hp"]) + int(ceil(BUILD_HP_PER_SEC * dt)))
		var new_stage := SimRules.building_construction_stage(true, int(b["hp"]), int(b["max_hp"]), int(b.get("stage", 0)))
		if new_stage != int(b.get("stage", 0)):
			b["stage"] = new_stage
			world.events.append({"type": "building_stage_changed", "tick": world.tick, "entity_id": tid, "stage": new_stage})
		if int(b["hp"]) >= int(b["max_hp"]):
			b["under_construction"] = false
			b["stage"] = 2
			u["state"] = "idle"
			if city != null:
				recompute_labor_cap(world, city.city_id)
			world.events.append({"type": "building_completed", "tick": world.tick, "entity_id": tid})
		return

	if state == "staff":
		if not world.entities.has(tid):
			u["state"] = "idle"
			return
		var b: Dictionary = world.entities[tid]
		var staff: Array = b.get("staff_ids", [])
		if not (int(u["id"]) in staff):
			staff.append(int(u["id"]))
			b["staff_ids"] = staff
		u["indoor_building_id"] = tid
		u["state"] = "indoor"
		world.events.append({"type": "worker_staffed", "tick": world.tick, "unit_id": int(u["id"]), "building_id": tid})
		return

	if state == "train":
		if not world.entities.has(tid) or city == null:
			u["state"] = "idle"
			return
		var b: Dictionary = world.entities[tid]
		var target_model: String = BARRACKS_TO_UNIT.get(str(b["model_id"]), "")
		if target_model.is_empty():
			u["state"] = "idle"
			return
		if float(u.get("work_timer", 0.0)) == 0.0:
			var tdef: Dictionary = world.data.models_by_id.get(target_model, {})
			if not can_afford(world, city.city_id, tdef.get("cost", {})):
				u["state"] = "idle"
				return
			pay_cost(world, city.city_id, tdef.get("cost", {}))
		u["work_timer"] = float(u.get("work_timer", 0.0)) + dt
		if float(u["work_timer"]) >= TRAIN_SEC:
			var tdef: Dictionary = world.data.models_by_id.get(target_model, {})
			u["model_id"] = target_model
			u["name"] = str(tdef.get("name", target_model))
			u["class_index"] = int(tdef.get("class_index", 105))
			u["hp"] = int(tdef.get("hp", 200))
			u["max_hp"] = int(tdef.get("hp", 200))
			u["state"] = "idle"
			u["work_timer"] = 0.0
			u["target_id"] = 0
			recompute_labor_cap(world, city.city_id)
			world.events.append({"type": "unit_converted", "tick": world.tick, "entity_id": int(u["id"]),
				"model_id": target_model})
