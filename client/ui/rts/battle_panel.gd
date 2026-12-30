extends PanelContainer
## Compact command palette above the bottom HUD. No window or pause is needed.
const Art := preload("res://ui/rts/command_emblems.gd")
const Book := preload("res://ui/rts/skill_book.gd")
const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const Cast := preload("res://scripts/rts/combat/skill_cast.gd")
const STANCES := ["进攻", "防守", "手动", "休息"]
const SYMBOLS := ["attack", "guard", "manual", "rest"]
const HINTS := ["主动追击视野内的敌军", "守住当前位置，追击超过视野半径后返回", "仅执行手动指令", "停止移动和自动攻击，收到新指令转为手动"]
const GOLD := Color("#efd08c")
const IVORY := Color("#fff0d2")
const DIPLOMACY_ICONS := {
	"truce": ["peace_flag", "jade"], "alliance": ["treaty", "jade"], "war": ["break_pact", "red"],
	"gift": ["give_gold", "bronze"], "tribute": ["ask_gold", "bronze"],
	"aid": ["rescue", "indigo"], "annex": ["unify", "red"]}
var ui: Control
var game: RtsMatch
var hero: RtsUnit
var page := ""
var rows := VBoxContainer.new()
var summary: Label
var hint: Label
var cards := {}
var _last_level := 0
var _last_month := -1
var _last_week := -1
var _last_envoy := -1
var _sync_gift: Callable
var _partner := 1
var _confirm_annex := false


func setup(controller: Control) -> void:
	ui = controller
	game = ui.source
	name = "BattlePanel"
	add_theme_stylebox_override("panel", _surface("#221a15f8", "#c19556", 12))
	rows.add_theme_constant_override("separation", 7)
	add_child(rows)
	hide()


func _surface(bg: String, edge: String, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(bg)
	style.border_color = Color(edge)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(margin)
	return style


func _label(value: String, color := IVORY, font_size := 14) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _button(parent: Control, text: String, action: Callable, width: int, texture: Texture2D = null) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = texture
	b.expand_icon = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 37)
	b.add_theme_constant_override("icon_max_width", 30)
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", IVORY)
	b.add_theme_color_override("font_hover_color", GOLD)
	b.add_theme_color_override("font_disabled_color", Color("#ac9780"))
	b.add_theme_stylebox_override("normal", _surface("#392c20", "#705130", 4))
	b.add_theme_stylebox_override("hover", _surface("#594029", "#ebc372", 4))
	b.add_theme_stylebox_override("pressed", _surface("#241a11", "#d4a34d", 4))
	b.add_theme_stylebox_override("disabled", _surface("#2a211a", "#45392f", 4))
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _open(title: String, mode: String) -> void:
	ui._set_mode("")
	_sync_gift = Callable()
	page = mode
	add_theme_stylebox_override("panel", Book.paper() if mode == "skills" else _surface("#221a15f8", "#c19556", 12))
	queue_redraw()
	cards.clear()
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	var header := HBoxContainer.new()
	rows.add_child(header)
	var heading := _label(title, GOLD, 18)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var close := _button(header, "关闭", hide, 54)
	summary = _label("", IVORY)
	rows.add_child(summary)
	if mode == "skills":
		heading.add_theme_font_override("font", Book.Look.heading_font())
		heading.add_theme_font_size_override("font_size", 22)
		heading.add_theme_color_override("font_color", Book.RED)
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var spacer := Control.new()
		spacer.custom_minimum_size.x = close.custom_minimum_size.x
		header.add_child(spacer)
		header.move_child(spacer, 0)
		summary.add_theme_color_override("font_color", Book.INK)
		summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		Book.seal(close)
	show()
	move_to_front()
	reset_size()


func _draw() -> void:
	if page == "skills":
		Book.draw(self)


func _process(_delta: float) -> void:
	if not visible:
		return
	if game.paused or game.finished:
		hide()
		return
	if page == "skills":
		if not is_instance_valid(hero) or not hero.alive or hero not in ui.selected_units or hero.map_index != game.active_map:
			hide()
			return
		if hero.combat_level != _last_level:
			open_skills(hero)
		_sync_skills()
	elif page == "treaties" and (game.diplomacy.week(game) != _last_week or game.diplomacy.revision != _last_envoy):
		open_treaties()
	elif page == "treaties" and _sync_gift.is_valid():
		_sync_gift.call()
	var area: Rect2 = ui.play_rect()
	var zoom := minf(1.0, minf((area.size.x - 24) / size.x, (area.size.y - 24) / size.y))
	scale = Vector2.ONE * maxf(0.5, zoom)
	position = (area.end - size * scale - Vector2(16, 12)).max(area.position + Vector2(8, 8)).round()


func open_stances() -> void:
	_open("作战姿态", "stance")
	summary.text = "对选中的武将和军士下令"
	for i in STANCES.size():
		var row := HBoxContainer.new()
		rows.add_child(row)
		_button(row, STANCES[i], choose_stance.bind(i), 98, Art.texture(SYMBOLS[i]))
		row.add_child(_label("  " + HINTS[i], GOLD, 13))


func choose_stance(value: int) -> void:
	if game.paused or game.finished or value not in RtsUnit.Stance.values():
		return
	var accepted := false
	for unit: RtsUnit in ui.selected_units:
		if unit.side == 0 and unit.alive and not unit.in_training and unit.has_stances():
			unit.set_stance(value)
			accepted = accepted or unit.stance == value
	ui._state_key = ""
	game.notice.emit("作战姿态已切换为" + STANCES[value] if accepted else "所选部队当前无法切换作战姿态。")
	hide()


static func tone(info: Dictionary) -> String:
	if info.passive:
		return "bronze"
	return "red" if info.target == "enemy" or info.id in [5, 23, 27, 30, 42] else "jade"


func open_skills(unit: RtsUnit) -> void:
	hero = unit
	_last_level = hero.combat_level
	_open("%s　武将技" % unit.data.label, "skills")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 3)
	rows.add_child(grid)
	for id in unit.unlocked_skills:
		var info := Rules.describe(id)
		var row := HBoxContainer.new()
		grid.add_child(row)
		var cast := _button(row, "", _select_skill.bind(id), 161, Art.texture(Art.SKILL_ICON.get(id, "scroll"), tone(info)))
		Book.entry(cast)
		var upgrade := _button(row, "升", _upgrade.bind(id), 28)
		Book.seal(upgrade)
		upgrade.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cast.set_meta("skill", id)
		cards[id] = [cast, upgrade]
	hint = _label("点选招式施放，按「升」耗一点强化。右键取消。", Book.INK, 13)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.custom_minimum_size.x = 408
	rows.add_child(hint)
	_sync_skills()
	reset_size()


static func _describe(info: Dictionary) -> String:
	if not info.supported:
		return "效果尚未核实，无法施放或加点。"
	var area: String = "自身周围" if info.self_centered else {"enemy":"敌军", "ally":"友军", "own":"己方部队", "ground":"地面", "passive":"自身与部属"}[info.target]
	if info.id == 24:
		area += "，目标周围 %d × %d 格" % [1 + 2 * info.radius, 1 + 2 * info.radius]
	elif info.radius > 0.5 and info.id not in [6, 18, 19, 42]:
		area += "，半径 %s 格" % info.radius
	if info.has("field_steps"):
		area += "，区域持续 %d 步" % info.field_steps
	if info.passive:
		area += "，距主将横纵合计不超过 20 格"
	elif info.duration > 0:
		area += ("，中毒 %d 步" if info.id == 27 else "，持续 %d 步") % info.duration
	elif info.id in Rules.SUMMONS:
		area += "，约 %d 步" % RtsMatch.Summons.duration(info.id, info.rank)
	var power := str(info.amount)
	var details := PackedStringArray()
	if info.attack_pct:
		details.append("攻击 %+d%%" % info.attack_pct)
	if info.defense:
		details.append("盾甲 %+d" % info.defense)
	if info.speed:
		details.append("移速 %+d" % info.speed)
	match info.id:
		1: details.append("恢复体力 " + power)
		3: details.append("恢复生命 " + power)
		4: details.append("从遗体召来一名临时战士")
		5: details.append("每8步灼烧敌我双方，基础伤害 " + power)
		6: details.append("敌军踩中基础伤害30至39，友军踩中也消耗次数")
		7: details.append("造成 " + power + " 点伤害，恢复四分之一")
		8: details.append("损失体力 " + power)
		9: details.append("探索地形，无法持续侦察")
		13: details.append("复制 %d 名可作战的化身" % RtsMatch.Summons.count(13, info.rank))
		14: details.append("令目标攻击同阵营部队")
		17: details.append("令目标不分敌我攻击附近单位")
		18: details.append("气箭最多连击四次，每次伤害 " + power)
		19: details.append("沿直线连续斩击，每次伤害 " + power)
		20: details.append("士气 +" + power)
		21: details.append("攻击翻倍，与突斩不叠加")
		23: details.append("每10步雷击敌我双方，基础伤害 " + power)
		24: details.append("将所选部队及附近己方将士召到施法者身边")
		25: details.append("环形屏障阻挡通行")
		27: details.append("敌我均可中毒，每26步损失4生命，保留1点")
		30: details.append("每15步伤及敌我双方，基础伤害 " + power)
		31: details.append("令敌军优先追击施法者")
		26, 40: details.append("停止移动、攻击和施法")
		28: details.append("每 26 步损失 3 体力")
		34: details.append("士气 -" + power)
		35: details.append("生成 %d 名兵偶迷惑敌军，不能攻击" % RtsMatch.Summons.count(35, info.rank))
		36: details.append("令骑乘的敌将或军士下马")
		37: details.append("隐蔽并原地待命，点停止解除")
		38: details.append("抵挡 " + power + " 点伤害，用尽后消失")
		39: details.append("原地攻击射程内敌军，点停止解除")
		41: details.append("生命 -" + power + "，最低保留 1 点")
		42: details.append("落石分裂，伤及敌我双方，基础伤害 " + power)
		45: details.append("仅骑乘时生效")
		46: details.append("仅弓弩兵生效")
		47, 49, 50: details.append("每 %d 步恢复 1 点%s" % [info.interval, {47:"士气",49:"体力",50:"生命"}[info.id]])
		51: details.append(power + "% 概率攻击翻倍")
		52: details.append("延长攻击和施法的动作间隔")
	return area + "\n" + "，".join(details)


func _sync_skills() -> void:
	var points := hero.magic.points(hero.combat_level)
	var delay := "　动作恢复 %.1f 秒" % hero.cooldown if hero.cooldown > 0.0 else ""
	if not hero.magic.pending.is_empty():
		delay = "　" + hero.intent
	summary.text = "法力 %d/%d　技能点 %d　施法距离 %d 格%s" % [hero.magic.mana, hero.mana_limit(), points,
			Rules.cast_range(hero.combat_level), delay]
	for id in cards:
		var cast: Button = cards[id][0]
		var upgrade: Button = cards[id][1]
		var rank: int = hero.magic.ranks.get(id, 0)
		var info := Rules.describe(id, rank)
		var note := "法 %d" % Rules.mana_cost(id, rank, hero.data)
		if info.passive:
			note = "被动"
		if not info.supported:
			note = "未开放"
		cast.text = "%s %d级　%s" % [RtsUnit.Skills.label(id), rank + 1, note]
		var reason := Cast.blocked(game, hero, id)
		cast.disabled = not reason.is_empty()
		cast.tooltip_text = _describe(info)
		if info.supported and not reason.is_empty():
			cast.tooltip_text += "\n" + reason
		upgrade.disabled = not info.supported or points == 0 or rank >= Rules.MAX_RANK
		upgrade.text = "满" if rank >= Rules.MAX_RANK else "升"
		if rank >= Rules.MAX_RANK:
			upgrade.tooltip_text = "已满级"
		elif not info.supported:
			upgrade.tooltip_text = "尚未开放"
		else:
			var cost := "" if info.passive else "　法力 %d" % Rules.mana_cost(id, rank + 1, hero.data)
			upgrade.tooltip_text = "%s %d级%s\n%s" % [RtsUnit.Skills.label(id), rank + 2, cost, _describe(Rules.describe(id, rank + 1))]
			if points == 0:
				upgrade.tooltip_text += "\n技能点不足"


func _upgrade(id: int) -> void:
	if not game.paused and not game.finished and is_instance_valid(hero) and hero.side == 0 and hero.magic.improve(hero, id):
		_sync_skills()
		ui.worker_hud.opening.combat_card.queue_redraw()


func _select_skill(id: int) -> void:
	if not Cast.blocked(game, hero, id).is_empty():
		return
	hide()
	if Rules.describe(id).get("self_centered", false):
		var why := Cast.request(game, hero, id, hero)
		if not why.is_empty():
			game.notice.emit(why)
		return
	ui.begin_skill(hero, id)


func open_treaties() -> void:
	_confirm_annex = false
	for side: int in game.diplomacy.offers:
		if game.diplomacy.offers[side].month == game.diplomacy.month(game):
			_partner = side
			break
	_relations(_partner)


func _relations(side: int, confirming := false) -> void:
	_open("外交　势力往来", "treaties")
	var dip := game.diplomacy
	_last_month = dip.month(game)
	_last_week = dip.week(game)
	_last_envoy = dip.revision
	_partner = side
	_confirm_annex = confirming
	var change: bool = game.config.skirmish.diplomacy
	summary.text = "%d月第%d周　国库 %d 金　军力 %d　%s" % [_last_month + 1, _last_week % 4 + 1, game.treasury, dip.strength(game, 0),
			("本周已出使" if dip.sent(game, 0) else "本周可出使一次") if change else "外交固定"]
	var row: HBoxContainer
	for i in range(1, game.config.skirmish.ai + 1):
		if (i - 1) % 4 == 0:
			row = HBoxContainer.new()
			rows.add_child(row)
		var live := dip.active(game, i)
		var status: String = dip.NAMES[dip.relation(0, i)] if live else "失城"
		var text := "%s %s" % [dip.name_for(game, i), status]
		if dip.offers.has(i) and dip.offers[i].month == _last_month:
			text += " 来使"
		var tab := _button(row, text, _relations.bind(i), 117)
		if i == side:
			tab.add_theme_stylebox_override("normal", _surface("#694528", "#d4a34d", 4))
	var partner := dip.name_for(game, side)
	var info := "%s　军力 %d　友好度 %d" % [partner, dip.strength(game, side), dip.friendship(0, side)]
	for i in range(1, game.config.skirmish.ai + 1):
		if i != side and dip.active(game, i) and not game.hostile(side, i):
			info += "　%s%s" % [dip.name_for(game, i), dip.NAMES[dip.relation(side, i)]]
	rows.add_child(_label(info, GOLD))
	if not change:
		return
	var incoming: Dictionary = dip.offers.get(side, {})
	if not incoming.is_empty() and incoming.month == _last_month:
		row = HBoxContainer.new()
		rows.add_child(row)
		var desc: String = {"annex": "要求我方归附，同意即战败", "tribute": "要求我方支付%d金" % incoming.amount,
				"aid": "请求我方移交最多三名步兵", "alliance": "提议结盟", "truce": "提议中立"}[incoming.action]
		if incoming.action in ["truce", "alliance"] and incoming.amount > 0:
			desc += "，另赠我方%d金" % incoming.amount
		row.add_child(_label("%s使者%s" % [partner, desc], Color("#ffcd84")))
		_button(row, "确认归附" if confirming else "同意", _answer.bind(side, true), 74)
		_button(row, "拒绝", _answer.bind(side, false), 58)
	row = HBoxContainer.new()
	rows.add_child(row)
	var status := dip.relation(0, side)
	if status == "enemy":
		_offer(row, side, "truce")
	if status != "ally":
		_offer(row, side, "alliance")
	if status != "enemy":
		_offer(row, side, "war", "解盟宣战" if status == "ally" else "宣战")
	if status == "ally":
		_offer(row, side, "aid")
		_offer(row, side, "annex")
	if dip.can_share_victory(game):
		_button(row, "会盟共胜", dip.share_victory.bind(game), 94)
	if status == "ally":
		_aid_controls(side)
	if dip.active(game, side) and game.config.skirmish.ai > 1:
		_intrigue_controls(side)
	var money := HBoxContainer.new()
	rows.add_child(money)
	# 596A7F..596ACB creates a 0..1900 slider at 400. Both its
	# displayed value and the amount in the outgoing offer add 100.
	var amount := SpinBox.new()
	amount.min_value = 100
	amount.max_value = dip.GIFT_LIMIT
	amount.value = 500
	amount.custom_minimum_size.x = 92
	money.add_child(amount)
	var give := _button(money, "进贡", _negotiate.bind(side, "gift", amount), 78, _pact_icon("gift"))
	give.tooltip_text = "进贡100至2000金。余额不足时按现有国库支付。"
	var preview := _label("", GOLD, 13)
	money.add_child(preview)
	var demand := SpinBox.new()
	demand.min_value = 1
	demand.max_value = maxi(1, dip.Transfer.gold(game, side))
	demand.value = 100
	demand.custom_minimum_size.x = 92
	money.add_child(demand)
	var ask := _button(money, "索贡", _negotiate.bind(side, "tribute", demand), 78, _pact_icon("tribute"))
	ask.tooltip_text = "要求对方支付贡金，须有两倍军力。"
	var travelling := _label("", GOLD, 13)
	rows.add_child(travelling)
	_sync_gift = func() -> void:
		var paid := mini(game.treasury, int(amount.value))
		preview.text = "实付%d金 · 友好度%d" % [paid, dip.gift_preview(game, 0, side, paid)]
		var blocked := not dip.blocked(game, side).is_empty()
		give.disabled = blocked or paid <= 0
		var purse := dip.Transfer.gold(game, side)
		demand.max_value = maxi(1, purse)
		ask.disabled = blocked or purse <= 0
		var messages := PackedStringArray()
		var step := roundi(game.elapsed / game.STEP_SECONDS)
		for mission: Dictionary in dip.envoys:
			if mission.sender != 0:
				continue
			var act: String = dip.ACTIONS.get(mission.action, "离间")
			if mission.action == "gift":
				act += "%d金" % mission.amount
			elif mission.action == "intrigue":
				act += "与" + dip.name_for(game, mission.other) + "的关系"
			var remaining := ceili((dip.arrival(mission) - step) * game.STEP_SECONDS)
			messages.append("使者在途　%s · %s　约%d秒后抵达" % [dip.name_for(game, mission.target), act, remaining])
		travelling.visible = not messages.is_empty()
		travelling.text = "\n".join(messages)
	amount.value_changed.connect(_sync_gift.unbind(1))
	_sync_gift.call()
	rows.add_child(_label("电脑结盟需友好度%d，结盟免费。出使被拒也计次数，答复来使不计。" % dip.ALLIANCE_MIN, IVORY, 13))
	hint = _label(dip.message if not dip.message.is_empty() else "中立停止交战。同盟可求援，存续各方相互结盟可共同获胜。", GOLD, 13)
	rows.add_child(hint)
	reset_size()


func _intrigue_controls(side: int) -> void:
	var dip := game.diplomacy
	var choices := OptionButton.new()
	for other in range(1, game.config.skirmish.ai + 1):
		if other != side and dip.active(game, other):
			choices.add_item("%s · 友好度%d" % [dip.name_for(game, other), dip.friendship(side, other)], other)
	if choices.item_count == 0:
		choices.free()
		return
	var row := HBoxContainer.new()
	rows.add_child(row)
	row.add_child(_label("%s与" % dip.name_for(game, side)))
	row.add_child(choices)
	var button := _button(row, "离间", _intrigue.bind(side, choices), 68)
	button.disabled = not dip.blocked(game, side).is_empty()
	button.tooltip_text = "消耗本周出使机会，成功时双方友好度降低%d。降至%d或以下，电脑会在次日解盟。" % [dip.INTRIGUE_LOSS, dip.WAR_MAX]


func _intrigue(side: int, choices: OptionButton) -> void:
	game.diplomacy.dispatch(game, 0, side, "intrigue", 0, choices.get_selected_id())
	_relations(side)


func _aid_controls(side: int) -> void:
	var row := HBoxContainer.new()
	rows.add_child(row)
	var groups := OptionButton.new()
	row.add_child(groups)
	for index in 10:
		var members := game.diplomacy.Transfer.available_group(game, ui.groups.get(index, []))
		if not members.is_empty():
			groups.add_item("%d号编队 · %d个单位" % [index, members.size()], index)
	if groups.item_count == 0:
		groups.hide()
		row.add_child(_label("用 Ctrl + 数字键保存军士或器械编队后可派出援军。", IVORY, 13))
		return
	var button := _button(row, "派出援军", _send_aid.bind(side, groups), 108, _pact_icon("aid"))
	button.disabled = not game.diplomacy.blocked(game, side).is_empty()
	button.tooltip_text = "将编队中可独立行军的步兵和器械永久移交给盟友。武将、民夫、天神车不随行。"
	row.add_child(_label("兵权归盟友，不占出使次数。", GOLD, 13))


func _send_aid(side: int, choices: OptionButton) -> void:
	if game.diplomacy.send_aid(game, side, ui.groups.get(choices.get_selected_id(), [])):
		ui._prune_selection()
	_relations(side)


func _pact_icon(action: String) -> Texture2D:
	var symbol: Array = DIPLOMACY_ICONS[action]
	return Art.texture(symbol[0], symbol[1])


func _offer(row: HBoxContainer, side: int, action: String, label := "") -> void:
	var dip := game.diplomacy
	var amount := dip.quote(game, 0, side, action)
	var text: String = dip.ACTIONS[action] if label.is_empty() else label
	if amount > 0:
		text += " · %d金" % amount
	var width := 136 if amount > 0 else (106 if text.length() > 2 else 88)
	var button := _button(row, text, _negotiate.bind(side, action, null, amount), width, _pact_icon(action))
	var why := dip.reason(game, 0, side, action, amount)
	button.disabled = not why.is_empty()
	button.tooltip_text = why if not why.is_empty() else {
			"aid": "请求盟友移交最多三名步兵，盟军须有至少三名可调步兵",
			"annex": "要求盟友归附，须有两倍军力", "war": "立即恢复交战",
			"truce": "双方停止交战，城市仍各自独立", "alliance": "友好度达到%d时电脑同意。所有存续势力互盟即共同获胜。" % dip.ALLIANCE_MIN}[action]


func _negotiate(side: int, action: String, input: SpinBox, amount := 0) -> void:
	if input != null:
		amount = int(input.value)
		if action == "gift":
			amount = mini(amount, game.treasury)
	game.diplomacy.dispatch(game, 0, side, action, amount)
	if not game.finished:
		_relations(side)


func _answer(side: int, accept: bool) -> void:
	if accept and not _confirm_annex and game.diplomacy.offers.get(side, {}).get("action") == "annex":
		_relations(side, true)
		return
	game.diplomacy.answer(game, side, accept)
	if not game.finished:
		_relations(side)
