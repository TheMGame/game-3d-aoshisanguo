extends Control
## The rightmost occupied slot sits against the right edge of the play area.
const Art := preload("res://ui/rts/worker_art.gd")
const SLOT := 22.0

var buttons: Array[Button] = []
var unit_numbers: Dictionary[RtsUnit, int] = {}
var _normal: Array[Texture2D] = []
var _active: Array[Texture2D] = []
var _ui: Control


func configure(ui: Control) -> void:
	_ui = ui
	mouse_filter = MOUSE_FILTER_IGNORE
	for index in 10:
		var id := "group_%d" % index
		var button := Art.button(self, id, Vector2.ZERO, Vector2.ONE * SLOT,
				ui._group.bind(index, false), "%d 号编队　Alt + %d 定位" % [index, index])
		button.hide()
		buttons.append(button)
		_normal.append(button.icon)
		_active.append(Art.texture(id + "_active"))


func refresh() -> void:
	var area: Rect2 = _ui.play_rect()
	var tabs: Control = _ui._group_tabs[0].get_parent()
	if tabs.is_visible_in_tree():
		area.end.y = minf(area.end.y, tabs.get_global_rect().position.y)
	scale = _ui.worker_hud.scale
	position = area.end - Vector2(0, SLOT * scale.y)
	var count := 0
	unit_numbers.clear()
	for index in buttons.size():
		var button := buttons[index]
		var members: Array = _ui.groups.get(index, [])
		var available := 0
		var selected := 0
		for unit: RtsUnit in members:
			if not _ui._selectable(unit):
				continue
			available += 1
			if unit in _ui.selected_units:
				selected += 1
		button.visible = available > 0
		if not button.visible:
			continue
		count += 1
		button.position.x = -SLOT * count
		var current: bool = selected == available and selected == _ui.selected_units.size()
		button.icon = _active[index] if current else _normal[index]
		for unit: RtsUnit in members:
			if current or not unit_numbers.has(unit):
				unit_numbers[unit] = index
	visible = count > 0
