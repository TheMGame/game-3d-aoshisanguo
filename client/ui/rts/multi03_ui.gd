extends "res://ui/rts/rts_game.gd"

const Catalog := preload("res://ui/rts/source_catalog.gd")
const Study := preload("res://scripts/rts/map/source_model_study.gd")
const ConstructionArt := preload("res://scripts/rts/map/source_construction_art.gd")
const SourceMatch := preload("res://scripts/rts/map/multi03_opening.gd")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const SaveDialog := preload("res://ui/rts/save_dialog.gd")
const PauseMenu := preload("res://ui/rts/pause_menu.gd")
const IconBadge := preload("res://ui/rts/icon_badge.gd")
const GATE_ID := "MODEL-051"
@onready var source: SourceMatch = $Match
var catalog := Catalog.new()
var study: Node3D
var study_id := ""
var study_stage := -1
var study_seed := 1
var office_panel := preload("res://ui/rts/office_panel.gd").new()
var _dock_site: RtsStructure
var _dock_preview: Node3D
var worker_hud := preload("res://ui/rts/worker_hud.gd").new()
var construction_panel := worker_hud.plans
var group_bar := preload("res://ui/rts/control_groups.gd").new()
var hand := preload("res://ui/rts/worker_cursor.gd").new()
var sounds := preload("res://ui/rts/match_audio.gd").new()
var _tax_target: RtsStructure
var editing_tax: bool:
	get:
		return is_instance_valid(_tax_target) and _tax_target == selected_building and _can_edit_tax()
var prop_id := ""
var _statue_key := ""
var gate_members: Array[RtsUnit] = []
var departing: RtsUnit
var show_debug_controls := false
var saves := preload("res://scripts/rts/save/save_store.gd").new()
var save_dialog: SaveDialog
var selected_plot: Dictionary = {}
const BattlePanel := preload("res://ui/rts/battle_panel.gd")
var battle_panel := BattlePanel.new()
var skill_id := -1
var skill_user: RtsUnit
var _skill_range: MeshInstance3D


func _ready() -> void:
	if source.loading:
		await source.initialized
	super._ready()
	add_child(catalog)
	catalog.configure(source.config.profiles)
	catalog.study_requested.connect(_prepare_study)
	_dossier.get_parent().add_child(office_panel)
	office_panel.hide()
	_overlay.worker_style = true
	add_child(worker_hud)
	move_child(worker_hud, _hud.get_index())
	worker_hud.configure(self, _create_minimap(0), _create_minimap(1))
	add_child(battle_panel)
	battle_panel.setup(self)
	add_child(group_bar)
	group_bar.configure(self)
	resized.connect(_position_report)
	_resources.hide()
	_report_left = 0.0
	_report.hide()
	add_child(hand)
	hand.controller = self
	work_order_accepted.connect(hand.confirm)
	attack_order_accepted.connect(hand.confirm_pointer)
	source.city_entered.connect(_follow_entry)
	add_child(sounds)
	sounds.general_greeting.connect(worker_hud.greeting.show_general)
	sounds.configure(self)
	var starting: Array[RtsUnit] = source.units.filter(func(u): return source.is_idle(u) and u.map_index == 0)
	if source.skirmish.is_empty():
		_choose(starting, false)
	else:
		worker_hud.show_commander(source.player_name, source.skirmish.portrait, source.team_color)
	_refresh_text()


func _show_worker_hud(enabled: bool) -> void:
	if worker_hud.visible == enabled and _bottom_strip.visible != enabled:
		return
	worker_hud.visible = enabled
	_top_strip.visible = not enabled
	_bottom_strip.visible = not enabled
	_idle_button.visible = not enabled
	if enabled:
		_recruits.hide()
		_dossier.hide()
		_farm_panel.hide()
	_group_tabs[0].get_parent().visible = not enabled
	_report.add_theme_color_override("font_color", Color("#fff435") if enabled else Color("#fff1c6"))
	_position_report()
	_state_key = ""


func _position_report() -> void:
	var top := -220.0 * worker_hud.scale.y if worker_hud.visible else -252.0
	_report.offset_top = top
	_report.offset_bottom = top + 28.0


func _announce(message: String) -> void:
	if worker_hud.opening.is_inside_tree() and not source.skirmish.is_empty() and not show_debug_controls:
		worker_hud.opening.report(message)
	else:
		super._announce(message)


func play_rect() -> Rect2:
	if worker_hud.is_inside_tree() and worker_hud.visible:
		var top := worker_hud.top.get_global_rect().end.y
		return Rect2(0, top, size.x, worker_hud.bar.get_global_rect().position.y - top)
	return super.play_rect()


func _pan(delta: float) -> void:
	# The rightmost control group sits inside the edge scrolling zone.
	var hovered := get_viewport().gui_get_hovered_control()
	if worker_hud.opening.academy.detail.visible or (hovered != null and group_bar.is_ancestor_of(hovered)):
		_edge_direction = Vector2.ZERO
		source.camera_rig().stop_pan()
		return
	super._pan(delta)


func _open_build_menu() -> void:
	_set_mode("")
	sounds.click()
	super._open_build_menu()


func _auto_gather() -> void:
	for unit in selected_units:
		if unit.kind != "worker":
			continue
		var resource := "iron" if unit.material_kind == "iron" else "wood"
		if not unit.orders.is_empty() and unit.orders[0].kind == RtsOrder.Kind.GATHER:
			resource = unit.orders[0].option
		var tree := source.economy._nearest_source(unit, resource)
		if tree != null:
			source.command(unit, RtsOrder.new(RtsOrder.Kind.GATHER, unit.map_index, tree.position, tree, tree.resource_kind))


func _undo_worker_order() -> void:
	if not order_mode.is_empty():
		_set_mode("")
		return
	for unit in selected_units:
		if unit.orders.size() > 1:
			unit.orders.pop_back()
		elif not unit.orders.is_empty():
			unit.clear_orders()


func _can_edit_tax() -> bool:
	var site := selected_building
	return (is_instance_valid(site) and site.kind in ["office", "village"]
			and site.side == 0 and site.is_complete() and not site.destroyed)


func _office_selected() -> bool:
	return _can_edit_tax() and selected_building.kind == "office"


func _edit_tax() -> void:
	if not _can_edit_tax():
		return
	_tax_target = selected_building
	office_panel.slider.value = source.tax_rate if _tax_target == source.home else _tax_target.tax_rate
	_refresh_text()


func _finish_tax(apply: bool) -> void:
	if apply and editing_tax:
		source.commit_tax(int(office_panel.slider.value), null if _tax_target == source.home else _tax_target)
	_tax_target = null
	_refresh_text()


func _key(event: InputEventKey) -> void:
	var code := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if (code == KEY_P and not event.ctrl_pressed and not event.alt_pressed and _binding.is_empty()
			and not _build_menu and not source.paused and not source.finished and _keys.find_key(code) == null
			and not source.skirmish.is_empty() and not _has_workers() and selected_units.any(func(u): return u.can_patrol())):
		_set_mode("patrol")
		get_viewport().set_input_as_handled()
		return
	# Preserve attack-move for selected troops and Z → A for construction.
	if (code == KEY_A and not event.ctrl_pressed and not event.alt_pressed and _binding.is_empty()
			and not _build_menu and not source.paused and not source.finished and selected_units.is_empty()
			and _keys.find_key(code) in [null, "attack_move"]):
		var academies := source.structures.filter(func(b):
			return b.kind == "academy" and b.side == 0 and b.map_index == source.active_map and b.is_complete())
		if not academies.is_empty():
			var target: RtsStructure = academies[(academies.find(selected_building) + 1) % academies.size()]
			_set_mode("")
			_choose([], false)
			selected_building = target
			source.center_camera(target.position)
			sounds.select_structure(target)
			_refresh_text()
			get_viewport().set_input_as_handled()
			return
	if code in [KEY_F2, KEY_F3, KEY_F5] and not event.ctrl_pressed and not event.alt_pressed and _binding.is_empty():
		if event.shift_pressed:
			_switch_from_hud(code - KEY_F1)
		elif code == KEY_F5:
			if not source.paused:
				_toggle_pause()
			(_pause_overlay as PauseMenu).open_settings()
		else:
			_open_saves(code == KEY_F2)
		get_viewport().set_input_as_handled()
		return
	if (code == KEY_G and not event.ctrl_pressed and not event.alt_pressed and _binding.is_empty()
			and not _build_menu and not source.paused and _keys.find_key(code) == null
			and source.can_control_gate(source.active_map)):
		_select_gate()
		get_viewport().set_input_as_handled()
		return
	if ((code == _keys.barracks or (code == KEY_U and _keys.find_key(code) == null))
			and _binding.is_empty() and not _build_menu and not source.paused
			and not source.finished and not event.alt_pressed and not event.ctrl_pressed):
		_select_barracks(code != _keys.barracks)
		get_viewport().set_input_as_handled()
		return
	if (code == KEY_I and not event.ctrl_pressed and not event.alt_pressed and _binding.is_empty()
			and not _build_menu and _keys.find_key(code) == null and not source.paused and not source.finished):
		_select_inn()
		get_viewport().set_input_as_handled()
		return
	super._key(event)


func _select_barracks(elite := false) -> void:
	var halls := source.structures.filter(func(site):
		var wanted: bool = site.kind == "elite_barracks" if elite else site.kind in source.TRAINING
		return wanted and site.is_complete() and site.side == 0 and site.map_index == source.active_map)
	if halls.is_empty():
		if elite:
			_announce("本城尚无精锐兵营。建成刀兵营并达到中级科技后，选民夫按 Z、U 建造。")
		elif _has_workers() and source.owns_city(source.active_map):
			_set_mode("barracks")
		else:
			_announce("本城尚无兵营。选中民夫按 Z、W 建造刀兵营。")
		return
	var site: RtsStructure = halls[(halls.find(selected_building) + 1) % halls.size()]
	_set_mode("")
	_choose([], false)
	selected_building = site
	# Frame the roof and courtyard between the top bar and the order panel.
	var cam := source.camera()
	var center := site.position + Vector3.UP * float(site.data.height) * 0.5
	var ray := cam.project_ray_normal(play_rect().get_center())
	var focus := center + ray * ((site.position.y - center.y) / ray.y)
	var offset := source.ground_point(play_rect().get_center()) - source.ground_point(size * 0.5)
	source.center_camera(focus - offset)
	sounds.select_structure(site)
	_refresh_text()


func _select_inn() -> void:
	var sites := source.structures.filter(func(b): return b.kind == "inn" and b.side == 0 and b.is_complete())
	if sites.is_empty():
		if source.structures.any(func(b): return b.kind == "inn" and b.side == 0 and not b.destroyed):
			_announce("客栈正在建造中。")
			return
		var reason := source.ConstructionRules.blocked_reason(source, "inn")
		if reason.is_empty():
			_announce("尚未建成客栈。选中民夫按 Z、I 建造。")
		else:
			_explain_plan("inn", reason)
		return
	var index := sites.find(selected_building)
	if index < 0:
		index = sites.find_custom(func(b): return not b.inn_hired and not b.inn_guests.is_empty())
		index = maxi(index, 0)
	else:
		index = (index + 1) % sites.size()
	var site: RtsStructure = sites[index]
	_set_mode("")
	_choose([], false)
	if source.active_map != site.map_index:
		_switch(site.map_index)
	selected_building = site
	source.center_camera(site.position)
	sounds.select_structure(site)
	_refresh_text()


func _unhandled_input(event: InputEvent) -> void:
	if battle_panel.visible and event.is_pressed():
		if (event is InputEventKey and event.keycode == KEY_ESCAPE) or event is InputEventMouseButton:
			battle_panel.hide()
			get_viewport().set_input_as_handled()
			return
	if is_instance_valid(save_dialog):
		return
	var academy := worker_hud.opening.academy
	if academy.detail.visible:
		if event is InputEventMouseButton and event.pressed:
			academy.detail.hide()
		get_viewport().set_input_as_handled()
		return
	var temple := worker_hud.opening.temple
	if temple.visible and temple.back.visible and not source.paused and event.is_pressed():
		if ((event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT)
				or (event is InputEventKey and KEY_ESCAPE in [event.keycode, event.physical_keycode])):
			temple.back.pressed.emit()
			get_viewport().set_input_as_handled()
			return
	if academy.visible and academy._back.visible and not source.paused and event.is_pressed():
		if ((event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT)
				or (event is InputEventKey and KEY_ESCAPE in [event.keycode, event.physical_keycode])):
			academy._back.pressed.emit()
			get_viewport().set_input_as_handled()
			return
	var trade_panel := worker_hud.opening.market
	if trade_panel.is_visible_in_tree() and trade_panel.mode != trade_panel.OVERVIEW and not source.paused and event.is_pressed():
		if event is InputEventKey and not event.echo and event.keycode in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
			trade_panel.finish(event.keycode != KEY_ESCAPE)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
			trade_panel.finish(false)
			get_viewport().set_input_as_handled()
			return
	if not worker_hud.opening.pending_jobs.is_empty() and not source.paused and event.is_pressed():
		if event is InputEventKey and not event.echo and event.keycode in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
			worker_hud.opening.finish_jobs(event.keycode != KEY_ESCAPE)
			get_viewport().set_input_as_handled()
			return
	if worker_hud.ledger != null and worker_hud.ledger.visible and not source.paused:
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			worker_hud.ledger.hide()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed:
			worker_hud.ledger.hide()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed and not source.paused and not source.finished:
		var badge := IconBadge.key_name(event)
		if worker_hud.appointments.visible and _press_marked(worker_hud.appointments._actions, badge):
			_refresh_text()
			get_viewport().set_input_as_handled()
			return
		if _build_menu and badge == "Tab":
			worker_hud._toggle_plans()
			get_viewport().set_input_as_handled()
			return
		if worker_hud.transport.is_visible_in_tree() and _press_marked(worker_hud.transport, badge):
			_refresh_text()
			get_viewport().set_input_as_handled()
			return
		if _command_row.is_visible_in_tree() and _press_marked(_command_row, badge):
			_refresh_text()
			get_viewport().set_input_as_handled()
			return
		if worker_hud.commander.visible and _press_marked(worker_hud.lord_commands, badge):
			_refresh_text()
			get_viewport().set_input_as_handled()
			return
		if worker_hud.commands.is_visible_in_tree() and not _build_menu and _press_marked(worker_hud.commands, badge):
			_refresh_text()
			get_viewport().set_input_as_handled()
			return
	if _has_workers() and not _build_menu and not source.paused and not source.finished:
		if event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed:
			if event.physical_keycode == KEY_Z and source.owns_city(source.active_map):
				_open_build_menu()
				get_viewport().set_input_as_handled()
				return
			if ((event.physical_keycode == KEY_R or event.keycode == KEY_R)
					and (source.owns_city(source.active_map) or source.can_control_gate(source.active_map))):
				_set_mode("repair")
				get_viewport().set_input_as_handled()
				return
	if _build_menu and not source.paused and not source.finished and event.is_pressed():
		if event is InputEventKey and not event.echo and not event.ctrl_pressed and not event.alt_pressed:
			var kind: Variant = construction_panel.hotkeys.get(event.physical_keycode)
			if kind != null:
				_set_mode(kind)
				get_viewport().set_input_as_handled()
				return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and order_mode.is_empty():
			_close_build_menu()
			get_viewport().set_input_as_handled()
			return
	if editing_tax and not source.paused and not source.finished:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
			_finish_tax(event.keycode != KEY_ESCAPE)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			_finish_tax(false)
			get_viewport().set_input_as_handled()
			return
	super._unhandled_input(event)


func _press_marked(container: Node, badge: String) -> bool:
	for child in container.get_children():
		var button := child as Button
		if button == null or button.disabled or not button.is_visible_in_tree():
			continue
		if str(button.get_meta("hotkey", "")) == badge:
			button.pressed.emit()
			return true
	return false


func _explain_plan(kind: String, reason: String) -> void:
	_announce("%s暂不可建。%s。" % [source.config.buildings[kind].label, reason])
	var hint := source.ConstructionRules.research_hint(source, kind)
	if not hint.is_empty():
		_announce(hint)


func _choose_dock(site: RtsStructure, rally := false) -> void:
	if not source.navy.ready(site):
		return
	var at := site.dock_cell
	if at == source.navy.NONE:
		at = source.navy.shore(site, source.navy.home(site.map_index), 32)
	if at == source.navy.NONE:
		_announce("本城附近没有合适的岸边。")
		return
	_switch(1)
	_dock_site = site
	var field := source.maps[1]
	source.center_camera(field.cell_center(at))
	order_mode = "sea_rally" if rally else "dock"
	if rally:
		_announce("左键选择船只集结的水面，右键取消。")
	else:
		_dock_preview = source.navy.Model.new()
		_dock_preview.pier(Color.GOLD)
		_dock_preview.position = field.cell_center(at)
		var d := source.navy.direction(at)
		_dock_preview.rotation.y = atan2(d.x, d.y)
		field.add_child(_dock_preview)
		_announce("金旗标示推荐码头。左键选择本城岸边，右键取消。")
	_refresh_text()


func _return_to_yard(site: RtsStructure) -> void:
	_switch(site.map_index)
	_choose([], false)
	selected_building = site
	source.center_camera(site.position)
	_refresh_text()


func _open_haul(site: RtsStructure = null) -> void:
	if selected_units.size() != 1 or not _has_workers() or source.paused or source.finished:
		return
	var worker := selected_units[0]
	if worker.cargo_material > 0:
		_announce("请先交回携带的物资。")
		return
	if site == null:
		site = source.first_building("warehouse", worker.map_index, worker.side)
	if not is_instance_valid(site) or not site.is_complete():
		return
	var panel = worker_hud.transport
	panel.worker = worker
	panel.depot = site
	panel.draft = [0, 0, 0, 0, 0, 0]
	_set_mode("manifest")
	_refresh_text()


func begin_skill(hero: RtsUnit, id: int) -> void:
	_set_mode("")
	skill_user = hero
	skill_id = id
	order_mode = "skill"
	var radius := BattlePanel.Rules.cast_range(hero.combat_level)
	_skill_range = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = radius - 0.055
	ring.outer_radius = radius + 0.055
	ring.rings = 96
	ring.ring_segments = 5
	_skill_range.mesh = ring
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#efd071")
	_skill_range.material_override = mat
	hero.add_child(_skill_range)
	_skill_range.position.y = 0.14
	var who: String = {"enemy": "敌军", "ground": "地面", "ally": "友军", "own": "己方部队"}[BattlePanel.Rules.describe(id).target]
	if id == 4:
		who = "有遗体的地格"
	elif id in [5, 23, 27, 30, 42]:
		who = "地面（会伤及友军）"
	_announce("%s　左键选择%s，超出%d格会走近施法，右键取消。" % [RtsUnit.Skills.label(id), who, radius])


func _set_mode(mode: String) -> void:
	if order_mode == "skill":
		if is_instance_valid(_skill_range):
			_skill_range.queue_free()
		skill_id = -1
		skill_user = null
		order_mode = ""
	if mode in ["manifest", "haul"]:
		super._set_mode(mode)
		worker_hud.transport.queue_redraw()
		return
	if order_mode in ["manifest", "haul"]:
		worker_hud.transport.hide()
		worker_hud.transport.worker = null
		worker_hud.transport.depot = null
	if order_mode in ["dock", "sea_rally"]:
		if is_instance_valid(_dock_preview):
			_dock_preview.queue_free()
		_dock_preview = null
		_dock_site = null
	if mode == "rally" and prop_id == GATE_ID:
		if source.can_control_gate(source.active_map):
			order_mode = mode
			_announce("左键选择城门集结点，右键取消。")
	elif mode == "sortie":
		order_mode = mode
		_announce("左键选择放飞目标，右键取消。")
	elif mode.is_empty() or mode == "rally":
		super._set_mode(mode)
	elif mode in source.BUILD_KINDS and _has_workers() and source.owns_city(source.active_map):
		var reason := source.ConstructionRules.blocked_reason(source, mode)
		if not reason.is_empty():
			super._set_mode("")
			sounds.reject()
			_explain_plan(mode, reason)
			return
		sounds.click()
		_build_menu = true
		super._set_mode(mode)
	elif mode in ["attack_move", "patrol"] and not _has_workers() and not source.skirmish.is_empty():
		super._set_mode(mode)
		if mode == "patrol":
			_announce("左键选择巡逻地点，按住 Shift 连续加点，右键取消。")
	elif mode in ["collect", "repair"] and _has_workers():
		sounds.click()
		super._set_mode(mode)
		if mode == "repair":
			_announce("选择要修理的建筑。")
		else:
			_report_left = 0.0
	else:
		_announce("请在%s选中民夫后操作。" % source.config.maps[source.local_city()].label)


func _stop() -> void:
	super._stop()
	if not selected_units.is_empty():
		sounds.select_unit(selected_units[0], true)


func _abandon_work() -> void:
	if source.paused or source.finished:
		return
	var workers := 0
	var discarded := 0
	for unit in selected_units:
		if not _selectable(unit) or unit.kind != "worker":
			continue
		var carried := unit.cargo_material + unit.cargo_food
		if source.abandon_work(unit):
			workers += 1
			discarded += carried
	if workers == 0:
		return
	_set_mode("")
	sounds.click()
	var result := "%d 名民夫已放弃工作" % workers
	if discarded > 0:
		result += "，丢弃 %d 份货物" % discarded
	_announce(result + "。")
	_refresh_text()


func _return_cargo() -> void:
	if source.paused or source.finished:
		return
	var accepted := false
	var missing := false
	for unit in selected_units:
		if not _selectable(unit) or unit.kind != "worker" or (unit.cargo_material == 0 and not SourceMatch.PackHorses.loaded(unit)):
			continue
		var trip := source.economy.return_order(unit)
		if trip == null:
			missing = true
		elif source.command(unit, trip):
			accepted = true
	if accepted:
		_set_mode("")
		_refresh_text()
	if missing:
		_announce("本城没有可交货的牌楼或仓库。")
	elif not accepted:
		_announce("所选民夫没有可交回的货物。")


func _switch(index: int) -> void:
	battle_panel.hide()
	if source.can_view(index) and index != source.active_map:
		sounds.stop_world()
		if order_mode == "haul":
			super._switch(index)
			return
		# Manual 7.1. Switching views leaves units selected for cross-map orders.
		if source.skirmish.is_empty() or selected_units.is_empty():
			_choose([], false)
		_set_mode("")
	elif _build_menu:
		_close_build_menu()
	super._switch(index)


func _select_gate() -> void:
	_set_mode("")
	_choose([], false)
	prop_id = GATE_ID
	sounds.select_gate()


func _gate_at(screen: Vector2) -> CityGate:
	var gate := source.city_gate(source.active_map)
	if gate == null or not source.maps[source.active_map].is_explored(gate.global_position):
		return null
	var camera := source.camera()
	return gate if gate.hit_test(camera.project_ray_origin(screen), camera.project_ray_normal(screen)) else null


func _order_gate_at(screen: Vector2, ground: Vector3) -> CityGate:
	var gate := _gate_at(screen)
	# The roof can project over a workplace. A healthy friendly gate has
	# no worker command, so allow the same job in both hover and right-click.
	if gate != null and gate.side == 0 and gate.health >= gate.MAX_HEALTH and order_mode.is_empty() \
			and selected_units.all(func(u): return u.kind == "worker") and _work_at(screen, ground) is RtsStructure:
		return null
	return gate


func _wall_at(screen: Vector2) -> Dictionary:
	if not source.can_control_gate(source.active_map):
		return {}
	var wall := source._gate_posts[source.active_map].battlements
	if not selected_units.any(wall.eligible):
		return {}
	var camera := source.camera()
	return wall.pick(camera.project_ray_origin(screen), camera.project_ray_normal(screen))


func _order_wall(hit: Dictionary, screen: Vector2, queued: bool) -> void:
	var count := 0
	var entrance := str(hit.lane) if hit.ramp else ""
	for unit in selected_units:
		if source.command(unit, RtsOrder.new(RtsOrder.Kind.WALL, source.active_map, hit.point, null, entrance), queued):
			count += 1
	if count > 0:
		hand.confirm_pointer(screen)
		_mark_order(hit.surface)
	else:
		sounds.reject()
		_announce("这段城墙没有空位，请选择另一侧。")


func _city_link_at(screen: Vector2, point: Vector3) -> Dictionary:
	var field := RtsMatch.CityConnections.FIELD
	if source.active_map != field:
		return {}
	var link := source.city_entry_at(field, screen, point)
	return source.exit_at(field, point) if link.is_empty() else link


func _follow_entry(unit: RtsUnit) -> void:
	if source.active_map != RtsMatch.CityConnections.FIELD or unit not in selected_units:
		return
	var party := selected_units.duplicate()
	_switch(unit.map_index)
	if selected_units.is_empty():
		_choose(party, false)
	source.center_camera(unit.position.lerp(source._gate_posts[unit.map_index].land_goal, 0.5))


func _select_city(index: int, double_click: bool) -> void:
	super._select_city(index, double_click)
	if not double_click or source.active_map != index or source.paused or source.finished:
		return
	# The default camera looks at the office, which may still be under fog.
	if not source.maps[index].can_see(source.camera_rig().position):
		for unit in source.units:
			if unit.side == 0 and unit.map_index == index and unit.alive and not unit.indoors and not unit.in_training:
				source.center_camera(unit.position)
				break


func _enter_city(link: Dictionary, screen: Vector2, queued: bool) -> void:
	var accepted := false
	for i in selected_units.size():
		var goal: Vector3 = link.exit + _formation(i, selected_units.size())
		var move := RtsOrder.new(RtsOrder.Kind.MOVE, link.to, goal)
		move.gate_key = link.key
		if source.command(selected_units[i], move, queued):
			accepted = true
	if accepted:
		work_order_accepted.emit(screen)


func _gate_order(gate: CityGate, i: int, repair_only := false) -> RtsOrder:
	var unit := selected_units[i]
	if gate.side > 0 and gate.broken and not repair_only:
		var goal := source._gate_posts[gate.map_index].inside + _formation(i, selected_units.size())
		return RtsOrder.new(RtsOrder.Kind.MOVE, gate.map_index, goal)
	var kind := RtsOrder.Kind.GARRISON
	if unit.kind == "worker":
		if gate.side != 0 or gate.health >= gate.MAX_HEALTH:
			return null
		kind = RtsOrder.Kind.REPAIR
	elif repair_only:
		return null
	elif gate.side > 0:
		kind = RtsOrder.Kind.ATTACK
	return RtsOrder.new(kind, gate.map_index, gate.global_position, gate)


func _gate_cursor_order(gate: CityGate, repair_only: bool) -> RtsOrder:
	var post := source._gate_posts[gate.map_index]
	var repair: RtsOrder
	for i in selected_units.size():
		var order := _gate_order(gate, i, repair_only)
		if order == null or (order.kind != RtsOrder.Kind.MOVE and not post.accepts(selected_units[i], order)):
			continue
		# In a mixed group, show the garrison action even if a worker is first.
		if order.kind != RtsOrder.Kind.REPAIR or repair_only:
			return order
		repair = order
	return repair


func _order_gate(gate: CityGate, screen: Vector2, queued: bool, repair_only := false) -> bool:
	if source.paused or source.finished:
		return false
	var accepted := false
	for i in selected_units.size():
		var order := _gate_order(gate, i, repair_only)
		if order != null and source.command(selected_units[i], order, queued):
			accepted = true
	if accepted:
		if gate.side > 0 and not gate.broken:
			attack_order_accepted.emit(screen)
		else:
			work_order_accepted.emit(screen)
	else:
		sounds.reject()
		if gate.side > 0 and not repair_only:
			_announce("请选择军士或武将攻打敌方城门。")
		elif repair_only or selected_units.all(func(u): return u.kind == "worker"):
			_announce("请选择己方受损的城门。")
		elif gate.broken:
			_announce("城门已被攻破，修复后才能驻守。")
		elif gate.side == 0 and gate.garrison.size() >= SourceMatch.GatePost.CAPACITY:
			_announce("城门驻军已满。")
	return accepted


func _set_gate_rally(index: int, point: Vector3) -> void:
	if index != source.active_map or not source.can_control_gate(index):
		return
	if source.set_gate_rally(index, point):
		_set_mode("")
		_mark_order(source.city_gate(index).rally)
	else:
		sounds.reject()
		_announce("请在本城内选择可通行的集结点。")


func _create_minimap(index: int) -> RtsMinimap:
	var minimap := super._create_minimap(index)
	minimap.move_requested.connect(func(region: int, point: Vector3, _queued: bool):
		if prop_id == GATE_ID:
			_set_gate_rally(region, point)
		elif selected_building != null and selected_building.kind in ["inn", "arsenal", "stable"] and selected_building.map_index == region:
			_set_rally(selected_building, point))
	return minimap


func _can_attack_at(index: int, enemy: RtsUnit = null) -> bool:
	return selected_units.any(func(u): return u.side == 0 and source.can_attack_at(u, index, enemy))


func _is_delivery_target(site: RtsStructure) -> bool:
	if site != null and site.kind == "arch" and site.is_complete():
		for unit in selected_units:
			if _selectable(unit) and unit.home_city == site.map_index and SourceMatch.PackHorses.loaded(unit):
				return true
	return super._is_delivery_target(site)


func _can_open_haul(site: RtsStructure) -> bool:
	return site != null and site.kind == "warehouse" and site.side == 0 and site.is_complete() \
			and selected_units.size() == 1 and selected_units[0].kind == "worker" and selected_units[0].cargo_material == 0 \
			and not SourceMatch.PackHorses.loaded(selected_units[0])


func _work_at(screen: Vector2, point: Vector3, arch: RtsStructure = null) -> Node3D:
	if arch == null and order_mode.is_empty() and _has_workers():
		var statue := source.statues.pick(screen)
		if statue != null:
			return statue
		var depot := _structure_at(screen, point, 0)
		if _can_open_haul(depot):
			return depot
	return super._work_at(screen, point, arch)


func _context(screen: Vector2, point: Vector3, index: int, queued: bool) -> void:
	if prop_id == GATE_ID:
		_set_gate_rally(index, point)
		return
	if not selected_units.is_empty():
		var friendly := _unit_at(screen, 0)
		if friendly != null and (friendly.is_ship() or friendly.deployed or friendly.kind == "kite_cart") and friendly not in selected_units:
			var boarded := false
			for person in selected_units:
				if source.command(person, RtsOrder.new(RtsOrder.Kind.BOARD, index, friendly.position, friendly), queued):
					boarded = true
			if boarded and not queued:
				_choose([friendly], false)
				_refresh_text()
			return
		if selected_units.all(func(u): return u.is_ship()):
			for ship in selected_units:
				var enemy_ship := _unit_at(screen, 1)
				var action := RtsOrder.Kind.MOVE if enemy_ship == null else RtsOrder.Kind.ATTACK
				source.command(ship, RtsOrder.new(action, index, point, enemy_ship), queued)
			return
		if friendly != null and friendly.kind == "horse" and friendly not in selected_units:
			for rider in selected_units:
				if source.command(rider, RtsOrder.new(RtsOrder.Kind.MOUNT, index, friendly.position, friendly), queued):
					work_order_accepted.emit(screen)
					return
			_announce("请选择未骑乘的军士、武将或民夫。")
			return
		var enemy := _unit_at(screen, 1)
		if enemy != null and _can_attack_at(index, enemy):
			super._context(screen, point, index, queued)
			return
		if enemy == null and friendly == null and _can_attack_at(index):
			var cell := source.maps[index].world_to_cell(point)
			var trap := source.fields.trap_at(source, index, cell, 0)
			if not trap.is_empty() and trap.visible and source.hostile(0, trap.side):
				for member in selected_units:
					source.command(member, RtsOrder.new(RtsOrder.Kind.ATTACK_TRAP, index, point), queued)
				attack_order_accepted.emit(screen)
				return
			for visit in source._visits.values():
				if visit.map_index != index or not visit.attackable():
					continue
				var feet := source.camera().unproject_position(visit.location())
				var head := source.camera().unproject_position(visit.location() + Vector3.UP * 1.65)
				if screen.distance_to(Geometry2D.get_closest_point_to_segment(screen, feet, head)) > 10:
					continue
				for member in selected_units:
					source.command(member, RtsOrder.new(RtsOrder.Kind.ATTACK, index, visit.location(), visit), queued)
				attack_order_accepted.emit(screen)
				return
		if _has_workers():
			var statue := source.statues.pick(screen)
			if statue != null:
				for worker in selected_units:
					if worker.kind == "worker" and source.statues.assign(worker, statue, queued):
						work_order_accepted.emit(screen)
						break
				return
		if index == RtsMatch.CityConnections.FIELD and enemy == null:
			var link := _city_link_at(screen, point)
			if not link.is_empty():
				_enter_city(link, screen, queued)
				return
		elif index != RtsMatch.CityConnections.FIELD and enemy == null:
			var gate := _order_gate_at(screen, point)
			if gate != null and gate.side >= 0:
				_order_gate(gate, screen, queued)
				return
			var wall := _wall_at(screen)
			if not wall.is_empty():
				_order_wall(wall, screen, queued)
				return
		var depot := _structure_at(screen, point, 0)
		if depot != null and depot.kind in ["stable", "shipyard", "arsenal"] and depot.is_complete() and _has_workers():
			var accepted := false
			for worker in selected_units:
				if source.command(worker, RtsOrder.new(RtsOrder.Kind.WORKSHOP, index, depot.position, depot), queued):
					accepted = true
			if accepted:
				work_order_accepted.emit(screen)
				if not queued:
					_choose([], false)
					selected_building = depot
					_refresh_text()
			return
		if depot != null and depot.is_complete() and depot.is_barracks():
			var accepted := false
			for unit in selected_units:
				var order := RtsOrder.new(RtsOrder.Kind.TRAIN, index, depot.position, depot, source.barracks.course(depot, unit))
				if source.command(unit, order, queued):
					accepted = true
			if accepted:
				work_order_accepted.emit(screen)
				if not queued:
					_choose([], false)
					selected_building = depot
					_refresh_text()
			else:
				sounds.reject()
				_announce("精锐兵营只接收本城的刀兵、枪兵或弓兵。" if depot.kind == "elite_barracks" else "请派本城民夫或军士入营。")
			return
		if depot != null and depot.is_complete() and depot.kind in ["farm", "workshop"] and _has_workers() and not queued:
			super._context(screen, point, index, false)
			if not source.skirmish.is_empty() and selected_units.any(func(unit): return unit.assigned == depot):
				_choose([], false)
				selected_building = depot
				_refresh_text()
			return
		if not queued and _can_open_haul(depot):
			_open_haul(depot)
			return
		if _is_delivery_target(depot):
			var accepted := false
			for unit in selected_units:
				if source.command(unit, RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, index, point, depot), queued):
					accepted = true
			if accepted:
				work_order_accepted.emit(screen)
			return
	elif selected_building == null or selected_building.side != 0 or (
			selected_building.kind not in ["arch", "inn", "arsenal", "stable"] and not selected_building.is_barracks()):
		return
	super._context(screen, point, index, queued)


func _prepare_study(id: String, phase: int, seed_value := 1) -> void:
	_close_build_menu()
	study_id = id
	study_stage = phase
	study_seed = seed_value
	order_mode = "model_study"
	_announce("点击地面预览%s，右键取消。" % _study_label())


func _study_label() -> String:
	if Catalog.ACCESSORIES.has(study_id):
		return Catalog.ACCESSORIES[study_id]
	return source.config.profiles[study_id].label


func _send_patrol(point: Vector3, queued: bool) -> void:
	var count := 0
	for member in selected_units:
		if member.can_patrol() and source.command(member, RtsOrder.new(RtsOrder.Kind.PATROL, source.active_map, point), queued):
			count += 1
	if count == 0:
		_announce("请在当前地图选择另一处可到达的巡逻地点。")
		return
	if not queued:
		_set_mode("")
	_mark_order(point)
	_announce("%d 名将士已收到巡逻命令。" % count)


func _use_mode(screen: Vector2, queued: bool) -> void:
	if order_mode == "patrol":
		_send_patrol(source.ground_point(screen), queued)
		return
	if order_mode == "skill":
		var target: String = BattlePanel.Rules.describe(skill_id).target
		var reason: String
		if target == "ground":
			var cell := source.maps[source.active_map].world_to_cell(source.ground_point(screen))
			reason = RtsMatch.SkillCast.request(source, skill_user, skill_id, null, cell)
		else:
			var recipient := _unit_at(screen, 1 if target == "enemy" else 0)
			if recipient == null and target == "ally":
				recipient = _unit_at(screen, 1)
			reason = RtsMatch.SkillCast.request(source, skill_user, skill_id, recipient)
		if reason.is_empty() or not is_instance_valid(skill_user) or not skill_user.alive:
			_set_mode("")
		if not reason.is_empty():
			_announce(reason)
		return
	if order_mode == "manifest":
		_announce("请点击运输或持续运输。")
		return
	if order_mode == "haul":
		var panel = worker_hud.transport
		if not is_instance_valid(panel.worker) or not panel.worker.alive or not is_instance_valid(panel.depot) or panel.depot.destroyed:
			_set_mode("")
			return
		var dest: Node3D = _unit_at(screen, 0)
		if dest == null or dest.kind != "supply_cart":
			dest = _structure_at(screen, source.ground_point(screen), 0)
		if source.Haul.dispatch(source, panel.worker, panel.depot, dest, panel.draft, panel.continuous):
			_set_mode("")
			work_order_accepted.emit(screen)
			_refresh_text()
		return
	if order_mode == "sortie":
		if selected_units.size() == 1 and selected_units[0].map_index == source.active_map:
			if not RtsMatch.Siege.launch(source, selected_units[0], source.ground_point(screen)):
				return
		_set_mode("")
		return
	if order_mode in ["dock", "sea_rally"]:
		var site := _dock_site
		var point := source.ground_point(screen)
		if not source.navy.ready(site) or not point.is_finite() or source.active_map != 1:
			_set_mode("")
			return
		var cell := source.maps[1].world_to_cell(point)
		if order_mode == "sea_rally":
			var berth := site.dock_cell + source.navy.direction(site.dock_cell)*3
			if source.navy.route(berth, cell).is_empty():
				_announce("集结点须与码头水域相连。")
				return
			site.rally = source.maps[1].cell_center(cell)
		elif not source.navy.place(site, cell):
			return
		_set_mode("")
		_return_to_yard(site)
		return
	if order_mode == "model_study":
		show_study_at(source.maps[source.active_map].world_to_cell(source.ground_point(screen)))
		order_mode = ""
	elif order_mode == "rally" and prop_id == GATE_ID:
		_set_gate_rally(source.active_map, source.ground_point(screen))
	elif order_mode == "repair":
		var gate := _gate_at(screen)
		if gate != null:
			if _order_gate(gate, screen, queued, true) and not queued:
				_set_mode("")
			return
		var building := _structure_at(screen, source.ground_point(screen), 0)
		if building == null or (building.is_complete() and building.health >= building.data.hp):
			sounds.reject()
			_announce("请选择己方受损建筑或工地。")
			return
		var kind := RtsOrder.Kind.REPAIR if building.is_complete() else RtsOrder.Kind.BUILD
		var accepted := false
		for unit in selected_units:
			if source.command(unit, RtsOrder.new(kind, building.map_index, building.position, building), queued):
				accepted = true
		if accepted:
			work_order_accepted.emit(screen)
		if not queued:
			_set_mode("")
	elif order_mode == "collect":
		var point := source.ground_point(screen)
		if _work_at(screen, point) == null:
			sounds.reject()
			_announce("请选择树木、铁矿、农场、作坊、牌楼或仓库。" if _has_delivery(source.active_map) else "请选择树木、铁矿、农场或作坊。")
			return
		_context(screen, point, source.active_map, queued)
		_set_mode("")
	else:
		super._use_mode(screen, queued)
		if order_mode.is_empty():
			_close_build_menu()


func show_study_at(cell: Vector2i) -> void:
	if not source.maps[source.active_map].playable_cells.has_point(cell):
		return
	if is_instance_valid(study):
		study.free()
	if Catalog.ACCESSORIES.has(study_id):
		study = ConstructionArt.make_accessory(study_id)
		source.maps[source.active_map].add_child(study)
		study.position = source.maps[source.active_map].cell_center(cell)
		_state_key = ""
		return
	var building: Dictionary = {}
	for b: Dictionary in source.config.buildings.values():
		if b.model_id == study_id:
			building = b
			break
	study = Study.make(source.maps[source.active_map], cell, source.config.profiles[study_id],
			source.mask_origins.get(study_id, []), building, study_stage, study_seed)
	_state_key = ""
	_announce("%s预览位于 (%d, %d)" % [source.config.profiles[study_id].label, cell.x, cell.y])


func _group(index: int, save: bool, center := false) -> void:
	if save and _has_workers() and selected_units.any(func(u): return u.kind != "worker"):
		_announce("民夫和军士需要分开编队。")
		return
	super._group(index, save, center)


func _choose(picked: Array[RtsUnit], additive: bool) -> void:
	battle_panel.hide()
	if order_mode == "skill":
		_set_mode("")
	hand.invalidate_target()
	selected_plot = {}
	gate_members.clear()
	worker_hud.commander.hide()
	prop_id = ""
	_statue_key = ""
	if order_mode in ["collect", "repair", "manifest", "haul", "patrol"]:
		_set_mode("")
	super._choose(picked, additive)
	if not picked.is_empty():
		sounds.select_unit(picked[0])


func _click_select(screen: Vector2, additive: bool, double_click := false) -> void:
	if source.active_map == 1 and _unit_at(screen, 0) == null:
		var point := source.ground_point(screen)
		for site in source.structures:
			if site.kind == "shipyard" and site.side == 0 and is_instance_valid(site.pier) and point.distance_to(site.pier.position) < 1.7:
				_return_to_yard(site)
				return
	super._click_select(screen, additive, double_click)
	if selected_building != null and selected_building.kind == "farm":
		var camera := source.camera()
		var origin := camera.project_ray_origin(screen)
		var ray := camera.project_ray_normal(screen)
		var best := INF
		for plot in selected_building.plots:
			var model: Node3D = plot.grown if plot.job == "grain" and plot.grown.visible else plot.base
			for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
				var inverse := mesh.global_transform.affine_inverse()
				var hit: Variant = mesh.get_aabb().intersects_ray(inverse * origin, inverse.basis * ray)
				if hit is Vector3:
					var distance := origin.distance_to(mesh.to_global(hit))
					if distance < best:
						selected_plot = plot
						best = distance
	if selected_building == null and selected_units.is_empty() and source.active_map == 1:
		var other := _structure_at(screen, source.ground_point(screen), 1)
		if other != null and other.kind == "village":
			selected_building = other
			selected_resource = null
			_state_key = ""
	if is_instance_valid(selected_building):
		sounds.select_structure(selected_building)
	elif is_instance_valid(selected_resource):
		sounds.select_resource(selected_resource)
	if selected_units.is_empty() and selected_building == null and selected_resource == null:
		var region := source.maps[source.active_map]
		if _gate_at(screen) != null:
			_select_gate()
			return
		var point := source.ground_point(screen)
		if not region.is_explored(point):
			return
		var statue := source.statues.pick(screen)
		if statue != null:
			prop_id = "MODEL-144" if statue.get_meta("is_head") else statue.get_meta("model_id")
			_statue_key = statue.get_meta("statue_key")
			return
		var cell := region.world_to_cell(point)
		for row: Dictionary in region.layout.source_objects.objects:
			if row.model_id == "MODEL-144" and not source.skirmish.is_empty():
				# The recorded origin is stale once picked up, moved or consumed.
				continue
			if cell == Vector2i(floori(row.at[0]), floori(row.at[1])):
				prop_id = row.model_id
				_statue_key = "%d/%d" % [source.active_map, row.source_index]
				break


func selected_statue_repaired() -> bool:
	return source.statues.completed.has(_statue_key)


func _selected_profile() -> String:
	if selected_building != null:
		return selected_building.data.model_id
	if not selected_units.is_empty():
		return selected_units[0].data.model_id
	if is_instance_valid(selected_resource):
		return selected_resource.get_meta("model_id", "")
	return prop_id


func _refresh_text() -> void:
	if prop_id == "MODEL-144" and not source.skirmish.is_empty():
		var head: Node3D = source.statues.heads.get(_statue_key)
		if head == null or not head.visible or head.get_meta("statue_map") != source.active_map:
			prop_id = ""
			_statue_key = ""
	if order_mode == "skill" and (not is_instance_valid(skill_user) or not skill_user.alive or skill_user.map_index != source.active_map):
		_set_mode("")
	if order_mode in ["manifest", "haul"]:
		var panel = worker_hud.transport
		if not _selectable(panel.worker) or not is_instance_valid(panel.depot) or panel.depot.destroyed:
			_set_mode("")
	if is_instance_valid(departing):
		if departing.map_index == RtsMatch.CityConnections.FIELD:
			var arrived := departing
			departing = null
			_switch(RtsMatch.CityConnections.FIELD)
			source.center_camera(arrived.position)
			if source.skirmish.is_empty() or arrived not in selected_units:
				_choose([arrived], false)
		elif departing.orders.is_empty() or departing.orders[0].map_index != RtsMatch.CityConnections.FIELD:
			departing = null
	if _build_menu and order_mode in source.BUILD_KINDS:
		var reason := source.ConstructionRules.blocked_reason(source, order_mode)
		if not reason.is_empty():
			_set_mode("")
			_announce("建造条件已变化。%s。" % reason)
	var workers_only := selected_units.all(func(u): return u.kind == "worker")
	var use_icons := workers_only and selected_building == null and selected_resource == null and prop_id.is_empty() and not show_debug_controls and not is_instance_valid(study)
	var panel_selected := selected_building != null and (selected_building.kind in ["inn", "arsenal", "village", "temple", "market"] or selected_building.is_barracks())
	var classic := not show_debug_controls and (prop_id == GATE_ID or panel_selected or (not source.skirmish.is_empty() and not is_instance_valid(study)))
	_show_worker_hud(classic or use_icons or (_build_menu and _has_workers()))
	_refresh_city_tabs()
	group_bar.refresh()
	worker_hud.commander.visible = not source.skirmish.is_empty() and use_icons and selected_units.is_empty() and selected_city < 0
	if worker_hud.visible:
		var farmers: Array[RtsUnit] = []
		if workers_only:
			farmers = selected_units
		worker_hud.town_map.map_index = _city_minimap.map_index
		worker_hud.refresh(source, farmers, _build_menu, order_mode)
	if not editing_tax:
		_tax_target = null
	if not _office_selected():
		office_panel.hide()
	worker_hud.opening.sync(classic, not use_icons)
	var stock := source.stocks[source.local_city()]
	_map_name.text = source.config.maps[source.active_map].label
	_map_name.tooltip_text = source.player_name
	var map_color := source.team_color if source.active_map == 1 else source.city_color(source.active_map)
	_map_name.add_theme_color_override("font_color", map_color.lightened(0.35))
	_resource_values.residents.text = str(source.residents)
	_resource_values.workers.text = "%d/%d" % [source.worker_count(), source.population_limit()]
	_resource_values.gold.text = str(source.treasury)
	_resource_values.time.text = "%02d:%02d" % [int(source.elapsed) / 60, int(source.elapsed) % 60]
	for key: String in source.STORES:
		_resource_values[key].text = str(stock.count(key))
	_objective.text = "F2 保存进度，F3 载入进度。\nShift + F1–F%d 切换地图。%s可操作单位。" % [source.maps.size(), source.config.maps[source.local_city()].label]
	if use_icons or (_build_menu and _has_workers()):
		_state_key = ""
		return
	var id := _selected_profile()
	_selection_title.text = source.config.profiles[id].label if source.config.profiles.has(id) else _map_name.text
	_selection.text = "左键选择或框选，右键地面移动。"
	var commands_key := ""
	_selection_icon.hide()
	_selection_meter.hide()
	if selected_building != null:
		var b := selected_building
		var cells := RtsStructure.footprint_count(b.areas)
		_selection_title.text = b.data.label
		_selection.text = "耐久 %d　占地 %d 格" % [b.health, cells]
		_selection_icon.texture = _asset(_building_icon(b.kind))
		_selection_icon.show()
		if not b.is_complete():
			_selection.text = "施工 %d%%　占地 %d 格\n右键工地可增派民夫" % [int(b.progress * 100), cells]
			_selection_meter.value = b.progress
			_selection_meter.show()
		elif b.kind == "arsenal" and b.side == 0 and source.config.units.has("ballista"):
			_selection.text += "\n制造队列 %d/%d" % [b.queue.size(), worker_hud.opening.Arsenal.CAPACITY]
			if not b.queue.is_empty():
				_selection.text += "　剩余 %d 秒" % ceili(b.queue[0].remaining)
				_selection_meter.value = worker_hud.opening.Arsenal.progress(b)
				_selection_meter.show()
		elif b.kind == "elite_barracks":
			_selection.text += "\n精锐升级 %d/%d　右键派遣刀兵、枪兵或弓兵" % [b.queue.size(), source.barracks.CAPACITY]
		elif b.kind in source.TRAINING:
			_selection.text += "\n训练 %d/%d　驻营 %d/%d" % [source.barracks.count(b, false),
					source.barracks.CAPACITY, source.barracks.count(b, true), source.barracks.CAPACITY]
		elif b.kind in ["farm", "workshop"]:
			_selection.text += "\n右键派工　工位 %d/%d" % [b.reserved_jobs.size(), source.config.facility_capacity]
			if b.kind == "farm":
				_selection.text += "　新田需 40 木材"
		elif b.kind in ["house", "house_alt"]:
			_selection.text += "\n劳力上限 +%d" % source.config.house_capacity
		elif b.kind == "warehouse":
			_selection.text += "\n可交回采集物资"
		elif b.kind == "office":
			_selection.text += "\n民心 %d　税率 %d%%" % [source.city_morale(b.map_index), source.tax_rate if b == source.home else b.tax_rate]
		elif b.kind == "village":
			_selection.text += "\n税率 %d%%　人口 %d" % [b.tax_rate, b.villagers] if b.side == 0 else "\n无相关信息。"
		elif b.kind == "arch":
			_selection.text += "\n民夫队列 %d/10" % b.queue.size()
			if not b.queue.is_empty():
				_selection.text += "　进度 %d/250" % int(b.queue[0].progress) if b.queue[0].started else "　等待启动"
		commands_key = "%s/%d/%s/%s/%d/%s" % [b.kind, b.queue.size(), b.is_complete(), b.repeat_recruit, b.side, editing_tax]
		if b.kind == "market":
			commands_key += "/%d" % worker_hud.opening.market.mode
		if b.kind == "arsenal" and source.research != null:
			commands_key += "/%s/%s" % [source.research.revision, RtsMatch.Arsenal.staffed(b)]
		if b.kind == "shipyard":
			commands_key += "/%s/%s" % [b.dock_cell, source.research.has_tower_ship()]
		if b.kind == "stable":
			commands_key += "/%s" % source.research.has_horse_manual()
		if b.kind == "inn":
			commands_key += "/%s" % [b.inn_hired or b.inn_guests.is_empty()]
		if b.kind in source.TRAINING:
			commands_key += "/%d" % source.barracks.count(b, true)
		for worker: RtsUnit in b.reserved_jobs:
			commands_key += "/%d-%s-%s" % [worker.get_instance_id(), b.reserved_jobs[worker], worker.resting]
	elif selected_units.size() == 1:
		var u := selected_units[0]
		_selection_title.text = u.data.label
		_selection.text = "模型 %s　生命基数 %d" % [id, int(u.data.hp)]
		if u.kind == "general":
			_selection.text = "%s　%s" % [source.config.profiles[id].label, _selection.text]
		if u.kind in RtsUnit.ENGINES:
			_selection_icon.texture = _asset("arsenal/" + u.kind)
			_selection_icon.show()
			_selection.text = "耐久 %d/%d　射程 %s–%s\n%s" % [u.health, u.data.hp, u.data.get("min_range", 0),
					u.data.range, u.intent if not u.intent.is_empty() else "待命"]
		if u.kind == "worker":
			_selection_icon.texture = _asset("hud/worker")
			_selection_icon.show()
			_selection.text = "生命 %d　劳力 %d　负重 %d/%d\n%s" % [u.health, u.labor_level, u.cargo_material, u.carry_capacity(), u.intent if not u.intent.is_empty() else "闲置"]
			if not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.BUILD:
				var site := u.orders[0].target as RtsStructure
				if is_instance_valid(site) and not site.destroyed:
					_selection.text += "　%s %d%%" % [site.data.label, int(site.progress * 100)]
					_selection_meter.value = site.progress
					_selection_meter.show()
			if u.intent == "采集步进":
				_selection.text += "　采集进度 %d/1000" % int(u.work_time)
		commands_key = "unit-" + u.intent + str(u.mount != null) + str(u.passengers.size()) + str(u.deployed) + str(u.flight > 0)
	elif selected_units.size() > 1:
		_selection_title.text = "已选 %d 人" % selected_units.size()
		commands_key = "units" + str(selected_units.any(func(u): return u.mount != null))
	elif is_instance_valid(selected_resource):
		_selection.text = "资源余量 %d/%d" % [selected_resource.remaining, selected_resource.capacity]
	elif prop_id == GATE_ID and source.city_gate(source.active_map) != null:
		var gate := source.city_gate(source.active_map)
		var controlled := gate.side == 0
		_selection_title.text = "城门"
		_selection.text = "耐久 %d/%d" % [gate.health, gate.MAX_HEALTH]
		if not controlled:
			gate_members.clear()
			if order_mode == "rally":
				_set_mode("")
		else:
			for i in range(gate_members.size() - 1, -1, -1):
				if not is_instance_valid(gate_members[i]) or gate_members[i] not in gate.garrison:
					gate_members.remove_at(i)
		commands_key = "gate/%s/%s/%s/%s/%s" % [controlled, gate.locked, gate.broken, gate.garrison.is_empty(), gate_members.is_empty()]
	elif not id.is_empty():
		_selection.text = id
	office_panel.visible = _office_selected() or (editing_tax and not classic)
	if office_panel.visible:
		_dossier.hide()
		_recruits.hide()
		_farm_panel.hide()
		var city := selected_building.kind == "office"
		_selection_title.text = "州府" if city else "村庄"
		_selection_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		office_panel.refresh(selected_building, source.city_morale(selected_building.map_index),
				source.public_order if selected_building == source.home else selected_building.local_order,
				source.tax_rate if selected_building == source.home else selected_building.tax_rate, editing_tax)
	else:
		_refresh_building_panels()
	if _farm_panel.visible and is_instance_valid(_farm_panel.selected):
		commands_key += "/slot/%d" % _farm_panel.selected.get_instance_id()
	var members := PackedStringArray()
	for member in selected_units:
		members.append("%d:%s" % [member.get_instance_id(), member.kind])
	var member_key := "/".join(members)
	if not selected_units.is_empty():
		commands_key += "/" + member_key + "/" + str(selected_units[0].stance)
	if member_key != _portrait_key:
		_portrait_key = member_key
		_refresh_portraits()
	for member: RtsUnit in _portrait_meters:
		_portrait_meters[member].value = member.health / float(member.data.hp)
	_portrait_scroll.visible = selected_units.size() > 1
	if _has_workers():
		commands_key += "/abandon/" + str(selected_units.any(source.can_abandon_work))
	var key := "%s-%s-%s-%d-%d" % [id, commands_key, is_instance_valid(study), selected_building.get_instance_id() if selected_building != null else 0, source.active_map]
	if key != _state_key:
		_state_key = key
		_refresh_actions()
		if classic:
			worker_hud.opening.style_orders()


func _building_icon(kind: String) -> String:
	if kind == "village":
		return "opening/village"
	if kind in source.BUILD_KINDS:
		return "construction/" + kind
	return super._building_icon(kind)


func _command(caption: String, icon: String, callback: Callable, detail := "") -> Button:
	var button := super._command(caption, icon, callback, detail)
	button.set_meta("caption", caption)
	button.custom_minimum_size = Vector2(76, 33)
	return button


func _battle_button(caption: String, motif: String, callback: Callable, tone := "jade") -> Button:
	var button := _command(caption, "", callback)
	button.icon = BattlePanel.Art.texture(motif, tone)
	return button


func _office_button(icon: String, tip: String, callback: Callable) -> void:
	var button := _hud_button(_command_row, "", tip, callback, icon, Vector2(48, 48))
	button.set_meta("caption", tip)
	button.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	button.add_theme_constant_override("icon_max_width", 40)
	button.add_theme_stylebox_override("normal", _style(Color("#241611"), Color("#ba9156"), 3))


func _gate_button(label: String, icon: String, action: Callable, enabled := true) -> void:
	var button := _command(label, "", action)
	var path := "res://ui/assets/gate_commands/%s.png" % icon
	button.icon = load(path) if ResourceLoader.exists(path) else load("res://ui/assets/gate_commands/%s.svg" % icon)
	button.expand_icon = true
	button.disabled = not enabled


func _release_gate(all: bool) -> void:
	if prop_id != GATE_ID or not source.can_control_gate(source.active_map):
		return
	var members: Array[RtsUnit] = []
	if not all:
		if gate_members.is_empty():
			return
		members.assign(gate_members)
	if source.release_gate(source.active_map, members):
		gate_members.clear()
		_refresh_text()


func _gate_actions() -> void:
	var index := source.active_map
	var gate := source.city_gate(index)
	if gate == null or gate.side != 0:
		return
	_gate_button("集结点", "rally", _set_mode.bind("rally"))
	_gate_button("城门开锁" if gate.locked else "城门上锁", "unlock" if gate.locked else "lock",
			source.toggle_city_gate.bind(index), not gate.broken)
	_gate_button("离营", "release", _release_gate.bind(false), not gate_members.is_empty())
	_gate_button("全体离营", "release_all", _release_gate.bind(true), not gate.garrison.is_empty())


func _worker_exit_command(worker: RtsUnit) -> void:
	_command("撤出", "worker/return", source.abandon_work.bind(worker), "放弃工作并丢弃货物")


func _release_mounts() -> void:
	for rider in selected_units:
		RtsMatch.Stable.release(source, rider)
	_refresh_text()


func _toggle_breeding(site: RtsStructure) -> void:
	if not source.paused and not source.finished:
		site.repeat_recruit = not site.repeat_recruit
		_refresh_text()


func _refresh_actions() -> void:
	for child in _command_row.get_children():
		_command_row.remove_child(child)
		child.queue_free()
	_command_title.text = "调整赋税" if editing_tax else "操作"
	if editing_tax:
		_office_button("orders/confirm", "确认赋税（Enter）", _finish_tax.bind(true))
		_office_button("orders/discard", "取消调整（Esc）", _finish_tax.bind(false))
		return
	var id := _selected_profile()
	if show_debug_controls:
		_command("模型图鉴", "orders/book", catalog.open_for.bind(id if not id.is_empty() else "MODEL-007"))
	if is_instance_valid(study) and (prop_id != GATE_ID or show_debug_controls):
		_command("移除预览", "worker/cancel", func(): study.free(); _state_key = "")
	if prop_id == GATE_ID:
		_gate_actions()
		return
	if selected_building != null:
		var b := selected_building
		if not b.is_complete():
			_command("取消施工", "worker/cancel", source.cancel_structure.bind(b), "退回未施工部分的资源")
			return
		if b.kind in ["farm", "workshop"] and not worker_hud.opening.pending_jobs.is_empty():
			_office_button("orders/confirm", "确认分工（Enter）", worker_hud.opening.finish_jobs.bind(true))
			_office_button("orders/discard", "取消分工（Esc）", worker_hud.opening.finish_jobs.bind(false))
		elif b.kind in ["farm", "workshop"] and not source.skirmish.is_empty() and not show_debug_controls:
			# The portrait strip handles assignments on the original city screen.
			return
		elif b.kind == "farm" and _farm_panel.visible:
			_farm_actions(b)
		elif b.kind == "workshop":
			for worker: RtsUnit in b.reserved_jobs:
				if worker_hud.visible and worker_hud.opening.workshop_member != worker:
					continue
				var job: String = b.reserved_jobs[worker]
				for kind: String in ["food", "wine"]:
					if kind != job:
						var food := kind == "food"
						_command("制粮" if food else "酿酒", "opening/rations_cmd" if food else "opening/drink_cmd", source.economy.assign_job.bind(b, worker, kind),
								"3 谷物和 1 生肉制成 4 食物" if food else "1 谷物酿成 1 酒")
				if not job.is_empty():
					_worker_rest_command(b, worker)
				_worker_exit_command(worker)
			if worker_hud.visible and b.reserved_jobs.values().any(func(value): return value != ""):
				_rest_all_commands(b)
		elif b.is_barracks() and b.side == 0:
			_gate_button("集结点", "rally", _set_mode.bind("rally"))
			if b.kind in source.TRAINING:
				_gate_button("全体军士离营", "release_all", source.barracks.release.bind(b), source.barracks.count(b, true) > 0)
			elif not b.queue.is_empty():
				_command("撤销末项", "orders/undo", source.cancel_job.bind(b))
			if show_debug_controls and b.kind in source.TRAINING and not b.queue.is_empty():
				_command("撤销末项", "orders/undo", source.cancel_job.bind(b))
		elif b.kind == "shipyard" and b.side == 0 and source.config.units.has("reed_ship"):
			var docked := b.dock_cell != source.navy.NONE
			var staffed := not b.reserved_jobs.is_empty()
			_command("移动码头" if docked else "建造码头", "shipyard/dock", _choose_dock.bind(b),
					"请先派遣民夫" if not staffed else ("选择新岸边" if docked else _cost_text(source.navy.DOCK_COST))).disabled = not staffed
			_command("集结点", "stable/rally", _choose_dock.bind(b, true)).disabled = not docked
			for kind: String in source.navy.TYPES:
				var stats: Dictionary = source.config.units[kind]
				var locked := kind == "tower_ship" and not source.research.has_tower_ship()
				_command("生产" + str(stats.label), "shipyard/" + kind, source.navy.enqueue.bind(b, kind),
						"需要翰林院研究楼船" if locked else _cost_text(stats.cost)).disabled = locked or not staffed or not docked or b.queue.size() >= 10
		elif b.kind == "stable" and b.side == 0 and source.config.units.has("horse"):
			var full := b.queue.size() >= RtsMatch.Stable.LIMIT
			var unlocked := source.research.has_horse_manual()
			_command("饲养普通马匹", "stable/breed", RtsMatch.Stable.enqueue.bind(source, b, false),
					_cost_text(RtsMatch.Stable.COST)).disabled = full
			_command("饲养战马", "stable/train", RtsMatch.Stable.enqueue.bind(source, b, true),
					_cost_text(RtsMatch.Stable.WAR_COST) if unlocked else "需要翰林院研究马经").disabled = full or not unlocked
			_command("集结点", "stable/rally", _set_mode.bind("rally"), "设置马匹出栏后的集结地点")
			_command("停止循环" if b.repeat_recruit else "循环饲养", "worker/repeat", _toggle_breeding.bind(b))
		elif b.kind == "arsenal" and b.side == 0 and source.config.units.has("ballista"):
			for kind: String in RtsMatch.Arsenal.TYPES:
				var stats: Dictionary = source.config.units[kind]
				var reason := RtsMatch.Arsenal.requirement(source, b, kind)
				var detail := "%s，基础工时 %s 秒。%s" % [_cost_text(stats.cost), stats.seconds,
						reason if reason else "轮到制造时扣费，点击队列撤销"]
				var make := _command("制造" + stats.label, "arsenal/" + kind,
						worker_hud.opening.order_vehicle.bind(b, kind), detail)
				make.disabled = not reason.is_empty()
			_command("集结点", "stable/rally", _set_mode.bind("rally"), "也可右键地面设置出厂集结点")
		elif b.kind == "market" and b.side == 0:
			var panel := worker_hud.opening.market
			if panel.mode == panel.OVERVIEW:
				_command("买入", "market/buy", panel.open.bind(true), "用金钱购买物资")
				_command("卖出", "market/sell", panel.open.bind(false), "出售库存换取金钱")
			else:
				_command("确定", "market/confirm", panel.finish.bind(true), "登记六项数量（Enter）")
				_command("取消", "market/cancel", panel.finish.bind(false), "放弃本次修改（Esc）")
		if show_debug_controls:
			_command("查看占地", "orders/muster", func():
				study_id = b.data.model_id
				study_stage = -2
				show_study_at(source.maps[source.active_map].world_to_cell(b.position)))
		if _can_edit_tax():
			_office_button("opening/tax", "调整赋税", _edit_tax)
			if b.kind == "office" and not source.skirmish.is_empty() and source.skirmish.ai > 0:
				_battle_button("外交", "treaty", battle_panel.open_treaties, "bronze")
			if show_debug_controls and b == source.home:
				_command("人口更新", "hud/worker", source.step_population, "执行一次人口更新")
		elif b.kind == "inn" and b.side == 0:
			_command("集结点", "orders/muster", _set_mode.bind("rally"), "新招募的武将将在此集结，也可右键地面设置。")
			if worker_hud.opening.inn.visible and not b.inn_hired and not b.inn_guests.is_empty():
				var panel := worker_hud.opening.inn
				var button := _command("招募", "orders/recruit", panel.hire)
				button.button_down.connect(panel.press_recruit)
		elif b.kind == "arch":
			_arch_actions(b)
			if not b.queue.is_empty() and (not worker_hud.visible or show_debug_controls):
				_command("撤销末项", "orders/undo", source.cancel_job.bind(b))
				if show_debug_controls:
					_command("推进一次", "hud/hourglass", source.step_recruit.bind(b))
					_command("推进到交付", "orders/return", func():
						for i in 252:
							var previous := source.worker_count()
							source.step_recruit(b)
							if source.worker_count() != previous: break)
	elif not selected_units.is_empty():
		if not source.skirmish.is_empty() and not _has_workers():
			_command("停止", "orders/stop", _stop)
			if selected_units.all(func(member): return member.summon_id >= 0):
				return
			if selected_units.size() == 1 and selected_units[0].kind in RtsUnit.UTILITY:
				var cart := selected_units[0]
				match cart.kind:
					"supply_cart":
						_command("拔营" if cart.deployed else "扎营", "arsenal/pack" if cart.deployed else "arsenal/camp",
								RtsMatch.Siege.deploy.bind(source, cart), "扎营后选中未骑乘的武将或士兵，右键入营补给")
						_command("装粮", "opening/rations_cmd", RtsMatch.Siege.load_food.bind(source, cart), "在己方城内补充食物").disabled = not source.owns_city(cart.map_index)
						_command("装酒", "opening/resource_wine", RtsMatch.Siege.load_wine.bind(source, cart), "在己方城内补充酒").disabled = not source.owns_city(cart.map_index)
					"ladder":
						_command("收梯" if cart.deployed else "架梯", "arsenal/ladder", RtsMatch.Siege.deploy.bind(source, cart),
								"靠近敌城外墙架梯，选中步兵右键云梯登城")
					"lantern_cart":
						_command("放飞孔明灯", "arsenal/lantern", _set_mode.bind("sortie"), "照亮沿途和目标区域").disabled = cart.flight > 0
					"kite_cart":
						_command("放飞天神鸢", "arsenal/kite", _set_mode.bind("sortie"), "步兵右键登车，最多两人").disabled = cart.flight > 0 or cart.passengers.is_empty()
				if not cart.passengers.is_empty() and cart.flight == 0:
					_command("离开", "arsenal/leave", RtsMatch.Siege.unload.bind(source, cart, 0))
					_command("全部离开", "arsenal/leave_all", RtsMatch.Siege.unload.bind(source, cart))
				if cart.deployed or cart.flight > 0:
					return
			if selected_units.size() == 1 and selected_units[0].is_ship():
				var ship := selected_units[0]
				_command("下船", "shipyard/land", source.navy.unload.bind(ship, 0)).disabled = ship.passengers.is_empty()
				_command("全部下船", "shipyard/land_all", source.navy.unload.bind(ship)).disabled = ship.passengers.is_empty()
				return
			if selected_units.any(func(u): return u.mount != null):
				_command("下马", "stable/dismount", _release_mounts)
			if selected_units.any(func(member): return member.kind in RtsUnit.ARTILLERY):
				_command("攻击移动", "hud/attack", _set_mode.bind("attack_move"), _key_name("attack_move"))
			if selected_units.any(func(member): return member.can_patrol()):
				var patrol := _battle_button("巡逻", "patrol", _set_mode.bind("patrol"))
				patrol.tooltip_text = ("巡逻　P" if _keys.find_key(KEY_P) == null else "巡逻") + "　选择地点后往返，按住 Shift 连续加点"
			var leader := _general()
			if selected_units.size() == 1 and worker_hud.opening.combat_card.is_visible_in_tree():
				_command("查看", "academy/topic_61", worker_hud.opening.combat_card.toggle_details, "切换人物详情与战况")
			elif selected_units.any(func(member): return member.has_stances()):
				var stance: int = selected_units.filter(func(member): return member.has_stances())[0].stance
				_battle_button(BattlePanel.STANCES[stance], BattlePanel.SYMBOLS[stance], battle_panel.open_stances)
			if leader != null and selected_units.size() == 1 and leader.side == 0:
				_command("武将技", "academy/topic_63", battle_panel.open_skills.bind(leader), "施放或分配技能点")
				_command("封赏", "academy/topic_64", preload("res://ui/rts/title_panel.gd").open.bind(self, leader))
			if leader != null and selected_units.size() > 1:
				var troops := _linkable_troops()
				if not troops.is_empty():
					var linked := troops.all(func(member): return member.commander == leader)
					_command("解散" if linked else "结队", "orders/disband" if linked else "opening/link", _link_troops.bind(leader, not linked))
			if source.active_map != RtsMatch.CityConnections.FIELD:
				_command("出城", "orders/door", _depart_city)
			else:
				_command("返回本城", "orders/return_home", _return_home)
			return
		if source.active_map != RtsMatch.CityConnections.FIELD:
			_command("出城", "orders/door", _depart_city)
		_command("停止", "orders/stop", _stop)
		if _has_workers() and source.owns_city(source.active_map):
			_command("建造", "orders/build", _open_build_menu)
			_command("采集", "orders/collect", _set_mode.bind("collect"), "自动采集并交回")
		if _has_workers():
			# Mixed selections use this panel instead of the worker-only grid.
			var abandon := _command("放弃工作", "worker/return", _abandon_work, "丢弃所选民夫的货物，货物不会入库")
			abandon.disabled = not selected_units.any(source.can_abandon_work)
			_command("交回", "orders/return", _return_cargo, "交回最近的仓库或牌楼")
		if show_debug_controls and selected_units.size() == 1 and selected_units[0].intent == "采集步进":
			_command("采集一步", "hud/gather_1", source.step_harvest.bind(selected_units[0]))
			_command("采集一份", "hud/gather_6", source.step_harvest.bind(selected_units[0], true))


func _general() -> RtsUnit:
	for member in selected_units:
		if member.kind == "general":
			return member
	return null


func _linkable_troops() -> Array[RtsUnit]:
	return selected_units.filter(func(member): return (member.kind in RtsUnit.SOLDIERS or member.kind in RtsUnit.ENGINES) \
			and member.alive and member.summon_id < 0 and member.side == 0 and not member.in_training and member.aboard == null)


func _link_troops(leader: RtsUnit, attached: bool) -> void:
	if not is_instance_valid(leader) or not leader.alive or leader.kind != "general" or leader.side != 0:
		return
	var count := source.units.filter(func(u): return u.alive and u.commander == leader).size()
	for member in _linkable_troops():
		if attached and member.commander != leader:
			if count >= preload("res://scripts/rts/units/general_titles.gd").MAX_FOLLOWERS:
				source.notice.emit("一队最多容纳一名武将和二十二名随员，器械也占名额。")
				break
			count += 1
		member.commander = leader if attached else null
	_state_key = ""


func _return_home() -> void:
	var groups := {}
	for unit in selected_units:
		var court := source.first_building("office", unit.home_city, unit.side)
		if court == null:
			court = source.home
		if not groups.has(court):
			groups[court] = []
		groups[court].append(unit)
	for court: RtsStructure in groups:
		var troops: Array = groups[court]
		var region := source.maps[court.map_index]
		var gate = source._gate_posts.get(court.map_index)
		var entry: Vector3 = gate.inside if gate != null else court.position
		var reserved: Array[Vector2i] = []
		for i in troops.size():
			var at := court.position + Vector3(-9, 0, 6) + _formation(i, troops.size())
			var cell := region.nearest_open(at, entry)
			if cell in reserved or region.route(entry, cell).is_empty():
				cell = region.reachable_contact(Rect2i(cell, Vector2i.ONE), entry, reserved)
				if not region.is_open(cell):
					cell = region.nearest_open(entry, entry)
			if region.is_open(cell):
				reserved.append(cell)
				source.command(troops[i], RtsOrder.new(RtsOrder.Kind.MOVE, court.map_index, region.cell_center(cell)))


func _depart_city() -> void:
	for link: Dictionary in source.passages.links:
		if link.from == source.active_map and link.to == RtsMatch.CityConnections.FIELD:
			var accepted := false
			for i in selected_units.size():
				var unit := selected_units[i]
				var order := RtsOrder.new(RtsOrder.Kind.MOVE, link.to, link.exit + _formation(i, selected_units.size()))
				if source.command(unit, order, false):
					accepted = true
					if not is_instance_valid(departing):
						departing = unit
			if accepted:
				_announce("部队正前往地图边缘，抵达后返回大地图。")
			return


func _open_saves(saving: bool) -> void:
	if source.loading or source.finished or is_instance_valid(save_dialog):
		return
	var was_paused := source.paused
	if not was_paused:
		_toggle_pause()
	if is_instance_valid(_pause_overlay):
		_pause_overlay.hide()
	save_dialog = SaveDialog.new()
	save_dialog.saving = saving
	save_dialog.dismissed.connect(_return_from_saves.bind(was_paused))
	add_child(save_dialog)


func _return_from_saves(saved_name: String, was_paused: bool) -> void:
	save_dialog = null
	if not saved_name.is_empty() or not was_paused:
		if source.paused:
			_toggle_pause()
	elif is_instance_valid(_pause_overlay):
		_pause_overlay.show()
	if not saved_name.is_empty():
		_announce("已保存进度「%s」。" % saved_name)


func _show_pause_menu() -> void:
	sounds.stop_world()
	var menu := PauseMenu.new()
	_pause_overlay = menu
	add_child(menu)
	menu.configure(source, sounds, show_debug_controls)
	menu.reveal.toggled.connect(source.set_occlusion_reveal_enabled)
	menu.fast.toggled.connect(func(enabled: bool):
		source.speed = 2.0 if enabled else 1.0
		_speed_button.text = String.num(source.speed) + "×")
	menu.debug.toggled.connect(func(enabled: bool):
		show_debug_controls = enabled
		_state_key = ""
		_refresh_text())
	menu.save.pressed.connect(_open_saves.bind(true))
	menu.load_game.pressed.connect(_open_saves.bind(false))
	menu.resume.pressed.connect(_toggle_pause)
	menu.restart_requested.connect(_restart)
	menu.exit_requested.connect(func(): get_tree().change_scene_to_file("res://scenes/mvp/game_setup.tscn"))


func _restart() -> void:
	# A plain scene reload would discard the map and lobby options.
	var fresh := (load(scene_file_path) as PackedScene).instantiate() as Control
	fresh.saves.directory = saves.directory
	var game := fresh.get_node("Match") as SourceMatch
	var snapshot := preload("res://scripts/rts/save/match_state.gd").new()
	snapshot.prepare(game, snapshot.opening_settings(source))
	get_tree().change_scene_to_node(fresh)
