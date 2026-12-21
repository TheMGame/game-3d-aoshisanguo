extends RefCounted
## Store the simulation state of a unit. Models and shared unit definitions
## are rebuilt from this match's configuration, never read from a save file.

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
const META := {"person_id": TYPE_INT, "spawn_search_cell": TYPE_VECTOR2I}


static func capture(unit: RtsUnit, ref_id: Callable) -> Dictionary:
	var state := {}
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
	state.orders = []
	for order in unit.orders:
		state.orders.append({
			"kind": order.kind, "map_index": order.map_index, "point": order.point,
			"target": ref_id.call(order.target) if is_instance_valid(order.target) else -1,
			"option": order.option, "gate_key": order.gate_key, "passing_gate": order.passing_gate,
			"travel_key": order.travel_link.get("key", ""),
		})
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
	for key: String in LINKS:
		if not state.get(key) is int or state[key] < -1:
			return false
	for key: String in META:
		if state.has(key) and typeof(state[key]) != META[key]:
			return false
	if state.kind != "worker" and state.kind not in RtsUnit.MILITARY:
		return false
	if state.map_index < 0 or state.map_index >= map_count or state.home_city < 0 or state.home_city >= map_count:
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
	return true


static func spawn(game: RtsMatch, state: Dictionary) -> RtsUnit:
	if not game.config.units.has(state.kind):
		return null
	var person_id: int = state.get("person_id", -1)
	if state.kind == "general" and state.has("person_id") and not game.config.generals.has(person_id):
		return null
	var unit := game.spawn_unit(state.kind, state.side, state.map_index, state.position, person_id)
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
		unit.set_team_color(game.city_color(unit.home_city))
	return unit


static func restore(game: RtsMatch, unit: RtsUnit, state: Dictionary, resolve: Callable) -> void:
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
