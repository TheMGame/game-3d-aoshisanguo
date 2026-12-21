extends Control
## Dialogue group 3, slots 152–157, in the same order as the six joining voices.
const LINES := [
	"愿为明公效力。",
	"某愿以诚相投，助明主成王霸业。",
	"将军若不相弃，愿效犬马之劳。",
	"公乃当世之人杰。为公效力，诚某所愿也。",
	"吾今慕名而投，欲与明主共扶社稷。",
	"吾愿跟随将军，以遂英雄之志。",
]
const EDGE := Color("#ddc48a")
var game: RtsMatch
var speaker := ""
var line := ""
var _portrait: Texture2D
var _remaining := 0.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	position = Vector2(24, 59)
	size = Vector2(432, 94)
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	hide()
	set_process(false)


func show_general(unit: RtsUnit, index: int, duration: float) -> void:
	speaker = unit.data.label
	line = LINES[index]
	_portrait = load("res://ui/assets/inn/%s.png" % unit.data.model)
	_remaining = maxf(4.0, duration + 0.5)
	show()
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	if game.paused:
		return
	_remaining -= delta
	if _remaining <= 0 or game.finished:
		hide()
		set_process(false)


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	draw_rect(box, Color("#241a10dc"))
	draw_rect(box, EDGE, false, 1)
	draw_rect(box.grow(-4), Color("#a08050"), false, 1)
	for corner: Vector2 in [box.position, Vector2(size.x, 0), box.end, Vector2(0, size.y)]:
		var side := (box.get_center() - corner).sign()
		var end := corner + side * 9
		draw_polyline(PackedVector2Array([Vector2(end.x, corner.y), end, Vector2(corner.x, end.y)]), EDGE)
	draw_texture_rect(_portrait, Rect2(12, -9, 60, 94), false)
	var font := get_theme_default_font()
	draw_string(font, Vector2(86, 34), speaker, HORIZONTAL_ALIGNMENT_LEFT, 310, 16, Color("#ffdd79"))
	draw_line(Vector2(86, 44), Vector2(407, 44), Color("#ddc48a66"))
	draw_string(font, Vector2(86, 68), line, HORIZONTAL_ALIGNMENT_LEFT, 334, 14, Color("#fff1d0"))
