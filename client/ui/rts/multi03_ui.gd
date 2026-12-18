extends "res://ui/rts/rts_game.gd"

const Catalog := preload("res://ui/rts/source_catalog.gd")
const Study := preload("res://scripts/rts/map/source_model_study.gd")
const ConstructionArt := preload("res://scripts/rts/map/source_construction_art.gd")
const SourceMatch := preload("res://scripts/rts/map/multi03_opening.gd")
@onready var source: SourceMatch = $Match
var catalog := Catalog.new()
var study: Node3D
var study_id := ""
var study_stage := -1
var study_seed := 1
var office_panel := preload("res://ui/rts/office_panel.gd").new()
var worker_hud := preload("res://ui/rts/worker_hud.gd").new()
var construction_panel := worker_hud.plans
var group_bar := preload("res://ui/rts/control_groups.gd").new()
var hand := preload("res://ui/rts/worker_cursor.gd").new()
var sounds := preload("res://ui/rts/match_audio.gd").new()
var editing_tax := false
var prop_id := ""
var departing: RtsUnit
var show_debug_controls := false
var selected_plot: Dictionary = {}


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
	add_child(group_bar)
	group_bar.configure(self)
	resized.connect(_position_report)
	_resources.hide()
	_report_left = 0.0
	_report.hide()
	add_child(hand)
	hand.controller = self
	work_order_accepted.connect(hand.confirm)
	add_child(sounds)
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
	if hovered != null and group_bar.is_ancestor_of(hovered):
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


func _office_selected() -> bool:
	return is_instance_valid(selected_building) and selected_building == source.home and selected_building.side == 0 and selected_building.is_complete() and not selected_building.destroyed


func _edit_tax() -> void:
	if not _office_selected():
		return
	office_panel.slider.value = source.tax_rate
	editing_tax = true
	_refresh_text()


func _finish_tax(apply: bool) -> void:
	if apply and editing_tax and _office_selected():
		source.commit_tax(int(office_panel.slider.value))
	editing_tax = false
	_refresh_text()


func _unhandled_input(event: InputEvent) -> void:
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
	if _has_workers() and source.active_map == 0 and not _build_menu and not source.paused and not source.finished:
		if event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed and not event.alt_pressed:
			if event.physical_keycode == KEY_Z:
				_open_build_menu()
				get_viewport().set_input_as_handled()
				return
			if event.physical_keycode == KEY_R:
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


func _set_mode(mode: String) -> void:
	if mode.is_empty() or mode == "rally":
		super._set_mode(mode)
	elif mode in source.BUILD_KINDS and _has_workers() and source.active_map == 0:
		var missing := source.ConstructionRules.requirement(source, mode)
		if not missing.is_empty():
			super._set_mode("")
			sounds.reject()
			_announce("%s尚未解锁。需要%s。" % [source.config.buildings[mode].label, missing])
			return
		sounds.click()
		_build_menu = true
		super._set_mode(mode)
		_announce("选择建造地点。")
	elif mode == "attack_move" and not _has_workers() and not source.skirmish.is_empty():
		super._set_mode(mode)
	elif mode in ["collect", "repair"] and _has_workers():
		sounds.click()
		super._set_mode(mode)
		if mode == "repair":
			_announce("选择要修理的建筑。")
		else:
			_report_left = 0.0
	else:
		_announce("请在%s选中民夫后操作。" % source.config.maps[0].label)


func _stop() -> void:
	super._stop()
	if not selected_units.is_empty():
		sounds.select_unit(selected_units[0], true)


func _return_cargo() -> void:
	for unit in selected_units:
		if unit.kind != "worker" or unit.cargo_material == 0:
			continue
		var trip := source.economy.return_order(unit)
		if trip != null:
			source.command(unit, trip)
		else:
			_announce("本城没有可交货的牌楼或仓库。")


func _switch(index: int) -> void:
	if source.can_view(index) and index != source.active_map:
		sounds.stop_world()
		if source.skirmish.is_empty() or selected_units.is_empty() or _has_workers():
			_choose([], false)
		_set_mode("")
	elif _build_menu:
		_close_build_menu()
	super._switch(index)


func _context(screen: Vector2, point: Vector3, index: int, queued: bool) -> void:
	if not selected_units.is_empty():
		var depot := _structure_at(screen, point, 0)
		if depot != null and depot.is_complete() and depot.kind in ["farm", "workshop"] and _has_workers() and not queued:
			super._context(screen, point, index, false)
			if not source.skirmish.is_empty() and selected_units.any(func(unit): return unit.assigned == depot):
				_choose([], false)
				selected_building = depot
				_refresh_text()
			return
		if _is_delivery_target(depot):
			var accepted := false
			for unit in selected_units:
				if source.command(unit, RtsOrder.new(RtsOrder.Kind.RETURN_MATERIAL, index, point, depot), queued):
					accepted = true
			if accepted:
				work_order_accepted.emit(screen)
			return
	elif selected_building == null or selected_building.kind != "arch" or selected_building.side != 0:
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


func _use_mode(screen: Vector2, queued: bool) -> void:
	if order_mode == "model_study":
		show_study_at(source.maps[source.active_map].world_to_cell(source.ground_point(screen)))
		order_mode = ""
	elif order_mode == "repair":
		var building := _structure_at(screen, source.ground_point(screen), 0)
		if building == null or (building.is_complete() and building.health >= building.data.hp):
			sounds.reject()
			_announce("请选择己方受损建筑或工地。")
			return
		var kind := RtsOrder.Kind.REPAIR if building.is_complete() else RtsOrder.Kind.BUILD
		for unit in selected_units:
			source.command(unit, RtsOrder.new(kind, building.map_index, building.position, building), queued)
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
	selected_plot = {}
	worker_hud.commander.hide()
	prop_id = ""
	if order_mode in ["collect", "repair"]:
		_set_mode("")
	super._choose(picked, additive)
	if not picked.is_empty():
		sounds.select_unit(picked[0])


func _click_select(screen: Vector2, additive: bool, double_click := false) -> void:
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
		var gate := source.city_gate(source.active_map)
		var camera := source.camera()
		if gate != null and region.is_explored(gate.global_position) and gate.hit_test(camera.project_ray_origin(screen), camera.project_ray_normal(screen)):
			prop_id = "MODEL-051"
			sounds.select_gate()
			return
		var point := source.ground_point(screen)
		if not region.is_explored(point):
			return
		var cell := region.world_to_cell(point)
		for row: Dictionary in region.layout.source_objects.objects:
			if cell == Vector2i(floori(row.at[0]), floori(row.at[1])):
				prop_id = row.model_id
				break


func _selected_profile() -> String:
	if selected_building != null:
		return selected_building.data.model_id
	if not selected_units.is_empty():
		return selected_units[0].data.model_id
	if is_instance_valid(selected_resource):
		return selected_resource.get_meta("model_id", "")
	return prop_id


func _refresh_text() -> void:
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
	if _build_menu and order_mode in source.BUILD_KINDS and not source.worker_can_build(order_mode):
		var lost := source.ConstructionRules.requirement(source, order_mode)
		_set_mode("")
		_announce("建造条件已变化。需要%s。" % lost)
	var workers_only := selected_units.all(func(u): return u.kind == "worker")
	var use_icons := workers_only and selected_building == null and selected_resource == null and prop_id.is_empty() and not show_debug_controls and not is_instance_valid(study)
	var classic := not source.skirmish.is_empty() and not show_debug_controls and not is_instance_valid(study)
	_show_worker_hud(classic or use_icons or (_build_menu and _has_workers()))
	group_bar.refresh()
	if worker_hud.visible:
		var farmers: Array[RtsUnit] = []
		if workers_only:
			farmers = selected_units
		worker_hud.refresh(source, farmers, _build_menu, order_mode)
		worker_hud.town_map.map_index = _city_minimap.map_index
	if not _office_selected():
		editing_tax = false
		office_panel.hide()
	if not source.skirmish.is_empty():
		worker_hud.commander.visible = use_icons and selected_units.is_empty() and selected_city < 0
		worker_hud.opening.sync(classic, not use_icons)
	var stock := source.stocks[0]
	_map_name.text = source.config.maps[source.active_map].label
	_map_name.tooltip_text = source.player_name
	_map_name.add_theme_color_override("font_color", source.team_color.lightened(0.35))
	_resource_values.residents.text = str(source.residents)
	_resource_values.workers.text = "%d/%d" % [source.worker_count(), source.population_limit()]
	_resource_values.gold.text = str(source.treasury)
	_resource_values.time.text = "%02d:%02d" % [int(source.elapsed) / 60, int(source.elapsed) % 60]
	for key: String in source.STORES:
		_resource_values[key].text = str(stock.count(key))
	_objective.text = "F1–F%d 切换城市和城外战场。%s可操作单位。" % [source.maps.size(), source.config.maps[0].label]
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
		var g: Dictionary = source.config.profiles[id].geometry
		_selection_title.text = b.data.label
		_selection.text = "耐久 %d　外框 %d × %d 格　参与 %d 格" % [b.health, g.width, g.height, g.marked_cells]
		_selection_icon.texture = _asset(_building_icon(b.kind))
		_selection_icon.show()
		if not b.is_complete():
			_selection.text = "施工 %d%%　占地 %d × %d 格\n右键工地可增派民夫" % [int(b.progress * 100), b.occupied.size.x, b.occupied.size.y]
			_selection_meter.value = b.progress
			_selection_meter.show()
		elif b.kind in source.TRAINING:
			_selection.text += "\n右键派民夫训练　队列 %d/8" % b.queue.size()
			if not b.queue.is_empty():
				_selection.text += "　剩余 %d 秒" % ceili(b.queue[0].remaining)
		elif b.kind in ["farm", "workshop"]:
			_selection.text += "\n右键派工　工位 %d/%d" % [b.reserved_jobs.size(), source.config.facility_capacity]
			if b.kind == "farm":
				_selection.text += "　新田需 40 木材"
		elif b.kind in ["house", "house_alt"]:
			_selection.text += "\n劳力上限 +%d" % source.config.house_capacity
		elif b.kind == "warehouse":
			_selection.text += "\n可交回采集物资"
		elif b.kind == "office":
			_selection.text += "\n民心 %d　税率 %d%%" % [source.morale, source.tax_rate]
		elif b.kind == "arch":
			_selection.text += "\n民夫队列 %d/10" % b.queue.size()
			if not b.queue.is_empty():
				_selection.text += "　进度 %d/250" % int(b.queue[0].progress) if b.queue[0].started else "　等待启动"
		commands_key = "%s/%d/%s/%s" % [b.kind, b.queue.size(), b.is_complete(), b.repeat_recruit]
		for worker: RtsUnit in b.reserved_jobs:
			commands_key += "/%d-%s-%s" % [worker.get_instance_id(), b.reserved_jobs[worker], worker.resting]
	elif selected_units.size() == 1:
		var u := selected_units[0]
		_selection_title.text = u.data.label
		_selection.text = "模型 %s　生命基数 %d" % [id, int(u.data.hp)]
		if u.kind == "general":
			_selection.text = "%s　%s" % [source.config.profiles[id].label, _selection.text]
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
		commands_key = "unit-" + u.intent
	elif selected_units.size() > 1:
		_selection_title.text = "已选 %d 人" % selected_units.size()
		commands_key = "units"
	elif is_instance_valid(selected_resource):
		_selection.text = "资源余量 %d/%d" % [selected_resource.remaining, selected_resource.capacity]
	elif id == "MODEL-051" and source.city_gate(source.active_map) != null:
		var gate := source.city_gate(source.active_map)
		_selection.text = "城门开启" if gate.is_open else "城门关闭"
		commands_key = _selection.text
	elif not id.is_empty():
		_selection.text = id
	office_panel.visible = _office_selected()
	if office_panel.visible:
		_dossier.hide()
		_recruits.hide()
		_farm_panel.hide()
		_selection_title.text = "州府"
		_selection_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		office_panel.refresh(selected_building, source.morale, source.public_order, source.tax_rate, editing_tax)
		commands_key += "/office/" + str(editing_tax)
	else:
		editing_tax = false
		_refresh_building_panels()
	if _farm_panel.visible and is_instance_valid(_farm_panel.selected):
		commands_key += "/slot/%d" % _farm_panel.selected.get_instance_id()
	var members := PackedStringArray()
	for member in selected_units:
		members.append("%d:%s" % [member.get_instance_id(), member.kind])
	var member_key := "/".join(members)
	if member_key != _portrait_key:
		_portrait_key = member_key
		_refresh_portraits()
	for member: RtsUnit in _portrait_meters:
		_portrait_meters[member].value = member.health / float(member.data.hp)
	_portrait_scroll.visible = selected_units.size() > 1
	_refresh_city_tabs()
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
	return "buildings/" + str(BUILDING_ICONS.get(kind, kind))


func _command(caption: String, icon: String, callback: Callable, detail := "") -> Button:
	var button := super._command(caption, icon, callback, detail)
	button.custom_minimum_size = Vector2(76, 33)
	return button


func _office_button(icon: String, tip: String, callback: Callable) -> void:
	var button := _hud_button(_command_row, "", tip, callback, icon, Vector2(48, 48))
	button.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	button.add_theme_constant_override("icon_max_width", 40)
	button.add_theme_stylebox_override("normal", _style(Color("#241611"), Color("#ba9156"), 3))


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
	if is_instance_valid(study):
		_command("移除预览", "hud/cancel", func(): study.free(); _state_key = "")
	if id == "MODEL-051":
		var gate := source.city_gate(source.active_map)
		if gate != null:
			_command("关闭城门" if gate.is_open else "打开城门", "orders/door",
				source.toggle_city_gate.bind(source.active_map))
	if selected_building != null:
		var b := selected_building
		if not b.is_complete():
			_command("取消施工", "hud/cancel", source.cancel_structure.bind(b), "退回未施工部分的资源")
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
						_command("制粮" if food else "酿酒", "hud/" + kind, source.economy.assign_job.bind(b, worker, kind),
								"3 谷物和 1 生肉制成 4 食物" if food else "1 谷物酿成 1 酒")
				if not job.is_empty():
					_command("复工" if worker.resting else "休工", "hud/hourglass", source.economy.toggle_rest.bind(b, worker))
				_command("撤出", "hud/cancel", worker.clear_orders)
			if worker_hud.visible and b.reserved_jobs.values().any(func(value): return value != ""):
				_command("全部休工", "", _rest_farm.bind(b, true))
				_command("全部复工", "", _rest_farm.bind(b, false))
		elif b.kind in source.TRAINING and not b.queue.is_empty():
			_command("撤销末项", "hud/cancel", source.cancel_job.bind(b))
		elif b.kind == "market":
			for kind: String in ["wood", "iron", "grain"]:
				_command("出售", "hud/" + kind, source.trade.bind(kind, b), "20 %s 换 10 金钱" % RESOURCE_NAMES[kind])
		if show_debug_controls:
			_command("查看占地", "hud/rally", func():
				study_id = b.data.model_id
				study_stage = -2
				show_study_at(source.maps[source.active_map].world_to_cell(b.position)))
		if _office_selected():
			_office_button("hud/tax", "调整赋税", _edit_tax)
			if show_debug_controls:
				_command("人口更新", "hud/worker", source.step_population, "执行一次人口更新")
		elif b.kind == "arch":
			_arch_actions(b)
			if not b.queue.is_empty() and (not worker_hud.visible or show_debug_controls):
				_command("撤销末项", "hud/cancel", source.cancel_job.bind(b))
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
			var leader := _general()
			if leader != null and selected_units.size() > 1:
				var linked := selected_units.all(func(member): return member == leader or member.commander == leader)
				_command("解散" if linked else "结队", "orders/door", _link_troops.bind(leader, not linked))
			if source.active_map == 0:
				_command("出城", "orders/door", _depart_city)
			elif source.active_map == 1:
				_command("返回本城", "orders/return", _return_home)
			return
		if source.active_map != RtsMatch.CityConnections.FIELD:
			_command("出城", "orders/door", _depart_city)
		_command("停止", "orders/stop", _stop)
		if _has_workers() and source.active_map == 0:
			_command("建造", "orders/build", _open_build_menu)
			_command("采集", "orders/collect", _set_mode.bind("collect"), "自动采集并交回")
			_command("交回", "orders/return", _return_cargo, "交回最近的仓库或牌楼")
		if show_debug_controls and selected_units.size() == 1 and selected_units[0].intent == "采集步进":
			_command("采集一步", "hud/gather_1", source.step_harvest.bind(selected_units[0]))
			_command("采集一份", "hud/gather_6", source.step_harvest.bind(selected_units[0], true))


func _general() -> RtsUnit:
	for member in selected_units:
		if member.kind == "general":
			return member
	return null


func _link_troops(leader: RtsUnit, attached: bool) -> void:
	for member in selected_units:
		if member.kind not in ["worker", "general"]:
			member.commander = leader if attached else null
	_state_key = ""


func _return_home() -> void:
	for i in selected_units.size():
		var at := source.home.position + Vector3(-9, 0, 6) + _formation(i, selected_units.size())
		source.command(selected_units[i], RtsOrder.new(RtsOrder.Kind.MOVE, 0, at))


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
				_announce("部队正前往城门，抵达后转到城外。")
			return


func _show_pause_menu() -> void:
	sounds.stop_world()
	_pause_overlay = ColorRect.new()
	_pause_overlay.color = Color(0.04, 0.06, 0.04, 0.66)
	add_child(_pause_overlay)
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_pause_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _panel(center)
	var body := VBoxContainer.new()
	panel.add_child(body)
	_label(body, source.player_name + "  ·  " + source.config.maps[source.active_map].label, 24, source.team_color)
	if not source.skirmish.is_empty():
		var rules := source.skirmish
		var levels := preload("res://ui/rts/skirmish_lobby.gd").LEVELS
		_label(body, "%s　%d 城　%d 名对手　难度%s" % [
			source.config.scenario_name, rules.cities, rules.ai, levels[rules.difficulty]], 15, INK)
		_label(body, "科技%s　外交%s　%s灾祸　%s黑雾" % [levels[rules.tech], "可变" if rules.diplomacy else "固定",
				"有" if rules.disasters else "无", "有" if rules.fog else "无"], 14, MUTED)
	var reveal := CheckButton.new()
	reveal.text = "显示被建筑遮挡的人物"
	reveal.button_pressed = source.occlusion_reveal_enabled
	reveal.toggled.connect(source.set_occlusion_reveal_enabled)
	body.add_child(reveal)
	var fast := CheckButton.new()
	fast.text = "双倍速度"
	fast.button_pressed = source.speed == 2.0
	fast.toggled.connect(func(enabled: bool):
		source.speed = 2.0 if enabled else 1.0
		_speed_button.text = String.num(source.speed) + "×")
	body.add_child(fast)
	sounds.add_volume_control(body)
	var debug_btn := CheckButton.new()
	debug_btn.text = "显示研究调试按钮"
	debug_btn.button_pressed = show_debug_controls
	debug_btn.toggled.connect(func(v: bool):
		show_debug_controls = v
		_state_key = ""
		_refresh_text())
	body.add_child(debug_btn)
	_button(body, "继续", _toggle_pause)
	_button(body, "返回主菜单", func(): get_tree().change_scene_to_file("res://scenes/mvp/game_setup.tscn"))
