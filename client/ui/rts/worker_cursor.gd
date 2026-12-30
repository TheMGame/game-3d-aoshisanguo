extends Control
## Draw at the same logical hotspot and UI scale in menus and on the map.
const POINT := preload("res://ui/assets/worker/hand.png")
const REACH := preload("res://ui/assets/worker/take_open.png")
const GRIP := preload("res://ui/assets/worker/take_closed.png")
const SWORD := preload("res://ui/assets/worker/attack.png")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const SourceMatch := preload("res://scripts/rts/map/multi03_opening.gd")
# Sprite 800, group 5. The original cursor advances on drawing (4d40d0),
# independent of how many worker updates were admitted by the gameplay clock.
const DRAW_STEPS := 4 + 4
const Clock := preload("res://scripts/rts/map/worker_clock.gd")
const CYCLE := 0.192

var controller: Control
var menu_canvas: Control
var target: Node3D
var phase := 0.0
var _click_left := 0.0
var _click_point := Vector2.INF
var _arch: RtsStructure
var _delivering := false
var _mode := ""
var _attack_move := false
var _gate_action := -1
var _active := false
var _blank: ImageTexture
var _point := Vector2.ZERO
var _last_point := Vector2.INF
var _last_view := Transform3D.IDENTITY
var _last_size := 0.0
var _scan_time := 0.0


func _ready() -> void:
	hide()
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	get_window().mouse_exited.connect(_release)
	get_window().focus_exited.connect(_release)
	if DisplayServer.get_name() != "headless":
		_blank = ImageTexture.create_from_image(Image.create_empty(8, 8, false, Image.FORMAT_RGBA8))


func _exit_tree() -> void:
	_release()


func _release() -> void:
	if _active and _blank != null:
		Input.set_custom_mouse_cursor(null)
	_active = false
	target = null
	phase = 0.0
	_click_left = 0.0
	_attack_move = false
	_arch = null
	_last_point = Vector2.INF
	hide()


func _can_draw(point: Vector2) -> bool:
	if not get_window().has_focus():
		return false
	if menu_canvas != null:
		# Let text fields keep the platform I-beam.
		return get_viewport_rect().has_point(point) and Input.get_current_cursor_shape() == Input.CURSOR_ARROW
	var game := controller.match_game as RtsMatch
	return (not game.paused and not game.finished and controller.worker_hud.visible
			and controller.play_rect().has_point(point) and get_viewport().gui_get_hovered_control() == null)


func _process(delta: float) -> void:
	var point := get_viewport().get_mouse_position()
	if not _can_draw(point):
		if _active:
			_release()
		return
	if not _active:
		if _blank != null:
			Input.set_custom_mouse_cursor(_blank)
		_active = true
		show()
	if menu_canvas == null:
		scan(point, delta)
	elif point != _point:
		_point = point
		queue_redraw()


func invalidate_target() -> void:
	_last_point = Vector2.INF


func scan(point: Vector2, delta: float) -> void:
	var game := controller.source as SourceMatch
	var camera := game.camera()
	_scan_time -= delta
	var commanding: bool = not controller.selected_units.is_empty() and not controller._build_menu \
			and controller.order_mode in ["", "collect", "repair", "attack_move"]
	var arch: RtsStructure = controller.selected_building
	if (not is_instance_valid(arch) or (arch.kind != "arch" and not arch.data.has("trains")) or arch.side != 0 or arch.destroyed
			or not arch.is_complete() or arch.map_index != game.active_map or controller.order_mode not in ["", "rally"]):
		arch = null
	# A stationary pointer can gain or lose a delivery target as cargo changes.
	var delivering: bool = commanding and controller._has_delivery(game.active_map)
	if arch != _arch or delivering != _delivering or _mode != controller.order_mode:
		_arch = arch
		_delivering = delivering
		_mode = controller.order_mode
		invalidate_target()
	if not commanding and arch == null:
		target = null
		_attack_move = false
		invalidate_target()
	elif point != _last_point or camera.global_transform != _last_view or camera.size != _last_size or _scan_time <= 0.0:
		_last_point = point
		_last_view = camera.global_transform
		_last_size = camera.size
		_scan_time = 0.1
		_attack_move = false
		var next := _target_at(game, point, game.ground_point(point))
		if next == arch:
			next = null
		if (next is RtsStructure and arch == null and next.is_complete() and _mode != "repair"
				and next.kind in ["farm", "workshop"] and next.reserved_jobs.size() >= int(game.config.facility_capacity)):
			next = null
		if next != target:
			phase = 0.0
		target = next
	var native_clock: bool = "clock" in game and game.clock.profile != Clock.Profile.RECORDING
	update_hand(point, CYCLE / DRAW_STEPS if native_clock else delta)


func _target_at(game: SourceMatch, screen: Vector2, ground: Vector3) -> Node3D:
	if _arch != null:
		if not _arch.data.has("trains"):
			return controller._work_at(screen, ground, _arch)
		var school: RtsStructure = controller._structure_at(screen, ground, 0)
		return school if school != null and school.kind == "elite_barracks" and school.is_complete() else null
	if _mode == "collect":
		return controller._work_at(screen, ground)
	if _mode == "attack_move":
		_attack_move = controller._can_attack_at(game.active_map)
		return null
	var enemy: RtsUnit = controller._unit_at(screen, 1) if _mode.is_empty() else null
	if enemy != null and controller._can_attack_at(game.active_map, enemy):
		return enemy
	if game.active_map == RtsMatch.CityConnections.FIELD:
		if enemy == null:
			var link: Dictionary = controller._city_link_at(screen, ground)
			if not link.is_empty():
				return game.maps[game.active_map].city_markers.get(link.to)
		if controller._can_attack_at(game.active_map):
			var village: RtsStructure = controller._structure_at(screen, ground, 1)
			if village != null and village.kind == "village" and (RtsCombat.village_requires_attack(village) \
					or controller.selected_units.any(RtsCombat.can_take_village)):
				return village
	else:
		var gate: CityGate = controller._order_gate_at(screen, ground)
		if gate != null and gate.side >= 0 and enemy == null:
			var order: RtsOrder = controller._gate_cursor_order(gate, _mode == "repair")
			if order == null:
				return null
			_gate_action = order.kind
			return gate
		if _mode.is_empty() and enemy == null and controller._can_attack_at(game.active_map):
			var site: RtsStructure = controller._structure_at(screen, ground, 1)
			if site != null and (site.kind == "office" or (site.side > 0 and controller.selected_units.any(func(u): return u.kind in RtsUnit.ARTILLERY))):
				return site
		if _mode.is_empty() and enemy == null:
			var wall: Dictionary = controller._wall_at(screen)
			if not wall.is_empty():
				return wall.node
	if _mode == "repair":
		var site: RtsStructure = controller._structure_at(screen, ground, 0)
		return site if site != null and (not site.is_complete() or site.health < site.data.hp) else null
	if controller._has_workers():
		return controller._work_at(screen, ground)
	var hall: RtsStructure = controller._structure_at(screen, ground, 0)
	if hall == null or not hall.is_complete() or not hall.is_barracks():
		return null
	var allowed := RtsUnit.REGULARS if hall.kind == "elite_barracks" else RtsUnit.SOLDIERS
	return hall if controller.selected_units.any(func(u): return u.map_index == game.active_map and u.kind in allowed) else null


func confirm_pointer(point: Vector2) -> void:
	# Movement and attacks have no grasp animation. Re-evaluate immediately,
	# including clicks made before the next hover scan.
	_click_left = 0.0
	invalidate_target()
	scan(point, 0.0)


func confirm(point: Vector2) -> void:
	# Entering a building immediately selects it. Finish the click gesture
	# even when the new selection no longer has a worker cursor.
	_click_point = point
	_click_left = CYCLE
	_point = point
	_last_point = Vector2.INF
	phase = 0.0
	queue_redraw()


func update_hand(point: Vector2, delta: float) -> void:
	_point = point
	_click_left = maxf(0.0, _click_left - delta) if point.distance_to(_click_point) < 14.0 else 0.0
	phase = fposmod(phase + delta, CYCLE) if is_instance_valid(target) else 0.0
	queue_redraw()


func icon() -> Texture2D:
	if _attack_move:
		return SWORD
	if is_instance_valid(target) and target.has_meta("wall_walk"):
		return POINT
	if _click_left > 0.0:
		return GRIP if _click_left > CYCLE * 0.5 else REACH
	if is_instance_valid(target):
		if target is RtsUnit:
			return SWORD if target.visible and target.alive and target.side > 0 else POINT
		if target is CityGate and target.side > 0 and not target.broken:
			return SWORD
		if target is RtsStructure and target.side != 0 and target.kind != "village":
			if target.kind != "office" or not RtsCombat._court_is_ready(target):
				return SWORD
		if target is RtsStructure and target.kind == "village":
			if target.side == 0 or target.destroyed:
				return POINT
			if RtsCombat.village_requires_attack(target):
				return SWORD
		return REACH if phase < CYCLE * 0.5 else GRIP
	return POINT


func gate_caption() -> String:
	if not target is CityGate or target.side != 0:
		return ""
	if _gate_action == RtsOrder.Kind.GARRISON:
		return "驻守城门 %d/%d" % [target.garrison.size(), SourceMatch.GatePost.CAPACITY]
	return "修理城门" if _gate_action == RtsOrder.Kind.REPAIR else ""


func icon_rect(hand: Texture2D) -> Rect2:
	# The HD textures share the original pointer hotspot and logical extents.
	var extent := Vector2(30, 21) if hand == POINT else Vector2(25, 23)
	if hand == SWORD:
		extent = Vector2(24, 24)
	var canvas: Control = menu_canvas if menu_canvas != null else controller.worker_hud
	return Rect2(_point, extent * canvas.scale.x)


func _draw() -> void:
	var hand := icon()
	var caption := gate_caption()
	var anchor := _point
	if is_instance_valid(target) and target.has_meta("statue_key"):
		caption = "拾取佛头" if target.get_meta("is_head") else "修复佛像"
		if not target.get_meta("is_head") and controller.source.statues.completed.has(target.get_meta("statue_key")):
			caption = "已修复，剩余 %d 天" % controller.source.statues.days_left[target.get_meta("statue_key")]
	elif target is RtsStructure and target.kind == "office" and target.side != 0:
		caption = "攻打县衙" if hand == SWORD else "占领县衙 %d%%" % int(target.capture * 100.0 / controller.source.config.capture_seconds)
	elif target is WoodSource and _arch == null and _click_left == 0.0:
		caption = "树木" if target.resource_kind == "wood" else "铁矿"
	elif target is RtsUnit and hand == SWORD:
		caption = target.data.label
		# Keep the name just above the enemy's health bar, clear of the sword tip.
		anchor = controller.source.camera().unproject_position(target.mine_position() + Vector3.UP * 2.45 * target.display_scale)
	if not caption.is_empty():
		var factor: float = controller.worker_hud.scale.x
		var width := maxf(50, caption.length() * 12 + 14)
		var box := Rect2(anchor - Vector2(width * 0.5, 27) * factor, Vector2(width, 24) * factor)
		box.position.x = clampf(box.position.x, 0, size.x - box.size.x)
		if box.position.y < controller.play_rect().position.y:
			box.position.y = _point.y + 24 * factor
		draw_rect(box, Color("#71340e"))
		draw_rect(box.grow(-factor), Color("#c18829"))
		draw_rect(box.grow(-3 * factor), Color(0.12, 0.06, 0.02, 0.88))
		draw_string(get_theme_default_font(), box.position + Vector2.DOWN * 17 * factor, caption,
				HORIZONTAL_ALIGNMENT_CENTER, box.size.x, roundi(12 * factor), Color.YELLOW)
	draw_texture_rect(hand, icon_rect(hand), false)
