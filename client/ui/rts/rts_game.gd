extends Control

signal work_order_accepted(screen: Vector2)
signal attack_order_accepted(screen: Vector2)

const INK := Color("#f1e5cd")
const MUTED := Color("#b9b39f")
const GOLD := Color("#e0bb79")
const PANEL := Color("#2a231c")
const PAPER_INK := Color("#382518")
const CLOTH := preload("res://ui/assets/hud/cloth.png")
const CITY_CLOTH := Rect2(0, 0, 150, 162)
const SELECTION_CLOTH := Rect2(150, 0, 416, 162)
const COMMAND_CLOTH := Rect2(566, 0, 84, 162)
const BATTLE_CLOTH := Rect2(650, 0, 150, 162)
const TOP := preload("res://ui/assets/hud/top.png")
const RESOURCE_ROW := preload("res://ui/assets/hud/resource_row.png")
const Look := preload("res://ui/rts/ui_skin.gd")
const BUILDINGS := ["house", "farm", "workshop", "warehouse", "barracks", "spear_barracks", "bow_barracks"]
const BUILDING_ICONS := {"office": "county_office", "arch": "recruit_arch", "camp": "supply_camp",
	"gate": "city_gate", "village": "house"}
const CONTROL_FILE := "user://rts_controls.cfg"
const EDGE_SCROLL_RATIO := 0.06
const EDGE_SCROLL_RELEASE_PADDING := 14.0
const WHEEL_PAN_STEP := 0.1
const DEFAULT_KEYS := {"idle": KEY_PERIOD, "attack_move": KEY_A, "stop": KEY_S, "house": KEY_H, "barracks": KEY_B}
const ACTION_LABELS := {"idle": "闲置民夫", "attack_move": "攻击移动", "stop": "停止", "house": "放置民居", "barracks": "放置兵营"}

@onready var match_game: RtsMatch = $Match

var selected_units: Array[RtsUnit] = []
var selected_building: RtsStructure
var selected_resource: WoodSource
var selected_city := -1
var groups: Dictionary[int, Array] = {}
var order_mode := ""
const RESOURCE_NAMES := {"gold": "金钱", "wood": "木材", "grain": "谷物", "iron": "铁", "meat": "生肉", "food": "食物", "wine": "酒"}
var _overlay: RtsMapView
var _top_strip: Control
var _bottom_strip: Control
var _city_minimap: RtsMinimap
var _city_heading: Label
var _city_tabs: Dictionary[int, Button] = {}
var _hud: Control
var _resources: VBoxContainer
var _resource_values: Dictionary[String, Label] = {}
var _map_name: Label
var _help: PanelContainer
var _objective: Label
var _selection_title: Label
var _dossier := HBoxContainer.new()
var _farm_panel := preload("res://ui/rts/farm_panel.gd").new()
var _recruits := preload("res://ui/rts/recruit_queue.gd").new()
var _selection: Label
var _selection_icon: TextureRect
var _selection_meter: ProgressBar
var _portrait_scroll: ScrollContainer
var _portrait_grid: HFlowContainer
var _portrait_key := ""
var _portrait_meters: Dictionary[RtsUnit, ProgressBar] = {}
var _report: Label
var _command_title: Label
var _command_row: GridContainer
var _build_menu := false
var _group_tabs: Array[Button] = []
var _pause_button: Button
var _speed_button: Button
var _state_key := ""
var _report_left := 0.0
var _last_group := -1
var _group_press := 0
var _idle_cursor := 0
var _keys: Dictionary = DEFAULT_KEYS.duplicate()
var _binding := ""
var _pause_overlay: ColorRect
var _binding_buttons: Dictionary = {}
var _key_hint: Label
var _idle_button: Button
var _edge_cursor := Vector2.INF
var _edge_direction := Vector2.ZERO
var _pointer_confined := false
var _double_click_pending := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_window().mouse_exited.connect(_clear_edge_cursor)
	get_window().focus_exited.connect(_release_pointer)
	_load_bindings()
	_build_ui()
	match_game.notice.connect(_announce)
	match_game.ended.connect(_end_screen)
	if match_game.maps.size() == 1:
		_announce("左键选择民夫，右键地面移动，右键树木或铁矿采集。")
	else:
		_announce("牌楼可招募民夫。县衙前的校尉与三名军士可出城。")


func _process(delta: float) -> void:
	if match_game.maps.is_empty():
		return
	_overlay.cursor = get_viewport().get_mouse_position()
	_report_left = maxf(0.0, _report_left - delta)
	_report.visible = _report_left > 0
	_prune_selection()
	_refresh_text()
	if not match_game.paused and not match_game.finished:
		_pan(delta)
	if DisplayServer.get_name() != "headless":
		_update_troop_animations()


func _update_troop_animations() -> void:
	var cam := match_game.camera()
	var frame := cam.get_viewport().get_visible_rect()
	var pixels := frame.size.y if cam.keep_aspect == Camera3D.KEEP_HEIGHT else frame.size.x
	# Include the rider, weapons and cast shadow before the feet enter the view.
	var margin := 5.0 * pixels / cam.size
	for unit in match_game.units:
		if unit.kind not in RtsUnit.SOLDIERS and unit.kind not in ["general", "commander"]:
			continue
		var shown := unit.map_index == match_game.active_map and unit.is_visible_in_tree()
		if shown and cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
			shown = frame.grow(margin * unit.display_scale).has_point(cam.unproject_position(unit.global_position))
		unit.set_loop_visible(shown)


func _exit_tree() -> void:
	_release_pointer()


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_edge_cursor = event.position
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		# A panel can consume the release before the world gets it.
		_clear_drag.call_deferred()
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if not match_game.paused and not match_game.finished and get_viewport_rect().has_point(event.position):
			_confine_pointer()


func _confine_pointer() -> void:
	if _pointer_confined or Input.mouse_mode != Input.MOUSE_MODE_VISIBLE or not get_window().has_focus():
		return
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CONFINED
	_pointer_confined = Input.mouse_mode == Input.MOUSE_MODE_CONFINED


func _release_pointer() -> void:
	if _pointer_confined and Input.mouse_mode == Input.MOUSE_MODE_CONFINED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_pointer_confined = false
	_clear_edge_cursor()



func _clear_drag() -> void:
	_overlay.drag_from = Vector2.INF
	_double_click_pending = false


func _clear_edge_cursor() -> void:
	_edge_cursor = Vector2.INF
	_edge_direction = Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if match_game.finished:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_key(event)
	elif event is InputEventMouseButton:
		_mouse(event)


func _key(event: InputEventKey) -> void:
	var code := event.physical_keycode
	if not _binding.is_empty():
		_handle_binding(code)
		get_viewport().set_input_as_handled()
		return
	if match_game.paused and code != KEY_ESCAPE:
		return
	var action: Variant = _keys.find_key(code)
	match action:
		"idle": _focus_idle()
		"attack_move": _set_mode("attack_move")
		"stop": _stop()
		"house", "barracks": _set_mode(action)
	if action != null:
		get_viewport().set_input_as_handled()
		return
	match code:
		KEY_ESCAPE:
			if order_mode != "":
				_set_mode("")
			elif _build_menu:
				_close_build_menu()
			else:
				_toggle_pause()
		KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F9:
			_switch_from_hud(int(event.physical_keycode) - KEY_F1)
		_:
			if event.physical_keycode >= KEY_0 and event.physical_keycode <= KEY_9:
				_group(int(event.physical_keycode) - KEY_0, event.ctrl_pressed, event.alt_pressed)
			else:
				return
	get_viewport().set_input_as_handled()


func _mouse(event: InputEventMouseButton) -> void:
	var screen := event.position
	var index := match_game.active_map
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			match_game.set_zoom(0.88)
		MOUSE_BUTTON_WHEEL_DOWN:
			match_game.set_zoom(1.14)
		MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if event.pressed and not match_game.paused:
				var direction := Vector2.RIGHT if event.button_index == MOUSE_BUTTON_WHEEL_RIGHT else Vector2.LEFT
				match_game.camera_rig().pan_wheel(direction, WHEEL_PAN_STEP * event.factor)
		MOUSE_BUTTON_LEFT:
			if event.pressed:
				if order_mode != "":
					_use_mode(screen, event.shift_pressed)
				else:
					_overlay.drag_from = screen
					_double_click_pending = event.double_click
			elif _overlay.drag_from.is_finite():
				var from := _overlay.drag_from
				var double_click := _double_click_pending
				_clear_drag()
				if screen.distance_to(from) > 7:
					_box_select(Rect2(from, screen - from).abs(), event.shift_pressed)
				else:
					_click_select(screen, event.shift_pressed, double_click)
		MOUSE_BUTTON_RIGHT:
			if event.pressed:
				if order_mode != "":
					_set_mode("")
				else:
					var point := match_game.ground_point(screen)
					_context(screen, point, index, event.shift_pressed)
		_:
			return
	get_viewport().set_input_as_handled()


func _click_select(screen: Vector2, additive: bool, double_click := false) -> void:
	var picked := _unit_at(screen, 0)
	if picked != null:
		var members: Array[RtsUnit] = [picked]
		if picked.kind in ["commander", "general"]:
			for unit in match_game.units:
				if unit.commander == picked and _selectable(unit):
					members.append(unit)
		_choose(members, additive)
		return
	var point := match_game.ground_point(screen)
	var item := _structure_at(screen, point, 0)
	var city := match_game.city_at_screen(screen) if item == null else -1
	if city >= 0:
		_select_city(city, double_click)
		return
	if not additive:
		_choose([], false)
	if item != null:
		selected_building = item
		selected_city = -1
		_state_key = ""
	elif not additive:
		selected_resource = _tree_at(screen)


func _box_select(box: Rect2, additive: bool) -> void:
	var cam := match_game.camera()
	var found: Array[RtsUnit] = []
	for unit in match_game.units:
		if _selectable(unit) and unit.map_index == match_game.active_map and not unit.inside_mine():
			# A narrow drag across the upper torso should also select a small worker.
			var waist := cam.unproject_position(unit.mine_position() + Vector3.UP * 0.85 * unit.display_scale)
			var chest := cam.unproject_position(unit.mine_position() + Vector3.UP * 1.55 * unit.display_scale)
			if box.has_point(waist) or box.has_point(chest):
				found.append(unit)
	_choose(found, additive)


func _choose(picked: Array[RtsUnit], additive: bool) -> void:
	if not additive:
		for unit in selected_units:
			unit.select(false)
		selected_units.clear()
	selected_building = null
	selected_resource = null
	selected_city = -1
	if _build_menu:
		_set_mode("")
	_build_menu = false
	if order_mode == "rally":
		_set_mode("")
	for unit in picked:
		if not selected_units.has(unit):
			selected_units.append(unit)
			unit.select(true)
	_state_key = ""


func _has_delivery(index: int) -> bool:
	for unit in selected_units:
		if _selectable(unit) and unit.kind == "worker" and unit.cargo_material > 0 and unit.home_city == index:
			return true
	return false


func _is_delivery_target(site: RtsStructure) -> bool:
	return site != null and site.kind in ["arch", "warehouse"] and site.is_complete() and _has_delivery(site.map_index)


# Hover and rally placement must agree when a canopy overlaps a building.
# The arch itself is a separate target that restores its default flag.
func _work_at(screen: Vector2, point: Vector3, arch: RtsStructure = null) -> Node3D:
	var site := _structure_at(screen, point, 0)
	if site != null:
		if not site.is_complete() and site.entrance == null:
			if arch == null and order_mode.is_empty() and selected_units.any(
					func(u): return u.kind == "worker" and u.map_index == site.map_index):
				return site
			return null
		if site == arch or (site.is_complete() and (site.kind in ["farm", "workshop"] or site.data.has("trains"))):
			return site
		# A mixed selection uses the worker cursor, but its regulars can still promote.
		if arch == null and order_mode.is_empty() and site.kind == "elite_barracks" and site.is_complete() \
				and selected_units.any(func(u): return u.kind in RtsUnit.REGULARS and u.map_index == site.map_index):
			return site
		if arch == null and _is_delivery_target(site):
			return site
		if arch != null or site.entrance == null:
			return null
	return _tree_at(screen)


func _set_rally(item: RtsStructure, point: Vector3, screen := Vector2.INF) -> void:
	if match_game.paused or match_game.finished or item.side != 0 or not item.is_complete() or not point.is_finite():
		return
	var region := match_game.maps[item.map_index]
	if not region.playable_cells.has_point(region.world_to_cell(point)):
		_announce("请在本城内设置集结点。")
		return
	var target: Node3D
	var message := "已设置集结点。"
	if item.is_barracks():
		var destination := region.world_to_cell(point)
		var school := _structure_at(screen, point, 0) if item.data.has("trains") and screen.is_finite() else null
		var exit := match_game._spawn_point(item)
		if school != null and school.kind == "elite_barracks" and school.is_complete() and school.map_index == item.map_index:
			if region.reachable_contact(school.occupied, exit, [], school.areas) == Vector2i(-1, -1):
				_announce("出营后无法到达这座精锐兵营。")
				return
			target = school
			message = "新兵结训后将自动前往精锐兵营。"
		else:
			if not region.is_open(destination) or region.route(exit, destination).is_empty():
				_announce("请在本城选择出营后能到达的空地。")
				return
			point = region.cell_center(destination)
	elif item.kind == "arch" and screen.is_finite():
		target = _work_at(screen, point, item)
		if target == item:
			target = null
			point = item.default_rally
			message = "已恢复牌楼前的集结点。"
		elif target is RtsStructure:
			message = "新民夫将进入%s。" % target.data.label
		elif target is WoodSource:
			message = "新民夫将自动伐木。" if target.resource_kind == "wood" else "新民夫将自动采铁。"
	item.rally_target = target
	item.rally = target.position if target != null else point
	if target != null:
		work_order_accepted.emit(screen)
	_announce(message)


func _context(screen: Vector2, point: Vector3, index: int, queued: bool) -> void:
	if selected_units.is_empty():
		if selected_building != null and selected_building.map_index == index:
			_set_rally(selected_building, point, screen)
		return
	var enemy := _unit_at(screen, 1)
	var enemy_structure := _structure_at(screen, point, 1)
	var friendly := _structure_at(screen, point, 0)
	var tree := _tree_at(screen)
	var link := match_game.exit_at(index, point)
	if link.is_empty() and enemy == null and enemy_structure == null and friendly == null and tree == null:
		var blocked_edge := match_game.blocked_edge_at(index, point)
		if not blocked_edge.is_empty():
			_announce("%s，陆军无法通过。" % blocked_edge)
			return
		link = match_game.city_entry_at(index, screen, point)
	var accepted_work := false
	var accepted_attack := false
	for i in selected_units.size():
		var unit := selected_units[i]
		var destination := index
		var target: Node3D
		var option := ""
		var kind := RtsOrder.Kind.MOVE
		if enemy != null and unit.kind != "worker":
			kind = RtsOrder.Kind.ATTACK
			target = enemy
		elif enemy_structure != null and unit.kind != "worker":
			kind = RtsOrder.Kind.CAPTURE if enemy_structure.kind == "village" else RtsOrder.Kind.ATTACK
			target = enemy_structure
		elif friendly != null and friendly.is_complete() and friendly.is_barracks():
			kind = RtsOrder.Kind.TRAIN
			target = friendly
			option = match_game.barracks.course(friendly, unit)
		elif friendly != null and friendly.entrance == null and unit.kind == "worker":
			target = friendly
			if not friendly.is_complete():
				kind = RtsOrder.Kind.BUILD
			elif friendly.kind == "farm":
				kind = RtsOrder.Kind.FARM
			elif friendly.kind == "workshop":
				kind = RtsOrder.Kind.WORKSHOP
			elif friendly.kind == "camp" and unit.cargo_food > 0:
				kind = RtsOrder.Kind.UNLOAD_FOOD
		elif tree != null and unit.kind == "worker":
			kind = RtsOrder.Kind.GATHER
			option = tree.resource_kind
			target = tree
		elif not link.is_empty():
			destination = int(link.to)
		var goal := point + _formation(i, selected_units.size())
		if is_instance_valid(target):
			goal = target.position
		elif not link.is_empty():
			goal = link.exit + _formation(i, selected_units.size())
		var order := RtsOrder.new(kind, destination, goal, target, option)
		if destination != index:
			order.gate_key = link.key
		if not match_game.command(unit, order, queued):
			continue
		match kind:
			RtsOrder.Kind.ATTACK:
				accepted_attack = true
			RtsOrder.Kind.CAPTURE:
				if RtsCombat.village_requires_attack(enemy_structure):
					accepted_attack = true
				else:
					accepted_work = true
			RtsOrder.Kind.GATHER, RtsOrder.Kind.FARM, RtsOrder.Kind.WORKSHOP, RtsOrder.Kind.TRAIN, RtsOrder.Kind.BUILD:
				accepted_work = true
	if accepted_attack:
		attack_order_accepted.emit(screen)
	elif accepted_work:
		work_order_accepted.emit(screen)
	if accepted_attack or not accepted_work or not _overlay.worker_style:
		_mark_order(point)


func _use_mode(screen: Vector2, queued: bool) -> void:
	var index := match_game.active_map
	var point := match_game.ground_point(screen)
	if match_game.config.buildings.has(order_mode):
		var item := match_game.build(order_mode, index, point, selected_units, queued)
		if item == null:
			return
		_announce("%s已放置，民夫将前往施工。" % item.data.label)
	elif order_mode == "rally" and selected_building != null:
		_set_rally(selected_building, point, screen)
	elif order_mode == "attack_move":
		var attacked := false
		for i in selected_units.size():
			var unit := selected_units[i]
			var kind := RtsOrder.Kind.ATTACK_MOVE if unit.kind != "worker" else RtsOrder.Kind.MOVE
			if match_game.command(unit, RtsOrder.new(kind, index, point + _formation(i, selected_units.size())), queued):
				attacked = attacked or kind == RtsOrder.Kind.ATTACK_MOVE
		if attacked:
			attack_order_accepted.emit(screen)
	elif order_mode == "supply":
		var item := _structure_at(screen, point, 0)
		if item == null or not item.kind in ["warehouse", "camp"]:
			_announce("请选择仓库装粮或行营卸粮。")
			return
		var kind := RtsOrder.Kind.LOAD_FOOD if item.kind == "warehouse" else RtsOrder.Kind.UNLOAD_FOOD
		for unit in selected_units:
			match_game.command(unit, RtsOrder.new(kind, index, item.position, item), queued)
	if not (_overlay.worker_style and order_mode == "rally" and selected_building != null and selected_building.rally_target != null):
		_mark_order(point)
	if not queued:
		order_mode = ""
		_overlay.preview = ""


func _selectable(unit: RtsUnit) -> bool:
	return is_instance_valid(unit) and unit.alive and unit.side == 0 and not unit.in_training and not unit.indoors


func _unit_at(screen: Vector2, side: int) -> RtsUnit:
	var best := INF
	var closest: RtsUnit
	var cam := match_game.camera()
	for unit in match_game.units:
		if unit.visible and unit.alive and not unit.in_training and not unit.indoors and not unit.inside_mine() and (unit.side == 0 if side == 0 else unit.side > 0) and unit.map_index == match_game.active_map and match_game.maps[unit.map_index].is_explored(unit.position):
			var feet := cam.unproject_position(unit.mine_position())
			var head := cam.unproject_position(unit.mine_position() + Vector3.UP * 2.1 * unit.display_scale)
			var distance := screen.distance_to(Geometry2D.get_closest_point_to_segment(screen, feet, head))
			if distance > clampf(feet.distance_to(head) * 0.42, 7.0, 23.0):
				continue
			if distance < best:
				best = distance
				closest = unit
	return closest


func _structure_at(screen: Vector2, point: Vector3, side: int) -> RtsStructure:
	var index := match_game.active_map
	var camera := match_game.camera()
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var cell := match_game.maps[index].world_to_cell(point)
	var best := INF
	var visual: RtsStructure
	var footprint_target: RtsStructure
	var work_target: RtsStructure
	var work_distance := INF
	for item in match_game.structures:
		if (item.side == 0) != (side == 0) or item.map_index != index or item.destroyed or not item.visible:
			continue
		var hit := item.ray_hit_distance(origin, direction)
		if hit < best:
			best = hit
			visual = item
		if item.covers(Rect2i(cell, Vector2i.ONE)):
			footprint_target = item
		# A neighbour's actual geometry or foundation wins over a gap in a work area.
		if side == 0 and visual == null and footprint_target == null:
			var distance := item.work_hit_distance(origin, direction, point)
			if distance < work_distance:
				work_distance = distance
				work_target = item
	if visual != null:
		return visual
	return footprint_target if footprint_target != null else work_target


func _tree_at(screen: Vector2) -> WoodSource:
	var best := 26.0
	var front := -INF
	var closest: WoodSource
	var cam := match_game.camera()
	var origin := cam.project_ray_origin(screen)
	var ray := cam.project_ray_normal(screen)
	var region := match_game.maps[match_game.active_map]
	for child in region.wood_sources.get_children():
		var tree := child as WoodSource
		if tree.remaining > 0 and tree.visible and region.is_explored(tree.position):
			if tree.mine_hit(origin, ray):
				return tree
			var height := 1.2 if tree.resource_kind == "iron" else float(tree.get_meta("canopy_height", 2.6)) * tree.scale.y
			var root_point := cam.unproject_position(tree.position)
			var crown_point := cam.unproject_position(tree.position + Vector3.UP * height)
			var fallen := tree.get_node_or_null("FelledTree") as Node3D
			if fallen != null and fallen.visible:
				crown_point = cam.unproject_position(fallen.to_global(Vector3(0.3, 0.18, 3.21)))
			var nearest := Geometry2D.get_closest_point_to_segment(screen, root_point, crown_point)
			var distance := nearest.distance_to(screen)
			# Rows in the orthographic view can project onto the same trunk.
			if distance < best or (is_equal_approx(distance, best) and root_point.y > front):
				best = distance
				front = root_point.y
				closest = tree
	return closest


func _formation(index: int, count: int) -> Vector3:
	if count <= 1:
		return Vector3.ZERO
	var columns := ceili(sqrt(count))
	var row := floori(float(index) / columns)
	return Vector3((index % columns - (columns - 1) * 0.5) * 1.65, 0, row * 1.7)


func _pan(delta: float) -> void:
	var direction := Vector2(
		float(Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_UP) or (not _build_menu and Input.is_physical_key_pressed(KEY_W))))
	var bounds := get_viewport_rect()
	var pointer := _edge_cursor
	if _pointer_confined:
		# A letterboxed window can receive the pointer beyond the rendered viewport.
		pointer = _overlay.cursor.clamp(bounds.position, bounds.end - Vector2.ONE)
	if bounds.has_point(pointer):
		var cursor := pointer - bounds.position
		var margin := clampf(minf(bounds.size.x, bounds.size.y) * EDGE_SCROLL_RATIO, 32.0, 100.0)
		_edge_direction = Vector2(
			_edge_axis(cursor.x, bounds.size.x, margin, _edge_direction.x),
			_edge_axis(cursor.y, bounds.size.y, margin, _edge_direction.y))
	else:
		_edge_direction = Vector2.ZERO
	direction = (direction + _edge_direction).clamp(-Vector2.ONE, Vector2.ONE)
	match_game.camera_rig().pan_screen(direction, delta)


func _edge_axis(offset: float, extent: float, margin: float, previous: float) -> float:
	var start := margin + EDGE_SCROLL_RELEASE_PADDING if previous < 0.0 else margin
	var end := margin + EDGE_SCROLL_RELEASE_PADDING if previous > 0.0 else margin
	if offset < start:
		return -1.0
	if offset >= extent - end:
		return 1.0
	return 0.0


func _switch_from_hud(index: int) -> void:
	if not match_game.paused and not match_game.finished and match_game.can_select_map(index):
		_switch(index)


func _switch(index: int) -> void:
	if not match_game.can_view(index):
		return
	if index != 1:
		_preview_city(index)
	selected_city = -1
	selected_building = null
	_state_key = ""
	match_game.switch_view(index)
	_overlay.clicked_world = Vector3.INF
	_clear_drag()
	selected_resource = null
	_build_menu = false
	if order_mode == "rally":
		_set_mode("")
	for i in _group_tabs.size():
		_group_tabs[i].set_pressed_no_signal(i == index)


func _select_city(index: int, double_click: bool) -> void:
	if match_game.paused or match_game.finished or not match_game.can_select_map(index):
		return
	_choose([], false)
	if double_click:
		_switch(index)
	else:
		_preview_city(index)
	selected_city = index


func _preview_city(index: int) -> void:
	_city_minimap.map_index = index
	_city_minimap.queue_redraw()
	var label: String = match_game.config.maps[index].label
	_city_heading.text = label
	_city_minimap.tooltip_text = "%s · 左键定位，右键调兵" % label
	for city_index in _city_tabs:
		_city_tabs[city_index].set_pressed_no_signal(city_index == index)


func _city_tab_pressed(index: int) -> void:
	if not match_game.can_select_map(index):
		return
	if selected_city >= 0:
		selected_city = index
	_preview_city(index)


func _focus_idle() -> void:
	var idle: Array[RtsUnit] = []
	for unit in match_game.units:
		if match_game.is_idle(unit):
			idle.append(unit)
	if idle.is_empty():
		_announce("当前没有闲置民夫。")
		return
	var worker := idle[_idle_cursor % idle.size()]
	_idle_cursor += 1
	_switch(worker.map_index)
	_choose([worker], false)
	match_game.center_camera(worker.position)


func _group(index: int, save: bool, center := false) -> void:
	if match_game.paused or match_game.finished:
		return
	if save:
		_last_group = -1
		if selected_units.is_empty():
			groups.erase(index)
			return
		groups[index] = selected_units.duplicate()
		_announce("已保存 %d 号编队。" % index)
		return
	if not groups.has(index):
		return
	var members: Array[RtsUnit] = []
	for unit: RtsUnit in groups[index]:
		if _selectable(unit):
			members.append(unit)
	if members.is_empty():
		return
	var now := Time.get_ticks_msec()
	if center or (_last_group == index and now - _group_press < 380):
		_switch(members[0].map_index)
		match_game.center_camera(members[0].position)
	_choose(members, false)
	_last_group = index
	_group_press = now


func _prune_selection() -> void:
	for index in groups.keys():
		var members := groups[index]
		for i in range(members.size() - 1, -1, -1):
			if not is_instance_valid(members[i]) or not members[i].alive or members[i].side != 0:
				members.remove_at(i)
		if members.is_empty():
			groups.erase(index)
	for i in range(selected_units.size() - 1, -1, -1):
		if not _selectable(selected_units[i]):
			if is_instance_valid(selected_units[i]):
				selected_units[i].select(false)
			selected_units.remove_at(i)
			_state_key = ""
	if selected_building != null and (selected_building.destroyed or (selected_building.side != 0 and selected_building.kind != "village")):
		selected_building = null
		if order_mode == "rally":
			_set_mode("")
		_state_key = ""
	if is_instance_valid(selected_resource) and selected_resource.remaining <= 0:
		selected_resource = null
	if _build_menu and not _has_workers():
		_close_build_menu()


func _stop() -> void:
	for unit in selected_units:
		if unit.magic.controlled() or unit.side != 0:
			continue
		unit.magic.release_post()
		unit.clear_orders()
	_set_mode("")


func _set_mode(mode: String) -> void:
	if mode == "rally" and selected_building == null:
		return
	if order_mode != "" and mode.is_empty():
		_report_left = 0.0
	order_mode = mode
	_overlay.preview = mode if match_game.config.buildings.has(mode) else ""
	if mode == "attack_move":
		_announce("左键选择攻击移动的目标，右键取消。")
	elif mode == "rally":
		_announce("左键选择集结地点，右键取消。")
	elif mode == "supply":
		_announce("左键点仓库装粮，进战区后右键点行营卸粮。")
	elif not _overlay.preview.is_empty():
		_announce("选择%s的建造地点，右键取消。" % match_game.config.buildings[mode].label)


func _open_build_menu() -> void:
	_build_menu = true
	_state_key = ""


func _close_build_menu() -> void:
	_build_menu = false
	_set_mode("")
	_state_key = ""


func _mark_order(point: Vector3) -> void:
	_overlay.clicked_world = point
	_overlay.clicked_at = match_game.elapsed


func _toggle_pause() -> void:
	match_game.paused = not match_game.paused
	_pause_button.tooltip_text = "继续对局 · Esc" if match_game.paused else "菜单 · Esc"
	if match_game.paused:
		_release_pointer()
		match_game.camera_rig().stop_pan()
		_set_mode("")
		_show_pause_menu()
	elif is_instance_valid(_pause_overlay):
		_binding = ""
		_pause_overlay.hide()
		_pause_overlay.queue_free()
		_pause_overlay = null


func _show_pause_menu() -> void:
	_pause_overlay = ColorRect.new()
	_pause_overlay.color = Color(0.05, 0.035, 0.025, 0.68)
	add_child(_pause_overlay)
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_pause_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _panel(center)
	var body := VBoxContainer.new()
	body.custom_minimum_size.x = 320
	body.add_theme_constant_override("separation", 8)
	panel.add_child(body)
	Look.style_heading(_label(body, "对局暂停", 27, Look.GOLD))
	_label(body, "快捷键", 17, INK)
	_binding_buttons.clear()
	for action: String in ACTION_LABELS:
		var row := HBoxContainer.new()
		body.add_child(row)
		_label(row, ACTION_LABELS[action], 16, MUTED).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_binding_buttons[action] = _button(row, _key_name(action), _wait_for_key.bind(action))
	_key_hint = _label(body, "点击按键可更改。", 14, MUTED)
	_button(body, "恢复默认按键", _reset_keys)
	_button(body, "继续对局", _toggle_pause)
	_button(body, "重新开始", _restart)
	if match_game.maps.size() > 1:
		_button(body, "新开阆中对局", get_tree().change_scene_to_file.bind("res://scenes/mvp/multi03_opening.tscn"))
	else:
		_button(body, "新开岚溪谷对局", get_tree().change_scene_to_file.bind("res://scenes/mvp/mountain_pass.tscn"))


func _load_bindings() -> void:
	var file := ConfigFile.new()
	if file.load(CONTROL_FILE) == OK:
		for action: String in DEFAULT_KEYS:
			_keys[action] = int(file.get_value("hotkeys", action, DEFAULT_KEYS[action]))


func _save_bindings() -> void:
	var file := ConfigFile.new()
	for action: String in _keys:
		file.set_value("hotkeys", action, _keys[action])
	if file.save(CONTROL_FILE) != OK:
		_key_hint.text = "按键已临时更新，配置文件无法保存。"
	_state_key = ""
	_idle_button.tooltip_text = "寻找闲置民夫 · " + _key_name("idle")
	for action: String in _binding_buttons:
		_binding_buttons[action].text = _key_name(action)


func _wait_for_key(action: String) -> void:
	_binding = action
	_key_hint.text = "请按新按键，Esc 取消。"


func _handle_binding(code: Key) -> void:
	if code == KEY_ESCAPE:
		_binding = ""
		_key_hint.text = "已取消。"
		return
	var is_letter := code >= KEY_A and code <= KEY_Z
	if (not is_letter and code != KEY_PERIOD) or code in [KEY_W, KEY_D]:
		_key_hint.text = "请用未保留的字母键或句点。"
		return
	var previous: Variant = _keys.find_key(code)
	if previous != null and previous != _binding:
		_keys[previous] = _keys[_binding]
	_keys[_binding] = code
	_binding = ""
	_key_hint.text = "已更新。"
	_save_bindings()


func _reset_keys() -> void:
	_binding = ""
	_keys = DEFAULT_KEYS.duplicate()
	_key_hint.text = "已恢复默认。"
	_save_bindings()


func _key_name(action: String) -> String:
	var code := int(_keys[action])
	return "." if code == KEY_PERIOD else OS.get_keycode_string(code)


func _toggle_speed() -> void:
	match_game.speed = 2.0 if match_game.speed == 1.0 else 1.0
	_speed_button.text = String.num(match_game.speed) + "×"


func _cost_text(cost: Dictionary) -> String:
	var parts := PackedStringArray()
	for key: String in cost:
		parts.append("%d %s" % [int(cost[key]), RESOURCE_NAMES[key]])
	return "、".join(parts)


func _announce(message: String) -> void:
	_report.text = message
	_report_left = 5.5


func _build_ui() -> void:
	# Most icon textures are several times larger than their original HUD slots.
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_overlay = RtsMapView.new()
	_overlay.match_game = match_game
	_overlay.controller = self
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_hud = Control.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)
	_build_top()
	_build_footer()
	Look.crisp_text(_hud)
	_fit_hud()
	resized.connect(_fit_hud)
	_switch(0)
	_refresh_portraits()


func _fit_hud() -> void:
	var available := get_viewport_rect().size
	var factor := minf(available.x / 1280.0, available.y / 720.0)
	if factor > 0.0:
		_hud.scale = Vector2.ONE * factor
		_hud.size = available / factor


func _build_top() -> void:
	var top := _panel(_hud)
	_top_strip = top
	top.add_theme_stylebox_override("panel", _texture_panel(TOP, Rect2(), Vector2(8, 2), Vector2(13, 5), Color("#c4b8a4"), 3.0))
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	top.add_child(row)
	_pause_button = _hud_button(row, "", "菜单 · Esc", _toggle_pause, "hud/menu", Vector2(32, 30))
	_hud_button(row, "", "任务与操作", func(): _help.visible = not _help.visible, "hud/help", Vector2(32, 30))
	_map_name = _label(row, "", 17, Color("#fff1ca"))
	_map_name.add_theme_color_override("font_shadow_color", Color("#242019"))
	_map_name.add_theme_constant_override("shadow_offset_y", 1)
	_map_name.custom_minimum_size.x = 134
	row.add_spacer(false)
	_add_stat(row, "residents", "人口", "worker/residents", Vector2(124, 30), true)
	_add_stat(row, "workers", "劳力", "worker/workers", Vector2(115, 30), true)
	_add_stat(row, "gold", "金钱", "hud/gold", Vector2(115, 30), true)
	row.add_spacer(false)
	_add_stat(row, "time", "对局时间", "hud/hourglass", Vector2(100, 30))
	_speed_button = _hud_button(row, String.num(match_game.speed) + "×", "切换对局速度", _toggle_speed, "", Vector2(38, 30))
	_hud_button(row, "物资", "展开或收起物资", func(): _resources.visible = not _resources.visible, "worker/stock", Vector2(76, 30))

	_resources = VBoxContainer.new()
	_resources.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_resources.add_theme_constant_override("separation", 3)
	_hud.add_child(_resources)
	_resources.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_resources.offset_left = -153
	_resources.offset_right = -12
	_resources.offset_top = 49
	for key in ["grain", "meat", "wood", "iron", "food", "wine"]:
		_add_stat(_resources, key, RESOURCE_NAMES[key], "hud/" + key, Vector2(141, 28), true)

	_help = _panel(_hud)
	_help.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_help.position = Vector2(12, 49)
	_help.hide()
	var help_body := VBoxContainer.new()
	_help.add_child(help_body)
	_label(help_body, match_game.config.scenario_name, 18, GOLD)
	_objective = _label(help_body, "", 14, INK)
	_label(help_body, "左键选择，拖动框选。右键下令，Shift 追加。", 14, MUTED)


func _add_stat(parent: Container, key: String, caption: String, icon: String, minimum: Vector2, named := false) -> void:
	var tile := _panel(parent)
	tile.custom_minimum_size = minimum
	tile.tooltip_text = caption
	tile.add_theme_stylebox_override("panel", _texture_panel(RESOURCE_ROW, Rect2(), Vector2(4, 4), Vector2(5, 2), Color("#d9c9aa"), 3.0))
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 7)
	tile.add_child(row)
	var mark := _image(row, Vector2(22, 22))
	mark.texture = _asset(icon)
	if named:
		_linen_label(row, caption, 13)
	var value := _linen_label(row, "", 16)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_resource_values[key] = value


func _build_footer() -> void:
	var bottom := HBoxContainer.new()
	_bottom_strip = bottom
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Each neighboring texture region contains half of the same divider.
	bottom.add_theme_constant_override("separation", 0)
	_hud.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 8
	bottom.offset_right = -8
	bottom.offset_top = -176
	bottom.offset_bottom = -8

	_city_minimap = _add_minimap(bottom, 0)
	var paper := _footer_panel(bottom, SELECTION_CLOTH, Vector2(19, 13))
	paper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var selection_col := VBoxContainer.new()
	selection_col.add_theme_constant_override("separation", 6)
	paper.add_child(selection_col)
	_selection_title = _label(selection_col, "", 20, PAPER_INK)
	selection_col.add_child(_farm_panel)
	_farm_panel.hide()
	selection_col.add_child(_recruits)
	_recruits.hide()
	_dossier.add_theme_constant_override("separation", 12)
	selection_col.add_child(_dossier)
	_selection_icon = _image(_dossier, Vector2(84, 84))
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dossier.add_child(details)
	_selection = _label(details, "", 14, PAPER_INK)
	_selection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_selection_meter = _meter(details)
	_portrait_scroll = ScrollContainer.new()
	_portrait_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	selection_col.add_child(_portrait_scroll)
	_portrait_grid = HFlowContainer.new()
	_portrait_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_grid.add_theme_constant_override("h_separation", 5)
	_portrait_grid.add_theme_constant_override("v_separation", 5)
	_portrait_scroll.add_child(_portrait_grid)

	var palette := _footer_panel(bottom, COMMAND_CLOTH, Vector2(11, 10))
	palette.custom_minimum_size.x = 272
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	palette.add_child(actions)
	_command_title = _linen_label(actions, "命令", 15)
	var commands := ScrollContainer.new()
	commands.size_flags_vertical = Control.SIZE_EXPAND_FILL
	commands.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	actions.add_child(commands)
	_command_row = GridContainer.new()
	_command_row.columns = 3
	_command_row.add_theme_constant_override("h_separation", 4)
	_command_row.add_theme_constant_override("v_separation", 4)
	commands.add_child(_command_row)
	if match_game.maps.size() > 1:
		_add_minimap(bottom, 1)

	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_END
	tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tabs.add_theme_constant_override("separation", 3)
	_hud.add_child(tabs)
	tabs.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	tabs.offset_top = -211
	tabs.offset_bottom = -180
	tabs.offset_right = -8
	tabs.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	for index in match_game.config.maps.size():
		var tab := _hud_button(tabs, match_game.config.maps[index].label, "切换视图 · F%d" % (index + 1), _switch_from_hud.bind(index), "", Vector2(72, 28))
		tab.toggle_mode = true
		_group_tabs.append(tab)

	_idle_button = _hud_button(_hud, "", "寻找闲置民夫 · " + _key_name("idle"), _focus_idle, "worker/idle_worker", Vector2(42, 40))
	_idle_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_idle_button.offset_left = 8
	_idle_button.offset_right = 50
	_idle_button.offset_top = -221
	_idle_button.offset_bottom = -181
	_report = _label(_hud, "", 16, Color("#fff1c6"))
	_report.add_theme_color_override("font_outline_color", Color("#22190e"))
	_report.add_theme_constant_override("outline_size", 5)
	_report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_report.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_report.offset_left = 12
	_report.offset_right = -12
	_report.offset_top = -252
	_report.offset_bottom = -224
	_report.hide()


func play_rect() -> Rect2:
	var top := _top_strip.get_global_rect().end.y
	var bottom := _bottom_strip.get_global_rect().position.y
	return Rect2(0, top, size.x, bottom - top)


func _add_minimap(parent: HBoxContainer, index: int) -> RtsMinimap:
	var region := CITY_CLOTH if index == 0 else BATTLE_CLOTH
	var panel := _footer_panel(parent, region, Vector2(10, 9))
	panel.custom_minimum_size.x = 176
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	panel.add_child(column)
	var heading := HBoxContainer.new()
	column.add_child(heading)
	if index == 0:
		_build_city_tabs(heading)
	else:
		var mark := _image(heading, Vector2(22, 18))
		mark.texture = _asset("hud/rally")
		_linen_label(heading, "战区舆图", 14)
	var minimap := _create_minimap(index)
	minimap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(minimap)
	return minimap


func _create_minimap(index: int) -> RtsMinimap:
	var minimap := RtsMinimap.new()
	minimap.match_game = match_game
	minimap.controller = self
	minimap.map_index = index
	minimap.tooltip_text = "城内图" if index == 0 else "战区图"
	minimap.tooltip_text += " · 左键定位，右键调兵"
	minimap.focused.connect(func(region: int, point: Vector3):
		_switch(region)
		var center := play_rect().get_center()
		var offset := match_game.ground_point(center) - match_game.ground_point(size * 0.5)
		match_game.center_camera(point - offset))
	minimap.city_clicked.connect(_select_city)
	minimap.move_requested.connect(func(region: int, point: Vector3, queued: bool):
		if match_game.paused:
			return
		if selected_building != null and selected_building.map_index == region and (
				selected_building.kind == "arch" or selected_building.is_barracks()):
			_set_rally(selected_building, point)
			return
		var link := match_game.minimap_entry_at(region, point)
		for i in selected_units.size():
			var goal: Vector3 = point if link.is_empty() else link.exit
			var destination: int = region if link.is_empty() else link.to
			var order := RtsOrder.new(RtsOrder.Kind.MOVE, destination, goal + _formation(i, selected_units.size()))
			if not link.is_empty():
				order.gate_key = link.key
			match_game.command(selected_units[i], order, queued))
	return minimap


func _build_city_tabs(heading: HBoxContainer) -> void:
	heading.add_theme_constant_override("separation", 3)
	for city: Dictionary in match_game.passages.cities:
		var index: int = city.map
		var tip := "%s · 单击查看城内舆图，双击进入" % city.label
		var button := _hud_button(heading, "", tip, _city_tab_pressed.bind(index), "hud/city", Vector2(22, 22))
		button.toggle_mode = true
		button.add_theme_constant_override("icon_max_width", 15)
		button.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.double_click:
				_switch_from_hud(index))
		_city_tabs[index] = button
	_city_heading = _linen_label(heading, "", 13)
	_city_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_city_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_city_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func _refresh_city_tabs() -> void:
	for index in _city_tabs:
		var button := _city_tabs[index]
		button.visible = match_game.can_select_map(index)
		_group_tabs[index].visible = button.visible
		if not button.visible:
			continue
		var color := match_game.city_color(index)
		if button.get_meta("city_color", Color.TRANSPARENT) == color:
			continue
		button.set_meta("city_color", color)
		_group_tabs[index].add_theme_color_override("font_color", color.lightened(0.35))
		button.add_theme_stylebox_override("normal", _style(color.darkened(0.62), color, 2))
		button.add_theme_stylebox_override("hover", _style(color.darkened(0.40), color, 2))
		var active := _style(color.darkened(0.24), Color("#fff1c6"), 2)
		active.set_border_width_all(2)
		button.add_theme_stylebox_override("pressed", active)
		button.add_theme_stylebox_override("hover_pressed", active)


func _refresh_text() -> void:
	var stock := match_game.stocks[0]
	var time := int(match_game.elapsed)
	_refresh_city_tabs()
	_map_name.text = match_game.config.maps[match_game.active_map].label
	_resource_values.residents.text = str(match_game.residents)
	_resource_values.workers.text = "%d/%d" % [match_game.worker_count(), match_game.population_limit()]
	_resource_values.gold.text = str(match_game.treasury)
	_resource_values.time.text = "%02d:%02d" % [time / 60, time % 60]
	for resource in ["wood", "iron", "grain", "meat", "food", "wine"]:
		_resource_values[resource].text = str(stock.count(resource))
	if match_game.maps.size() == 1:
		_objective.text = "发展阆中：采集木铁，建造民居和兵营"
	elif match_game.first_expedition >= 0:
		var departure := int(match_game.first_expedition)
		_objective.text = "首支部队于 %02d:%02d 抵达战区" % [departure / 60, departure % 60]
	elif match_game.unit_count() == 0:
		_objective.text = "在牌楼招募民夫"
	elif match_game.unit_count() == match_game.worker_count():
		_objective.text = "建设城内设施，派民夫进入对应兵营转职"
	else:
		_objective.text = "选中军士，切到战区并右键目的地"
	var key := ""
	var title := ""
	var icon := ""
	var ratio := -1.0
	_selection.text = ""
	if selected_building != null:
		var item := selected_building
		title = item.data.label
		icon = _building_icon(item.kind)
		ratio = item.health / float(item.data.hp) if item.is_complete() else item.progress
		_selection.text = "耐久 %d/%d" % [int(item.health), int(item.data.hp)]
		if not item.is_complete():
			_selection.text += "   施工 %d%%" % int(item.progress * 100)
		if item.kind == "office" and item.side == 0:
			_selection.text += "\n民心 %d   税率 %d%%" % [match_game.morale, match_game.tax_rate]
		if item.kind == "village":
			_selection.text += "\n人口 %d   税率 %d%%" % [item.villagers, item.tax_rate]
		if item.is_complete() and item.data.has("trains"):
			var soldier: Dictionary = match_game.config.units[item.data.trains]
			_selection.text += "\n%s · %s" % [soldier.label, _cost_text(soldier.cost)]
		if not item.queue.is_empty():
			var state := "%d 秒" % ceili(float(item.queue[0].remaining))
			if item.kind == "arch" and match_game.worker_count() >= match_game.population_limit():
				state = "等待民居"
			elif item.kind == "arch" and not item.queue[0].started and not match_game.can_pay(item.map_index, match_game.config.units.worker.cost):
				state = "等待谷物和木材"
			_selection.text += "\n队列 %d · %s" % [item.queue.size(), state]
		key = "b:%d:%s:%d:%s" % [item.get_instance_id(), item.is_complete(), item.queue.size(), item.repeat_recruit]
		for worker: RtsUnit in item.reserved_jobs:
			key += "/%d-%s-%s" % [worker.get_instance_id(), item.reserved_jobs[worker], worker.resting]
		if item.is_complete() and item.kind in ["farm", "workshop"]:
			_selection.text += "\n在岗 %d/%d" % [item.reserved_jobs.size(), int(match_game.config.facility_capacity)]
	elif selected_units.size() == 1:
		var main := selected_units[0]
		title = main.data.label
		icon = ("opening/" if main.kind in RtsUnit.ELITES else "portraits/") + main.kind
		ratio = main.health / float(main.data.hp)
		_selection.text = "体力 %d/%d · %s" % [int(main.health), int(main.data.hp), main.intent if not main.intent.is_empty() else "待命"]
		if main.kind == "worker":
			_selection.text += "\n劳力等级 %d   负重 %d" % [main.labor_level, main.carry_capacity()]
		elif float(main.data.damage) > 0.0:
			var damage := String.num(float(main.data.damage), 2)
			if main.data.has("min_damage"):
				damage = "%d–%d" % [main.data.min_damage, main.data.max_damage]
			_selection.text += "\n攻击 %s   攻距 %s 格\n攻击间隔 %s 秒" % [
				damage, String.num(float(main.data.range), 2), String.num(float(main.data.period), 2)]
		if main.cargo_food > 0 or main.cargo_material > 0:
			_selection.text += "\n携带 %d" % (main.cargo_food + main.cargo_material)
		if main.hungry:
			_selection.text += " · 缺粮"
	elif selected_units.size() > 1:
		var general := _selected_commander()
		title = "%d 人已选中" % selected_units.size()
		if general != null:
			title = "%s   ·   %s" % [general.data.label, title]
	elif selected_city >= 0:
		key = "c:%d" % selected_city
		title = match_game.config.maps[selected_city].label
		icon = "hud/city"
		if match_game.active_map == 1:
			_selection.text = "双击进入城市"
	elif is_instance_valid(selected_resource):
		var source := selected_resource
		title = "树木" if source.resource_kind == "wood" else "铁矿"
		icon = "hud/" + source.resource_kind
		_selection.text = "%s %d/%d" % [RESOURCE_NAMES[source.resource_kind], source.remaining, source.capacity]
		ratio = float(source.remaining) / source.capacity
	else:
		title = "未选中单位"
		_selection.text = "左键选择或拖动框选，右键下令。"

	_selection_title.text = title
	_refresh_building_panels()
	if _farm_panel.visible and is_instance_valid(_farm_panel.selected):
		key += "/slot/%d" % _farm_panel.selected.get_instance_id()
	_selection.visible = not _selection.text.is_empty()
	_selection_icon.visible = not icon.is_empty()
	if _selection_icon.visible:
		_selection_icon.texture = _asset(icon)
	_selection_meter.visible = ratio >= 0.0
	_selection_meter.value = ratio
	var members := PackedStringArray()
	for unit in selected_units:
		members.append("%d:%s" % [unit.get_instance_id(), unit.kind])
	var member_key := "/".join(members)
	if not selected_units.is_empty():
		key = "u:" + member_key
	if member_key != _portrait_key:
		_portrait_key = member_key
		_refresh_portraits()
	for unit: RtsUnit in _portrait_meters:
		_portrait_meters[unit].value = unit.health / float(unit.data.hp)
	if _state_key != key:
		_state_key = key
		_refresh_actions()


func _refresh_building_panels() -> void:
	var b := selected_building
	var recruiting := b != null and b.kind == "arch" and b.side == 0 and b.is_complete()
	var farming := b != null and b.kind == "farm" and b.side == 0 and b.is_complete()
	_farm_panel.visible = farming
	if farming:
		_farm_panel.refresh(b, match_game.config.get("farm_seconds", 0.0))
		_selection_title.text = "农场　%d/%d" % [b.reserved_jobs.size(), match_game.config.facility_capacity]
	_dossier.visible = not recruiting and not farming
	_recruits.visible = recruiting
	_selection_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if recruiting or farming else HORIZONTAL_ALIGNMENT_LEFT
	if recruiting:
		_recruits.refresh(match_game, b)
		_recruits.tooltip_text = _selection.text


func _refresh_portraits() -> void:
	for child in _portrait_grid.get_children():
		_portrait_grid.remove_child(child)
		child.queue_free()
	_portrait_meters.clear()
	_portrait_scroll.visible = selected_units.size() > 1
	if not _portrait_scroll.visible:
		return
	_portrait_scroll.scroll_vertical = 0
	for unit in selected_units:
		var card := _hud_button(_portrait_grid, "", unit.data.label, _choose.bind([unit] as Array[RtsUnit], false), "", Vector2(51, 51))
		var portrait := _image(card, Vector2(42, 42))
		var path := "portraits/" + ("commander" if unit.kind == "general" else unit.kind)
		if unit.kind in RtsUnit.ELITES:
			path = "opening/%s_card" % unit.kind
		elif unit.kind in RtsUnit.ARTILLERY:
			path = "arsenal/" + unit.kind
		portrait.texture = _asset(path)
		portrait.position = Vector2(4, 2)
		var meter := _meter(card)
		meter.position = Vector2(4, 44)
		meter.size.x = 43
		_portrait_meters[unit] = meter


func _has_workers() -> bool:
	for unit in selected_units:
		if unit.kind == "worker":
			return true
	return false


func _selected_commander() -> RtsUnit:
	for unit in selected_units:
		if unit.kind == "commander":
			return unit
	return null


func _assign_troops(general: RtsUnit, release: bool) -> void:
	for unit in selected_units:
		if unit != general and unit.kind != "worker" and unit.map_index == general.map_index:
			unit.commander = null if release else general
	_state_key = ""
	_announce("部曲已解除编组。" if release else "部曲已编入校尉麾下。")


func _worker_exit_command(worker: RtsUnit) -> void:
	_command("撤出", "worker/cancel", worker.clear_orders)


func _worker_rest_command(site: RtsStructure, worker: RtsUnit) -> void:
	_command("复工" if worker.resting else "休工", "orders/resume" if worker.resting else "opening/resting",
			match_game.economy.toggle_rest.bind(site, worker))


func _rest_all_commands(site: RtsStructure) -> void:
	_command("全部休工", "opening/resting", _rest_farm.bind(site, true))
	_command("全部复工", "orders/resume", _rest_farm.bind(site, false))


func _farm_actions(b: RtsStructure) -> void:
	var worker := _farm_panel.selected
	if not is_instance_valid(worker):
		_command_title.text = "右键农场进驻"
		return
	var job: String = b.reserved_jobs[worker]
	_command_title.text = "工位 %d　%s" % [_farm_panel.workers.find(worker) + 1, worker.farm_status()]
	for kind: String in ["grain", "meat"]:
		if kind != job:
			_command("种田" if kind == "grain" else "养猪", "opening/" + kind, match_game.economy.assign_farm_job.bind(b, worker, kind), "新田或猪圈需 40 木材")
	if not job.is_empty():
		_worker_rest_command(b, worker)
	_worker_exit_command(worker)
	if b.reserved_jobs.values().any(func(value): return value != ""):
		_rest_all_commands(b)


func _rest_farm(b: RtsStructure, rest: bool) -> void:
	for worker: RtsUnit in b.reserved_jobs:
		if worker.resting != rest and b.reserved_jobs[worker] != "":
			match_game.economy.toggle_rest(b, worker)


func _arch_actions(item: RtsStructure) -> void:
	var hint := _cost_text(match_game.config.units.worker.cost) + "。排满十人后再点一次开启无限招募，也可右键切换。"
	if item.repeat_recruit:
		hint = "无限招募中。右键关闭循环，点队列头像撤销招募。"
	var recruit := _command("招募民夫", "orders/recruit_worker", func():
		if item.queue.size() < RtsMatch.RECRUIT_LIMIT:
			match_game.recruit(item)
		elif not item.repeat_recruit:
			match_game.toggle_recruit_loop(item), hint)
	recruit.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			match_game.toggle_recruit_loop(item)
			recruit.accept_event())
	var rally := _command("集结", "orders/muster", _set_mode.bind("rally"), "也可右键地面、树矿、农场、作坊或兵营。右键本按钮恢复默认集结点。")
	rally.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			_set_mode("")
			_set_rally(item, item.default_rally)
			rally.accept_event())


func _refresh_actions() -> void:
	for child in _command_row.get_children():
		_command_row.remove_child(child)
		child.queue_free()
	_command_title.text = "建造" if _build_menu else "命令"
	if selected_building != null:
		var item := selected_building
		if not item.is_complete():
			_command("取消施工", "worker/cancel", match_game.cancel_structure.bind(item))
			return
		if item.kind == "arch":
			_arch_actions(item)
		elif item.kind == "farm":
			_farm_actions(item)
		elif item.kind == "workshop":
			for worker: RtsUnit in item.reserved_jobs:
				var job: String = item.reserved_jobs[worker]
				var label := str({"grain":"种植", "meat":"养猪", "food":"制粮", "wine":"酿酒"}[job])
				var slot := _command("%d %s" % [item.reserved_jobs.keys().find(worker) + 1, label], "hud/" + job, func(): pass, "双击切换工作")
				slot.gui_input.connect(func(event: InputEvent):
					if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
						match_game.economy.switch_job(item, worker))
				_worker_rest_command(item, worker)
				_worker_exit_command(worker)
		if not item.queue.is_empty():
			_command("撤销末项", "orders/undo", match_game.cancel_job.bind(item))
		if item.kind != "arch":
			_command("集结", "orders/muster", _set_mode.bind("rally"), "为此建筑设置集结地点")
		return
	if selected_units.is_empty():
		return
	if _build_menu:
		for kind in BUILDINGS:
			var definition: Dictionary = match_game.config.buildings[kind]
			var tip := _cost_text(definition.cost)
			if _keys.has(kind):
				tip += " · " + _key_name(kind)
			var icon := _building_icon(kind)
			_command(definition.label, icon, _set_mode.bind(kind), tip)
		_command("返回", "worker/back", _close_build_menu)
		return
	_command("停止", "", _stop, _key_name("stop"))
	_command("攻击移动", "hud/attack", _set_mode.bind("attack_move"), _key_name("attack_move"))
	if _has_workers():
		_command("建造", "buildings/house", _open_build_menu)
	var general := _selected_commander()
	if general != null and selected_units.size() > 1:
		_command("编入部曲", "", _assign_troops.bind(general, false))
		_command("解除编组", "orders/disband", _assign_troops.bind(general, true))


func _command(caption: String, icon: String, callback: Callable, detail := "") -> Button:
	var tip := caption if detail.is_empty() else "%s · %s" % [caption, detail]
	return _hud_button(_command_row, caption, tip, callback, icon, Vector2(76, 36))


func _end_screen(victory: bool) -> void:
	_release_pointer()
	var shade := ColorRect.new()
	shade.color = Color(0.05, 0.035, 0.025, 0.72)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _panel(center)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.custom_minimum_size = Vector2(340, 0)
	panel.add_child(body)
	Look.style_heading(_label(body, "夺城成功" if victory else "己方县衙失守", 31, Look.GOLD))
	_label(body, "用时 %d 分 %02d 秒" % [int(match_game.elapsed) / 60, int(match_game.elapsed) % 60], 17, MUTED)
	_button(body, "重新开始", _restart)


func _restart() -> void:
	get_tree().reload_current_scene()


func _panel(parent: Node) -> PanelContainer:
	var item := PanelContainer.new()
	item.add_theme_stylebox_override("panel", Look.flat(Color("#1b130ef2"), Look.GOLD_DIM, 6, 14, 1, 10))
	parent.add_child(item)
	return item


func _footer_panel(parent: HBoxContainer, region: Rect2, padding: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _texture_panel(CLOTH, region, Vector2(10, 10), padding, Color.WHITE, 3.0))
	parent.add_child(panel)
	return panel


func _label(parent: Node, value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(parent: Node, value: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = 34
	Look.style_button(button, false, 12.0, 6.0)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _style(background: Color, border: Color, padding := 11) -> StyleBoxFlat:
	var skin := StyleBoxFlat.new()
	skin.bg_color = background
	skin.border_color = border
	skin.set_border_width_all(1)
	skin.set_corner_radius_all(5)
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		skin.set_content_margin(side, padding)
	return skin


func _linen_label(parent: Node, value: String, font_size: int) -> Label:
	var item := _label(parent, value, font_size, Color("#fff0cd"))
	item.add_theme_color_override("font_outline_color", Color("#352820"))
	item.add_theme_constant_override("outline_size", 3)
	return item


func _hud_button(parent: Node, value: String, tip: String, callback: Callable, icon_path: String, minimum: Vector2) -> Button:
	var button := Button.new()
	button.text = value
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = minimum
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 12)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", Color("#fff3cb"))
	button.add_theme_color_override("font_pressed_color", Color("#fff3cb"))
	button.add_theme_constant_override("h_separation", 2)
	button.add_theme_stylebox_override("normal", Look.flat(Color("#33241a"), Color("#8d6d3e"), 4, 2))
	button.add_theme_stylebox_override("hover", Look.flat(Color("#4a3120"), Look.GOLD_BRIGHT, 4, 2))
	button.add_theme_stylebox_override("pressed", Look.flat(Color("#1b110b"), Look.GOLD, 4, 2))
	if not icon_path.is_empty():
		button.icon = _asset(icon_path)
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if value.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 27 if value.is_empty() else 22)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _texture_panel(texture: Texture2D, region: Rect2, edge: Vector2, padding: Vector2, tint := Color.WHITE, scale_k := 1.0) -> StyleBoxTexture:
	var skin := StyleBoxTexture.new()
	skin.texture = texture
	if region.has_area():
		skin.region_rect = Rect2(region.position * scale_k, region.size * scale_k)
	skin.modulate_color = tint
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		skin.set_texture_margin(side, (edge.x if side in [SIDE_LEFT, SIDE_RIGHT] else edge.y) * scale_k)
		skin.set_content_margin(side, padding.x if side in [SIDE_LEFT, SIDE_RIGHT] else padding.y)
	return skin


func _building_icon(kind: String) -> String:
	if kind in BUILDINGS:
		return "construction/" + kind
	return "buildings/" + str(BUILDING_ICONS.get(kind, kind))


func _asset(path: String) -> Texture2D:
	var base := "res://ui/assets/" + path
	if ResourceLoader.exists(base + ".png"):
		return load(base + ".png")
	return load(base + ".svg")


func _image(parent: Node, minimum: Vector2) -> TextureRect:
	var item := TextureRect.new()
	item.custom_minimum_size = minimum
	item.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	item.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(item)
	item.size = minimum
	return item


func _meter(parent: Node) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size.y = 5
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", _style(Color("#2d281e"), Color("#624d33"), 0))
	bar.add_theme_stylebox_override("fill", _style(Color("#62824a"), Color("#64804d"), 0))
	parent.add_child(bar)
	return bar
