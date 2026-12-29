extends RefCounted
## Pure-logic multi-map match simulation core.
## Zero Node/UI/rendering dependencies; runs identically headless or driven by a Godot presentation layer.

const SimMath := preload("res://scripts/sim/sim_math.gd")
const SimGrid := preload("res://scripts/sim/sim_grid.gd")
const SimCity := preload("res://scripts/sim/sim_city.gd")
const SimRules := preload("res://scripts/sim/sim_rules.gd")
const AiRules := preload("res://scripts/sim/skirmish_ai_rules.gd")
const SimEconomy := preload("res://scripts/sim/sim_economy.gd")
const OriginalData := preload("res://scripts/original/original_data.gd")

# Fixed step duration (provenance: PLACEHOLDER until real game-clock cadence is measured).
const FIXED_DT := 0.05
const FIXED_DT_PROVENANCE := "PLACEHOLDER"

var data := OriginalData.new()
var rules := SimRules.new()
var rng_seed: int = 1
var tick: int = 0
var _accumulator: float = 0.0
var _next_entity_id: int = 1

var maps: Dictionary = {} # map_id -> SimGrid
var cities: Dictionary = {} # city_id (int) -> SimCity
var entities: Dictionary = {} # entity_id (int) -> Dictionary
var factions: Dictionary = {} # side (int) -> Dictionary
var events: Array[Dictionary] = []


func init_catalog(data_dir: String = "res://data/original") -> bool:
	# Use the same root for maps and tables. A new reader also drops the old scene caches.
	if data.root_dir != data_dir:
		data = OriginalData.new(data_dir)
	var ok_cat := data.load_catalog()
	var ok_tables := rules.load_tables(data_dir + "/handoff")
	return ok_cat and ok_tables


func reset(seed_value: int = 1) -> void:
	rng_seed = seed_value & SimMath.U32_MASK
	tick = 0
	_accumulator = 0.0
	_next_entity_id = 1
	maps.clear()
	cities.clear()
	entities.clear()
	factions.clear()
	events.clear()


func next_rand() -> int:
	var step := SimMath.rng_step(rng_seed)
	rng_seed = int(step["seed_state"])
	return int(step["value"])


func load_original_scene(scene_id: String, city_id: int = -1, owner_side: int = 0) -> bool:
	var scene := data.load_scene(scene_id)
	if scene.is_empty():
		return false
	var grid := SimGrid.new()
	grid.load_from_scene(scene)
	maps[scene_id] = grid
	for obj: Dictionary in scene.get("objects", []):
		_spawn_from_record(scene_id, obj, owner_side)
	if city_id >= 0:
		var city := SimCity.new()
		city.city_id = city_id
		city.map_id = scene_id
		city.owner_side = owner_side
		cities[city_id] = city
	return true


func load_original_mission(mission_id: String, city_level: int = 0, resource_level: int = 0) -> bool:
	var mission := data.load_mission(mission_id)
	if mission.is_empty():
		return false
	reset(rng_seed)
	var slots: Array = mission.get("slots", [])
	var loaded: Dictionary = {}
	for slot_info: Dictionary in slots:
		var sid: Variant = slot_info.get("scene")
		if sid == null:
			continue
		var sname := str(sid)
		if loaded.has(sname):
			continue
		loaded[sname] = true
		var slot_idx := int(slot_info.get("slot", 0))
		var is_city := sname.to_lower().begins_with("small")
		load_original_scene(sname, slot_idx if is_city else -1, slot_idx if is_city else 0)
		if is_city and cities.has(slot_idx):
			var opening := SimGrid.skirmish_opening_params(city_level, resource_level, next_rand())
			var city: SimCity = cities[slot_idx]
			city.population = int(opening["residents"])
			city.morale = int(opening["morale"])
			city.rate = int(opening["tax"])
			city.draft = int(opening["tax"])
			for res_key in city.stocks.keys():
				city.stocks[res_key] = int(opening["store_each"])
			if not factions.has(slot_idx):
				factions[slot_idx] = {"side": slot_idx, "gold": int(opening["gold"]), "carry_bonus": 0}
	for obj: Dictionary in mission.get("objects", []):
		var sid: Variant = obj.get("scene")
		if sid != null and maps.has(str(sid)):
			var side := int(obj.get("slot", 0))
			_spawn_from_record(str(sid), obj, side)
	return true


func _spawn_from_record(map_id: String, rec: Dictionary, side: int) -> int:
	var eid := _next_entity_id
	_next_entity_id += 1
	var mid := str(rec.get("model", ""))
	var mdef: Dictionary = data.models_by_id.get(mid, {})
	var at: Array = rec.get("at", [0.5, 0.5])
	var orig: Array = rec.get("origin", [0, 0])
	var entity := {
		"id": eid,
		"map_id": map_id,
		"model_id": mid,
		"name": str(mdef.get("name", "")),
		"class_index": int(rec.get("cls", mdef.get("class_index", 0))),
		"side": side,
		"hp": int(mdef.get("hp", 0)),
		"max_hp": int(mdef.get("hp", 0)),
		"origin": [int(orig[0]), int(orig[1])],
		"at": [float(at[0]), float(at[1])],
		"unit": str(rec.get("unit", "cell")),
		"alive": true,
	}
	if rec.has("capacity"):
		entity["capacity"] = int(rec["capacity"])
	entities[eid] = entity
	var grid: SimGrid = maps.get(map_id)
	if grid != null and str(rec.get("unit", "")) == "cell":
		var geom: Variant = mdef.get("geometry")
		if geom is Dictionary:
			var off: Array = geom.get("origin_offset", [0, 0])
			var anchor := Vector2i(int(orig[0]), int(orig[1]))
			for y in int(geom["height"]):
				var row: String = geom["mask_rows"][y]
				for x in int(geom["width"]):
					if row[x] != ".":
						grid.set_occupied(anchor + Vector2i(int(off[0]) + x, int(off[1]) + y), eid)
	events.append({"type": "entity_spawned", "tick": tick, "entity_id": eid, "map_id": map_id, "model_id": mid})
	return eid


func advance(dt: float) -> int:
	_accumulator += dt
	var steps := 0
	while _accumulator >= FIXED_DT:
		_accumulator -= FIXED_DT
		step_tick()
		steps += 1
	return steps


func step_tick() -> void:
	tick += 1
	SimEconomy.step_all(self, FIXED_DT)


func setup_langzhong(city_level: int = 0, resource_level: int = 1) -> bool:
	return SimEconomy.setup_langzhong_skirmish(self, city_level, resource_level)


func drain_events() -> Array[Dictionary]:
	var out := events.duplicate()
	events.clear()
	return out


func submit_command(cmd: Dictionary) -> Dictionary:
	var kind := str(cmd.get("type", ""))
	if kind in ["ECON-R001", "ECON-R002", "ECON-R003", "POP-R001", "POP-R002", "POP-R003", "POP-R004",
			"PROD-R001", "PROD-R002", "PROD-R003"]:
		var cid := int(cmd.get("city_id", 0))
		if not cities.has(cid):
			return {"ok": false, "reason": "unknown_city"}
		var city: SimCity = cities[cid]
		var state := city.to_rule_state()
		SimCity.step_state(state, cmd)
		city.apply_rule_state(state)
		events.append({"type": "city_rule_applied", "tick": tick, "city_id": cid, "rule": kind})
		return {"ok": true, "city_id": cid, "state": state}
	if kind == "move":
		return SimEconomy.order_move(self, int(cmd["unit_id"]), Vector2i(int(cmd["x"]), int(cmd["y"])))
	if kind == "gather":
		return SimEconomy.assign_worker_gather(self, int(cmd["unit_id"]), int(cmd["target_id"]))
	if kind == "place_building":
		return SimEconomy.place_building(self, int(cmd.get("city_id", 1)), str(cmd["model_id"]),
			Vector2i(int(cmd["x"]), int(cmd["y"])), cmd.get("worker_ids", []))
	if kind == "build":
		return SimEconomy.assign_worker_build(self, int(cmd["unit_id"]), int(cmd["building_id"]))
	if kind == "cancel_building":
		return SimEconomy.cancel_building(self, int(cmd.get("city_id", 1)), int(cmd["building_id"]))
	if kind == "staff":
		return SimEconomy.assign_worker_staff(self, int(cmd["unit_id"]), int(cmd["building_id"]))
	if kind == "train":
		return SimEconomy.assign_worker_train(self, int(cmd.get("city_id", 1)), int(cmd["unit_id"]), int(cmd["barracks_id"]))
	if kind == "recruit_worker":
		return SimEconomy.queue_arch_recruit(self, int(cmd.get("city_id", 1)))
	if kind == "cancel_recruit":
		return SimEconomy.cancel_arch_recruit(self, int(cmd.get("city_id", 1)))
	if kind == "trade":
		return SimEconomy.trade_market(self, int(cmd.get("city_id", 1)), str(cmd["resource"]), bool(cmd["sell"]))
	if kind == "toggle_work_mode":
		var bid := int(cmd["building_id"])
		if not entities.has(bid):
			return {"ok": false, "reason": "unknown_building"}
		var b: Dictionary = entities[bid]
		if str(b.get("model_id", "")) == "MODEL-035":
			b["work_mode"] = "meat" if str(b.get("work_mode", "grain")) == "grain" else "grain"
		elif str(b.get("model_id", "")) == "MODEL-034":
			b["work_mode"] = "wine" if str(b.get("work_mode", "food")) == "food" else "food"
		return {"ok": true, "work_mode": str(b.get("work_mode", ""))}
	return {"ok": false, "reason": "unsupported_command"}


# ---- Handoff scenario evaluation (direct pure-logic execution) ----

func evaluate_handoff_scenario(scene: Dictionary) -> Array:
	var state: Dictionary = scene.get("initial_state", {}).duplicate(true)
	var history: Array = []
	for cmd: Dictionary in scene.get("commands", []):
		var kind := str(cmd.get("type", ""))
		var a: Dictionary = cmd.get("args", {})
		if kind in ["ECON-R001", "ECON-R002", "ECON-R003", "POP-R001", "POP-R002", "POP-R003", "POP-R004",
				"PROD-R001", "PROD-R002", "PROD-R003"]:
			SimCity.step_state(state, cmd)
		elif kind == "SCENARIO-R302":
			state["result"] = SimGrid.skirmish_opening_params(int(a["city_level"]), int(a["resource_level"]), int(a["population_roll"]))
		elif kind == "CORE-R102":
			var step := SimMath.rng_step(int(state["seed_state"]))
			state["seed_state"] = int(step["seed_state"])
			state["result"] = int(step["value"])
		elif kind == "CORE-R101":
			state["result"] = SimMath.clock_gate(int(a["previous"]), int(a["elapsed"]), int(a["pacing"]), bool(a["video"]))
		elif kind == "SAVE-R101":
			state["result"] = SimMath.save_header_valid(int(a["major"]), bool(a["tag_matches_exactly"]))
		elif kind == "WORLD-R001":
			state["result"] = SimGrid.find_perimeter_cell(int(a["width"]), int(a["height"]), a["center"], a["eligible"],
				int(a["radius_first"]), int(a["radius_last"]))
		elif kind == "SCENARIO-R001":
			state["result"] = SimGrid.startup_worker_search(bool(a["active"]), a.get("arch_position"),
				a.get("office_position"), a["placement_succeeds"])
		elif kind == "VISION-R001":
			state["result"] = SimGrid.cursor_pick_stage(a["point"], int(a["side"]), a["candidates"],
				a["size"], bool(a["fog"]), a["covered"])
		elif kind == "GENERAL-R001":
			state["result"] = rules.general_skill_prefix(str(a["person"]))
		elif kind == "GENERAL-R002":
			state["result"] = rules.general_skill_refresh(a)
		elif kind == "COMBAT-R001":
			state["result"] = SimRules.merchant_attacked(a)
		elif kind == "COMBAT-R002":
			state["result"] = SimRules.combat_damage_modifier(int(a["flags"]), int(a["amount"]),
				a["slot_selectors"], bool(a["parameter_active"]), int(a["random_value"]))
		elif kind == "BUILD-R301":
			state["result"] = SimRules.building_construction_stage(bool(a["under_construction"]),
				int(a["current"]), int(a["maximum"]), int(a["stage"]))
		elif kind == "BUILD-R101":
			state["result"] = SimRules.building_refresh_hp(int(a["old_max"]), int(a["current"]),
				int(a["health_base_config"]), int(a["class_index"]), int(a["owner_bonus"]))
		elif kind == "UNIT-R101":
			state["result"] = SimRules.worker_gain_xp(int(a["level"]), int(a["experience"]), int(a["increment"]))
		elif kind == "UNIT-R102":
			state["result"] = SimRules.worker_carry_capacity(int(a["level"]), int(a["faction_carry_bonus"]))
		elif kind == "TECH-R101":
			state["result"] = SimRules.tech_tier(int(a["family_ordinal"]))
		elif kind == "TECH-R102":
			state["result"] = rules.tech_cost_quote(int(a["family_ordinal"]), int(a["slot"]), int(a["selector"]))
		elif kind == "TECH-R103":
			state["result"] = rules.tech_accumulate_modifier(int(a["family_ordinal"]), int(a["slot"]), int(a["previous_modifier"]))
		elif kind == "AI-R001":
			state["result"] = SimRules.ai_recruit_choose(int(a["difficulty"]), int(a["funds"]), a["candidates"])
		elif kind == "AI-R002":
			if a.has("delivery"):
				state.result = mini(65535, int(a.stock) + AiRules.delivery(int(a.delivery), a.material, int(a.difficulty)))
			else:
				state.result = AiRules.opening_stock(int(a.stock), int(a.difficulty))
		elif kind == "AI-R003":
			if a.has("delta"):
				var requests := {"farm": int(a.score)}
				AiRules.add_request(requests, "farm", int(a.delta))
				state.result = requests.farm
			else:
				state.result = AiRules.choose(a.requests, a.active)
		elif kind == "AI-R004":
			if a.has("points"):
				state.result = AiRules.training_due(int(a.points), int(a.difficulty))
			else:
				state.result = AiRules.wealth(int(a.gold), a.stores)
		elif kind == "AI-R005":
			if a.has("distance"):
				state.result = AiRules.village_points(int(a.distance))
			else:
				state.result = AiRules.target(a.scores, a.assigned)
		else:
			push_error("Unhandled handoff command type: " + kind)
		history.append(state.duplicate(true))
	var observations: Array = []
	for obs: Dictionary in scene.get("observations", []):
		var snap: Dictionary = history[int(obs["after_command"])]
		observations.append(snap[str(obs["path"])])
	return observations
