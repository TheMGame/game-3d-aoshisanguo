extends Control
## Native-sized quotes follow the pointer, including over unavailable commands.
const PAPER := preload("res://ui/assets/academy/tooltip_bg.png")
const SIDE := preload("res://ui/assets/academy/tooltip_side.png")
const EDGE := preload("res://ui/assets/academy/tooltip_edge.png")
const ICONS := {
	"wine": preload("res://ui/assets/temple/wine.png"),
	"meat": preload("res://ui/assets/temple/meat.png"),
	"gold": preload("res://ui/assets/academy/cost_gold.png"),
	"wood": preload("res://ui/assets/academy/cost_wood.png"),
	"iron": preload("res://ui/assets/academy/cost_iron.png"),
	"food": preload("res://ui/assets/academy/cost_food.png"),
}
const DELAY := 0.18
const COLOR := Color.YELLOW

var _target: Button
var _still := 0.0
var _mouse := Vector2.INF
var _caption := ""
var _cost := {}


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


func watch(button: Button, caption: String, cost := {}) -> void:
	button.tooltip_text = ""
	button.mouse_entered.connect(_enter.bind(button, caption, cost))
	button.gui_input.connect(_motion.bind(button))
	button.mouse_exited.connect(clear)
	button.button_down.connect(clear)


func _enter(button: Button, caption: String, cost: Dictionary) -> void:
	_target = button
	_caption = caption
	_cost = cost
	_mouse = button.position + button.size * 0.5
	_still = 0.0
	set_process(true)


func _motion(event: InputEvent, button: Button) -> void:
	if event is InputEventMouseMotion and button == _target:
		var point: Vector2 = (button.position + event.position).round()
		if _mouse != point:
			hide()
			_mouse = point
			_still = 0.0


func clear() -> void:
	hide()
	_target = null
	_still = 0.0
	set_process(false)


func _process(delta: float) -> void:
	if not is_instance_valid(_target) or not _target.is_visible_in_tree() or not _target.is_hovered():
		clear()
		return
	_still += delta
	if not visible and _still >= DELAY:
		_show_quote(_mouse)


func _show_quote(point: Vector2) -> void:
	var width := get_theme_default_font().get_string_size(_caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	size = Vector2(maxf(34, maxf(width, _cost.size() * 55)) + 16, 25 if _cost.is_empty() else 41)
	position = (point - Vector2(size.x * 0.5, size.y + 3)).round()
	show()
	queue_redraw()


func _text(value: String, at: Vector2, width: int, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(get_theme_default_font(), at + Vector2.ONE, value, align, width, 12, Color.BLACK)
	draw_string(get_theme_default_font(), at, value, align, width, 12, COLOR)


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	draw_texture_rect_region(PAPER, box, box, Color(1, 1, 1, 0.68))
	for x in [0, size.x - 4]:
		var span := Vector2(4, size.y)
		draw_texture_rect_region(SIDE, Rect2(Vector2(x, 0), span), Rect2(Vector2.ZERO, span))
	for y in [0, size.y - 4]:
		var span := Vector2(size.x - 8, 4)
		draw_texture_rect_region(EDGE, Rect2(Vector2(4, y), span), Rect2(Vector2.ZERO, span))
	var x := 9
	for id: String in _cost:
		draw_texture_rect(ICONS[id], Rect2(x, 8, 16, 16), false)
		_text(str(_cost[id]), Vector2(x + 20, 18), 32)
		x += 50
	_text(_caption, Vector2(0, size.y - 7), int(size.x), HORIZONTAL_ALIGNMENT_CENTER)
