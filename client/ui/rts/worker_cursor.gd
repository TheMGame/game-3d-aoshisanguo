extends Control
## Draw at the logical pointer hotspot. The platform cursor stays active in menus.
const POINT := preload("res://ui/assets/worker/hand.png")
const REACH := preload("res://ui/assets/worker/take_open.png")
const GRIP := preload("res://ui/assets/worker/take_closed.png")
# Sprite 800, group 5. The original cursor advances on drawing (4d40d0),
# independent of how many worker updates were admitted by the gameplay clock.
const DRAW_STEPS := 4 + 4
const Clock := preload("res://scripts/rts/map/worker_clock.gd")
const CYCLE := 0.192

var controller: Control
var target: Node3D
var phase := 0.0
var _click_left := 0.0
var _click_point := Vector2.INF
var _arch: RtsStructure
var _delivering := false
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
	_arch = null
	_last_point = Vector2.INF
	hide()


func _process(delta: float) -> void:
	var game := controller.match_game as RtsMatch
	var point := get_viewport().get_mouse_position()
	if (game.paused or game.finished or not controller.worker_hud.visible
			or not controller.play_rect().has_point(point) or get_viewport().gui_get_hovered_control() != null
			or not get_window().has_focus()):
		if _active:
			_release()
		return
	if not _active:
		if _blank != null:
			Input.set_custom_mouse_cursor(_blank)
		_active = true
		show()
	scan(point, delta)


func scan(point: Vector2, delta: float) -> void:
	var game := controller.match_game as RtsMatch
	var camera := game.camera()
	_scan_time -= delta
	var gathering: bool = controller._has_workers() and not controller._build_menu and controller.order_mode in ["", "collect"]
	var arch: RtsStructure = controller.selected_building
	if (not is_instance_valid(arch) or arch.kind != "arch" or arch.side != 0 or arch.destroyed
			or not arch.is_complete() or arch.map_index != game.active_map or controller.order_mode not in ["", "rally"]):
		arch = null
	# A stationary pointer can gain or lose a delivery target as cargo changes.
	var delivering: bool = gathering and controller._has_delivery(game.active_map)
	if arch != _arch or delivering != _delivering:
		_arch = arch
		_delivering = delivering
		_last_point = Vector2.INF
	if not gathering and arch == null:
		target = null
		_last_point = Vector2.INF
	elif point != _last_point or camera.global_transform != _last_view or camera.size != _last_size or _scan_time <= 0.0:
		_last_point = point
		_last_view = camera.global_transform
		_last_size = camera.size
		_scan_time = 0.1
		var next: Node3D = controller._work_at(point, game.ground_point(point), arch)
		if next == arch:
			next = null
		if (next is RtsStructure and arch == null and next.kind in ["farm", "workshop"]
				and next.reserved_jobs.size() >= int(game.config.facility_capacity)):
			next = null
		if next != target:
			phase = 0.0
		target = next
	var native_clock: bool = "clock" in game and game.clock.profile != Clock.Profile.RECORDING
	update_hand(point, CYCLE / DRAW_STEPS if native_clock else delta)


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
	if _click_left > 0.0:
		return GRIP if _click_left > CYCLE * 0.5 else REACH
	if is_instance_valid(target):
		return REACH if phase < CYCLE * 0.5 else GRIP
	return POINT


func _draw() -> void:
	var factor: float = controller.worker_hud.scale.x
	var hand := icon()
	if target is WoodSource and _arch == null and _click_left == 0.0:
		var box := Rect2(_point - Vector2(25, 27) * factor, Vector2(50, 24) * factor)
		box.position.x = clampf(box.position.x, 0, size.x - box.size.x)
		if box.position.y < controller.play_rect().position.y:
			box.position.y = _point.y + 24 * factor
		draw_rect(box, Color("#71340e"))
		draw_rect(box.grow(-factor), Color("#c18829"))
		draw_rect(box.grow(-3 * factor), Color(0.12, 0.06, 0.02, 0.88))
		var caption := "树木" if target.resource_kind == "wood" else "铁矿"
		draw_string(get_theme_default_font(), box.position + Vector2.DOWN * 17 * factor, caption,
				HORIZONTAL_ALIGNMENT_CENTER, box.size.x, roundi(12 * factor), Color.YELLOW)
	draw_texture_rect(hand, Rect2(_point, hand.get_size() * factor), false)
