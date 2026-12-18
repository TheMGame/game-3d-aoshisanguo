extends AcceptDialog
## Search by original model name or normalized ID. The stage selector is a display fixture.

signal study_requested(model_id: String, stage: int, variant_seed: int)
const ACCESSORIES := {"spear_rack": "枪架", "archery_target": "箭靶"}
var profiles: Dictionary
var search := LineEdit.new()
var list := ItemList.new()
var details := RichTextLabel.new()
var stage := OptionButton.new()
var variant_seed := SpinBox.new()
var chosen := ""


func configure(catalog: Dictionary) -> void:
	profiles = catalog
	title = "原版模型图鉴"
	get_ok_button().text = "关闭"
	var body := VBoxContainer.new()
	add_child(body)
	search.placeholder_text = "输入模型名称或编号，例如 市场、MODEL-037"
	body.add_child(search)
	var columns := HSplitContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(columns)
	list.custom_minimum_size = Vector2(195, 230)
	columns.add_child(list)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.selection_enabled = true
	columns.add_child(details)
	var row := HBoxContainer.new()
	body.add_child(row)
	for caption in ["成品", "施工第一阶段", "施工第二阶段", "施工第三阶段"]:
		stage.add_item(caption)
	row.add_child(stage)
	variant_seed.min_value = 0
	variant_seed.max_value = 65535
	variant_seed.value = 1
	variant_seed.prefix = "变体种子"
	variant_seed.tooltip_text = "施工预览的固定输入。同一输入在三个阶段保留同一组部件。"
	row.add_child(variant_seed)
	var show_map := Button.new()
	show_map.text = "在地图上放置预览"
	row.add_child(show_map)
	show_map.pressed.connect(func():
		if not chosen.is_empty():
			hide()
			study_requested.emit(chosen, stage.selected - 1, int(variant_seed.value)))
	search.text_changed.connect(_filter)
	list.item_selected.connect(_select)
	_filter("")


func open_for(id: String) -> void:
	search.clear()
	_filter("")
	for i in list.item_count:
		if list.get_item_metadata(i) == id:
			list.select(i)
			list.ensure_current_is_visible()
			_select(i)
			break
	popup_centered_clamped(Vector2i(760, 480), 0.92)
	search.grab_focus()


func _filter(query: String) -> void:
	list.clear()
	for id: String in profiles:
		var caption := "%s  %s" % [id, profiles[id].label]
		if query.is_empty() or caption.containsn(query):
			var index := list.add_item(caption)
			list.set_item_metadata(index, id)
	for accessory: String in ACCESSORIES:
		var caption := "%s  ·  配件" % ACCESSORIES[accessory]
		if query.is_empty() or caption.containsn(query) or accessory.containsn(query):
			var index := list.add_item(caption)
			list.set_item_metadata(index, accessory)
	if list.item_count:
		list.select(0)
		_select(0)
	else:
		chosen = ""
		details.text = "没有匹配的模型"


func _select(index: int) -> void:
	chosen = list.get_item_metadata(index)
	if ACCESSORIES.has(chosen):
		details.text = "%s\n\n兵营成品已包含这一配件。可单独放到地图上查看。" % ACCESSORIES[chosen]
		stage.select(0)
		stage.disabled = true
		variant_seed.hide()
		return
	stage.disabled = false
	var p: Dictionary = profiles[chosen]
	var lines: Array[String] = ["%s    %s" % [p.label, chosen], "生命／耐久配置基数  %d" % int(p.hp)]
	var resources := {"wood":"木材","gold":"金钱","grain":"谷物","iron":"铁","food":"食物"}
	var costs: Array[String] = []
	for key: String in p.cost:
		costs.append("%s %d" % [resources[key], int(p.cost[key])])
	lines.append("模型费用项  " + ("无" if costs.is_empty() else "，".join(costs)))
	if p.geometry is Dictionary:
		var g: Dictionary = p.geometry
		lines.append("外框 %d × %d 格    参与格 %d    联合格 %d" % [g.width, g.height, g.marked_cells, g.joint_cells])
		lines.append("地图预览中青色为普通参与格，金色为联合格，灰色为空格。")
	else:
		lines.append("占地  未解码")
	var has_layout := p.slots is Array
	variant_seed.visible = has_layout
	for i in range(1,4):
		stage.set_item_disabled(i, not has_layout)
	if not has_layout:
		stage.select(0)
	if has_layout:
		var n: int = p.slots.filter(func(s): return s.kind != null).size()
		lines.append("施工模板  %d 个非空槽。可选相同种子对照三个阶段。" % n)
	if p.has("manual"):
		lines.append("手册记载（%s）  %s" % [p.manual.id, p.manual.effect])
	if p.has("sprite_reference_size"):
		var size_px: Array = p.sprite_reference_size
		var pose := "静立八方向中位数" if p.has("character_asset") else "普通建筑各层合成"
		lines.append("原版画面参考（%s）  %s × %s 像素，按主体亮色边界量测。" %
				[pose, String.num(size_px[0], 1), String.num(size_px[1], 1)])
	lines.append("原版三维高度和默认转角待核。")
	details.text = "\n\n".join(lines)
