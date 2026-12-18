extends Control

const ART := preload("res://ui/assets/portraits/farm_jobs.png")
const INK := Color("#482518")
var workers: Array[RtsUnit] = []
var selected: RtsUnit
var farm: RtsStructure
var cycle := 30.0


func _ready() -> void:
	custom_minimum_size = Vector2(240, 106)
	size_flags_vertical = SIZE_EXPAND_FILL
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	tooltip_text = "头像下方为等级和负重上限。点击头像选人，新田或猪圈需 40 木材。"


func refresh(item: RtsStructure, seconds: float) -> void:
	farm = item
	cycle = seconds
	workers.assign(item.reserved_jobs.keys())
	if selected not in workers:
		selected = null if workers.is_empty() else workers[0]
	queue_redraw()


func _slot(i: int) -> Rect2:
	var pitch := minf(86.0, (size.x - 96.0) / 5.0)
	return Rect2(Vector2(95 + pitch * i, 3), Vector2(minf(64, pitch - 5), 103))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in workers.size():
			if _slot(i).has_point(event.position):
				selected = workers[i]
				queue_redraw()
				accept_event()
				return


func _picture(index: int, rect: Rect2) -> void:
	var half := ART.get_size() * 0.5
	var tile := Vector2(index % 2, index / 2) * half
	draw_rect(rect.grow(2), INK)
	draw_texture_rect_region(ART, rect, Rect2(tile, half).grow(-6))


func _draw() -> void:
	if not is_instance_valid(farm):
		return
	var font := get_theme_default_font()
	_picture(0, Rect2(2, 3, 82, 82))
	draw_string(font, Vector2(0, 103), "%d/%d" % [farm.health, farm.data.hp], HORIZONTAL_ALIGNMENT_CENTER, 86, 14, INK)
	if workers.is_empty():
		draw_string(font, Vector2(104, 43), "暂无民夫", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, INK)
		draw_string(font, Vector2(104, 68), "选中民夫，右键农场进驻", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)
	for i in workers.size():
		var unit := workers[i]
		if not is_instance_valid(unit) or not farm.reserved_jobs.has(unit):
			continue
		var slot := _slot(i)
		var rect := Rect2(slot.position, Vector2.ONE * slot.size.x)
		var job: String = farm.reserved_jobs[unit]
		var state := unit.farm_status()
		_picture(2 if state == "种田" else (3 if state == "养猪" else 1), rect)
		if selected == unit:
			draw_rect(rect.grow(2), Color("#fff0a7"), false, 2)
		var label := "%d %s" % [i + 1, state]
		draw_string(font, slot.position + Vector2(0, 81), label, HORIZONTAL_ALIGNMENT_CENTER, slot.size.x, 13, INK)
		draw_string(font, slot.position + Vector2(0, 98), "%d级 · %d" % [unit.labor_level, unit.carry_capacity()], HORIZONTAL_ALIGNMENT_CENTER, slot.size.x, 12, INK)
		var bar := Rect2(rect.position + Vector2(0, rect.size.y - 4), Vector2(rect.size.x, 4))
		draw_rect(bar, INK)
		var progress := unit.work_time / cycle if cycle > 0.0 else 0.0
		if cycle <= 0.0 and unit.plot_index >= 0:
			var plot := farm.plots[unit.plot_index]
			progress = preload("res://scripts/rts/economy/production_step.gd").maturity(plot)
			if plot.ready:
				progress = float(plot.remaining) / float(plot.capacity)
		bar.size.x *= clampf(progress, 0, 1)
		draw_rect(bar, Color("#f7c455") if job == "grain" else Color("#ff9468"))
