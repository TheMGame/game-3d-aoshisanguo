extends RefCounted
## Store the simulation state of a unit. Models and shared unit definitions
## are rebuilt from this match's configuration, never read from a save file.

const Haul := preload("res://scripts/rts/economy/warehouse_transport.gd")
const Progress := preload("res://scripts/rts/units/combat_progress.gd")
const VALUES := {
	TYPE_STRING: ["kind", "material_kind", "intent", "field_action"],
	TYPE_VECTOR3: ["position", "rotation", "_shaft_platform"],
	TYPE_VECTOR2I: ["field_stand", "approach_goal", "_goal"],
	TYPE_RECT2I: ["approach_area"],
	TYPE_BOOL: ["alive", "visible", "in_training", "indoors", "entered_facility", "processing_goods",
			"resting", "farm_working", "felling", "collecting_plot", "waiting_material", "_mining",
			"_before_impact", "hungry"],
	TYPE_INT: ["side", "map_index", "home_city", "labor_level", "labor_xp", "cargo_material",
			"cargo_food", "plot_index", "_station_slot", "_station_index", "swing_steps",
			"labor_progress", "field_steps", "_index", "_subpixel", "_previous_pace"],
	TYPE_FLOAT: ["health", "training", "stamina", "plot_retry", "work_time", "harvest_clock", "return_delay",
			"unload_time", "_lowering", "_shaft_progress", "cooldown", "_draw_time", "_retry"],
}
const LINKS := ["garrison_gate", "interior", "cutting_tree", "delivery_target", "_shaft",
		"bow_target", "commander", "assigned", "transient_target", "clearing_site"]
const META := {"plague_city": TYPE_INT, "riot_city": TYPE_INT, "person_id": TYPE_INT, "spawn_search_cell": TYPE_VECTOR2I,
		"muster_city": TYPE_INT}


static func capture(unit: RtsUnit, ref_id: Callable) -> Dictionary:
	var state := {}
	if unit.kind == "general":
		state.military_title = unit.military_title
		state.military_loyalty = unit.military_loyalty
		if unit.ai_title_checked:
			state.ai_title_checked = true
	elif unit.summon_id >= 0 and unit.alive:
		state.summon_id = unit.summon_id
	elif (unit.kind in RtsUnit.UTILITY or unit.kind in RtsUnit.ARTILLERY) and not unit.magic.effects.is_empty():
		state.magic = unit.magic.capture()
	if unit.kind == "general" or unit.kind in RtsUnit.SOLDIERS:
		state.combat_level = unit.combat_level
		state.combat_xp = unit.combat_xp
		state.magic = unit.magic.capture()
		state.combat_condition = unit.combat_condition
		state.lacks_rations = unit.lacks_rations
	if unit.has_stances():
		state.stance = int(unit.stance)
		state.guard_map = unit.guard_map
		state.guard_origin = unit.guard_origin
		state.returning_to_post = unit.returning_to_post
	if unit.kind in RtsUnit.UTILITY:
		state.deployed = unit.deployed
		if unit.kind == "supply_cart" and unit.deployed:
			state.camp_health = true
		state.flight = unit.flight
		state.destination = unit.flight_goal
	if unit.is_ship() or unit.kind in ["kite_cart", "supply_cart"]:
		state.passengers = []
		for passenger in unit.passengers:
			state.passengers.append(ref_id.call(passenger))
	if unit.kind == "horse":
		state.warhorse = unit.warhorse
	if unit.mount != null:
		state.mount = ref_id.call(unit.mount)
	for fields: Array in VALUES.values():
		for key: String in fields:
			state[key] = unit.get(key)
	for key: String in LINKS:
		var target: Node3D = unit.get(key)
		state[key] = ref_id.call(target) if is_instance_valid(target) else -1
	for key: String in META:
		if unit.has_meta(key):
			state[key] = unit.get_meta(key)
	state.route = unit._route.duplicate()
	if unit.wall_lane >= 0:
		state.wall_lane = unit.wall_lane
		state.wall_offset = unit.wall_offset
	state.lane = unit._station_lane.duplicate()
	state.cargo_wine = unit.cargo_wine
	state.orders = []
	for order in unit.orders:
		state.orders.append({
			"kind": order.kind, "map_index": order.map_index, "point": order.point,
			"target": ref_id.call(order.target) if is_instance_valid(order.target) else -1,
			"option": order.option, "gate_key": order.gate_key, "passing_gate": order.passing_gate,
			"travel_key": order.travel_link.get("key", ""),
		})
		if order.village_scan_steps > 0:
			state.orders.back().village_scan_steps = order.village_scan_steps
		if order.kind == RtsOrder.Kind.PATROL:
			state.orders.back().patrol_path = order.patrol_path.duplicate()
			state.orders.back().patrol_home = order.patrol_home
		if order.kind == RtsOrder.Kind.HAUL:
			var row: Dictionary = state.orders.back()
			row.pickup = ref_id.call(order.pickup) if is_instance_valid(order.pickup) else -1
			row.recipient = ref_id.call(order.recipient) if is_instance_valid(order.recipient) else -1
			row.manifest = order.manifest.duplicate()
			row.remaining = order.remaining.duplicate()
	var model := unit._model
	state.model_position = model.position
	state.model_rotation = model.rotation
	if unit.remains != null:
		state.fallen_at = unit.remains.started
		state.fall_style = unit.remains.variant
	var anim := model.anim
	if anim != null and not anim.assigned_animation.is_empty():
		state.motion = {
			"action": model.current_action, "clip": String(anim.assigned_animation),
			"time": anim.current_animation_position, "playing": anim.is_playing(),
			"speed": anim.get_playing_speed() if anim.is_playing() else 1.0,
		}
	return state


static func valid(state: Dictionary, map_count: int) -> bool:
	if state.has("fallen_at") or state.has("fall_style"):
		if state.get("alive") or state.get("kind") not in RtsUnit.SOLDIERS + ["general", "commander", "worker"] \
				or not state.get("fallen_at") is float or not is_finite(state.fallen_at) \
				or state.fallen_at < 0 or not state.get("fall_style") is int or state.fall_style < 0 \
				or state.fall_style >= RtsUnit.Fallen.LIFETIMES.size():
			return false
	if state.has("wall_lane") or state.has("wall_offset"):
		if not state.get("wall_lane") is int or state.wall_lane < 0 or not state.get("wall_offset") is float \
				or not is_finite(state.wall_offset) or state.get("indoors") or state.get("in_training"):
			return false
	for type: int in VALUES:
		for key: String in VALUES[type]:
			# Older saves predate recoverable soldier attributes.
			if key in ["training", "stamina"] and not state.has(key):
				continue
			var value: Variant = state.get(key)
			if typeof(value) != type:
				return false
			if key in ["training", "stamina"] and (value < 0 or value > 100):
				return false
			if (type == TYPE_FLOAT and not is_finite(value)) or (type == TYPE_VECTOR3 and not value.is_finite()):
				return false
	# Legacy saves omit both values. A full bar can await the next promotion tick.
	if state.has("stance"):
		if not state.stance is int or state.stance not in RtsUnit.Stance.values() \
				or not state.get("guard_map") is int or state.guard_map < -1 or state.guard_map >= map_count \
				or not state.get("guard_origin") is Vector3 or not state.guard_origin.is_finite() \
				or not state.get("returning_to_post") is bool:
			return false
	if state.has("military_title") or state.has("military_loyalty"):
		if state.kind != "general" or not state.get("military_title") is int or state.military_title < -1 \
				or state.military_title >= preload("res://scripts/rts/units/general_titles.gd").NAMES.size() \
				or not state.get("military_loyalty") is int or state.military_loyalty < -1 or state.military_loyalty > 100:
			return false
	if state.has("ai_title_checked") and (state.kind != "general" or not state.ai_title_checked is bool):
		return false
	if state.has("camp_health") and (state.kind != "supply_cart" or not state.get("deployed", false) \
			or not state.camp_health is bool or not state.camp_health):
		return false
	if state.has("summon_id"):
		if not state.summon_id is int or state.summon_id not in [4, 13, 35] or not state.alive \
				or state.kind not in RtsUnit.SOLDIERS or state.has("person_id") or state.has("mount") or state.in_training:
			return false
	if state.has("magic"):
		var machine: bool = state.kind in RtsUnit.UTILITY or state.kind in RtsUnit.ARTILLERY
		if not machine and (not state.get("combat_level") is int or state.combat_level < 1 or state.combat_level > 9 \
				or (state.kind != "general" and state.kind not in RtsUnit.SOLDIERS)):
			return false
		if not RtsUnit.SkillState.valid(state.magic, state.kind == "general", 1 if machine else state.combat_level):
			return false
		if machine and state.magic.active.any(func(row): return row[0] < 43 or row[0] > 50):
			return false
	if state.has("combat_condition") or state.has("lacks_rations"):
		if state.kind != "general" and state.kind not in RtsUnit.SOLDIERS:
			return false
		if not state.get("combat_condition") is int or state.combat_condition < 0 or state.combat_condition > 100 \
				or not state.get("lacks_rations") is bool:
			return false
	if state.has("combat_level") or state.has("combat_xp"):
		var general: bool = state.kind == "general"
		if not general and state.kind not in RtsUnit.SOLDIERS:
			return false
		if not state.get("combat_level") is int or not state.get("combat_xp") is int:
			return false
		if not Progress.valid(general, state.combat_level, state.combat_xp):
			return false
	for key: String in LINKS:
		if not state.get(key) is int or state[key] < -1:
			return false
	for key: String in META:
		if state.has(key) and typeof(state[key]) != META[key]:
			return false
	if state.has("muster_city") and (state.muster_city < 0 or state.muster_city >= map_count or state.muster_city == 1):
		return false
	for key in ["plague_city", "riot_city"]:
		if state.has(key) and (state.kind != "worker" or state[key] < 0 or state[key] >= map_count):
			return false
	if state.kind == "horse" and not state.get("warhorse") is bool:
		return false
	if state.has("mount") and (not state.mount is int or state.mount < 0 or state.kind == "horse" or state.kind in RtsUnit.ENGINES):
		return false
	if state.kind in RtsUnit.UTILITY:
		if not state.get("deployed") is bool or not state.get("flight") is float or not is_finite(state.flight) \
				or state.flight < 0 or not state.get("destination") is Vector3 or not state.destination.is_finite():
			return false
		if state.deployed and state.kind not in ["ladder", "supply_cart"]:
			return false
		if state.flight > 0 and (state.kind not in ["kite_cart", "lantern_cart"] or state.flight > 20 \
				or state.position.distance_to(state.destination) > 38 or state.indoors or not state.alive):
			return false
	if state.kind in ["reed_ship", "tower_ship", "kite_cart", "supply_cart"]:
		if (state.kind in ["reed_ship", "tower_ship"] and state.map_index != 1) or not state.get("passengers") is Array or state.has("mount"):
			return false
		for ref in state.passengers:
			if not ref is int or ref < 0:
				return false
	elif state.kind not in ["worker", "horse"] and state.kind not in RtsUnit.MILITARY and state.kind not in RtsUnit.UTILITY:
		return false
	if state.map_index < 0 or state.map_index >= map_count or state.home_city < 0 or state.home_city >= map_count:
		return false
	if not state.get("cargo_wine", 0) is int or state.get("cargo_wine", 0) < 0 or state.get("cargo_wine", 0) > 65535:
		return false
	if state.side < 0 or state.side >= map_count or state.cargo_material < 0 or state.cargo_food < 0:
		return false
	if not state.get("route") is Array or state._index < 0 or state._index > state.route.size():
		return false
	for cell in state.route:
		if not cell is Vector2i:
			return false
	if not state.get("lane") is Array or state._station_index < 0 or state._station_index > maxi(0, state.lane.size() - 1):
		return false
	for point in state.lane:
		if not point is Vector3 or not point.is_finite():
			return false
	for key in ["model_position", "model_rotation"]:
		if not state.get(key) is Vector3 or not state[key].is_finite():
			return false
	if state.has("motion"):
		var motion: Variant = state.motion
		if not motion is Dictionary or not motion.get("action") is String or not motion.get("clip") is String \
				or not motion.get("playing") is bool or not motion.get("time") is float or not is_finite(motion.time) \
				or not motion.get("speed") is float or not is_finite(motion.speed):
			return false
	if not state.get("orders") is Array:
		return false
	for order in state.orders:
		if not order is Dictionary or not order.get("kind") is int or order.kind < 0 or order.kind >= RtsOrder.Kind.size() \
				or not order.get("map_index") is int or order.map_index < 0 or order.map_index >= map_count \
				or not order.get("point") is Vector3 or not order.point.is_finite() \
				or not order.get("target") is int or order.target < -1 or not order.get("option") is String \
				or not order.get("gate_key") is String or not order.get("travel_key") is String or not order.get("passing_gate") is bool:
			return false
		if order.has("village_scan_steps") and (order.kind not in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE] \
				or not order.village_scan_steps is int or order.village_scan_steps < 0 or order.village_scan_steps > 74):
			return false
		if order.kind == RtsOrder.Kind.PATROL:
			if (state.kind != "general" and state.kind not in RtsUnit.SOLDIERS) or state.has("summon_id") \
					or order.target != -1 or not order.get("patrol_path") is Array or not order.get("patrol_home") is int \
					or order.patrol_home < -1 or order.patrol_home > order.patrol_path.size() \
					or (order.patrol_home >= 0 and order.patrol_path.is_empty()):
				return false
			for waypoint in order.patrol_path:
				if not waypoint is Vector3 or not waypoint.is_finite():
					return false
		if order.kind == RtsOrder.Kind.HAUL:
			if state.kind != "worker" or order.option not in ["once", "repeat"] or not order.get("pickup") is int \
					or not order.get("recipient") is int or not Haul.valid_counts(order.get("manifest")) \
					or not Haul.valid_counts(order.get("remaining")) or order.manifest.max() == 0:
				return false
			for i in Haul.GOODS.size():
				if order.remaining[i] > order.manifest[i]:
					return false
	return true


static func spawn(game: RtsMatch, state: Dictionary) -> RtsUnit:
	if not game.config.units.has(state.kind):
		return null
	var person_id: int = state.get("person_id", -1)
	if state.kind == "general" and state.has("person_id") and not game.config.generals.has(person_id):
		return null
	var unit := game.spawn_unit(state.kind, state.side, state.map_index, state.position, person_id)
	unit.summon_id = state.get("summon_id", -1)
	if state.kind == "general":
		unit.ai_title_checked = state.get("ai_title_checked", false)
		unit.military_title = state.get("military_title", -1)
		unit.military_loyalty = state.get("military_loyalty", -1)
	elif state.kind in RtsUnit.UTILITY or state.kind in RtsUnit.ARTILLERY:
		if state.has("magic") and not unit.magic.restore(unit, state.magic):
			return null
	# Rebuild derived stats and skills before applying the saved HP and alive flag.
	if state.kind == "general" or state.kind in RtsUnit.SOLDIERS:
		unit.restore_combat(state.get("combat_level", 1), state.get("combat_xp", 0))
		if state.has("magic") and not unit.magic.restore(unit, state.magic):
			return null
		unit.combat_condition = state.get("combat_condition", 50)
		unit.lacks_rations = state.get("lacks_rations", state.get("hungry", false))
	if unit.has_stances():
		unit.stance = state.get("stance", RtsUnit.Stance.ATTACK)
		unit.guard_map = state.get("guard_map", -1)
		unit.guard_origin = state.get("guard_origin", Vector3.ZERO)
		unit.returning_to_post = state.get("returning_to_post", false)
	if state.get("warhorse", false):
		unit.set_warhorse(game.config.profiles["MODEL-185"])
	# Spawn avoids occupied cells. A saved position can be mid-stride or
	# inside a foundation that the unit was in the process of leaving.
	for fields: Array in VALUES.values():
		for key: String in fields:
			if state.has(key):
				unit.set(key, state[key])
	for key: String in META:
		if state.has(key):
			unit.set_meta(key, state[key])
	if not game.config.has("skirmish"):
		unit.add_general_nameplate()
	elif unit.side > 0 and unit.map_index != unit.home_city:
		unit.set_team_color(game.faction_color(unit.side))
	return unit


static func restore(game: RtsMatch, unit: RtsUnit, state: Dictionary, resolve: Callable) -> void:
	if unit.kind in RtsUnit.UTILITY:
		unit.deployed = state.deployed
		unit.flight = state.flight
		unit.flight_goal = state.destination
		if unit.deployed:
			if unit.kind == "supply_cart" and unit.alive:
				# Legacy camps stored cart HP. Rebuild the derived maximum and
				# scale that old health once, keeping newer snapshots exact.
				unit.refresh_research()
				if state.has("camp_health"):
					unit.health = state.health
			unit._model.deploy(true)
		if unit.flight > 0:
			RtsMatch.Siege.advance(game, unit, 0.0)
	unit.cargo_wine = state.get("cargo_wine", 0)
	unit._route.assign(state.route)
	unit.wall_lane = state.get("wall_lane", -1)
	unit.wall_offset = state.get("wall_offset", 0.0)
	unit._station_lane.assign(state.lane)
	unit.garrison_gate = resolve.call(state.garrison_gate)
	unit.interior = resolve.call(state.interior) as RtsStructure
	unit.cutting_tree = resolve.call(state.cutting_tree) as WoodSource
	unit.delivery_target = resolve.call(state.delivery_target) as RtsStructure
	unit._shaft = resolve.call(state._shaft) as WoodSource
	unit.bow_target = resolve.call(state.bow_target)
	unit.commander = resolve.call(state.commander) as RtsUnit
	unit.assigned = resolve.call(state.assigned) as RtsStructure
	unit.transient_target = resolve.call(state.transient_target)
	unit.clearing_site = resolve.call(state.clearing_site) as RtsStructure
	if unit.cutting_tree != null:
		unit.cutting_tree.show_cutter(unit, true)
	if unit._shaft == null or unit._shaft.mine == null:
		unit._shaft = null
		unit._mining = false
	elif unit._mining:
		unit._shaft.mine.change_crew(1)
	# Do not reissue orders. Doing so clears progress and may debit a job twice.
	for row: Dictionary in state.orders:
		var order := RtsOrder.new(row.kind, row.map_index, row.point, resolve.call(row.target), row.option)
		order.village_scan_steps = row.get("village_scan_steps", 0)
		if order.kind == RtsOrder.Kind.PATROL:
			order.patrol_path.assign(row.patrol_path)
			order.patrol_home = row.patrol_home
		if order.kind == RtsOrder.Kind.HAUL:
			order.pickup = resolve.call(row.pickup) as RtsStructure
			order.recipient = resolve.call(row.recipient) as Node3D
			order.manifest = row.manifest.duplicate()
			order.remaining = row.remaining.duplicate()
		order.gate_key = row.gate_key
		# The unit may be crossing the wall after already leaving the field.
		order.passing_gate = row.passing_gate
		if not row.travel_key.is_empty():
			for link: Dictionary in game.passages.links:
				if link.from == unit.map_index and link.key == row.travel_key:
					order.travel_link = link
					break
		unit.orders.append(order)
	if unit.in_training and not state.has("training"):
		# Legacy saves placed the worker model directly in the yard.
		unit.hide()
	unit._model.position = Vector3.ZERO if unit.in_training else state.model_position
	unit._model.rotation = state.model_rotation
	if state.has("fallen_at") and unit._model.anim != null:
		unit.show_remains(state.fallen_at, state.fall_style, game.elapsed)
	elif state.has("motion") and unit._model.anim != null:
		_restore_motion(unit, state.motion)
		unit._before_impact = state._before_impact


static func _restore_motion(unit: RtsUnit, motion: Dictionary) -> void:
	var model := unit._model
	# Workshop and pen clips are installed lazily along with their tools.
	if unit.kind == "worker" and model.props.has("Hammer") and motion.clip.begins_with("craft/"):
		unit._tools = RtsUnit.WorkshopTools.new(model)
		if unit.processing_goods:
			unit._tools.work("food" if motion.clip == "craft/pound" else "wine")
	if not model.anim.has_animation(motion.clip):
		return
	model.play(motion.action, motion.speed, 0.0, motion.clip)
	if unit.kind == "worker":
		unit.play(motion.action)
	model.anim.seek(motion.time, true)
	if not motion.playing:
		model.anim.pause()
	if unit._load_visual != null and unit._lowering >= 0.0:
		unit._load_visual.lower(model, unit._lowering)
