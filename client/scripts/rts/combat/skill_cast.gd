extends RefCounted
## Shared execution path for the selection panel and skirmish AI.
const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const Sigil := preload("res://scripts/rts/combat/skill_sigil.gd")
const ControlEffects := preload("res://scripts/rts/combat/skill_control.gd")


static func fighter(unit: RtsUnit) -> bool:
	return unit.alive and (unit.kind == "general" or unit.kind in RtsUnit.SOLDIERS) \
			and not unit.in_training and not unit.indoors and unit.aboard == null and unit.garrison_gate == null


static func blocked(game: RtsMatch, caster: RtsUnit, id: int) -> String:
	if game.finished or game.paused or not game.config.has("skirmish"):
		return "当前不能施放"
	if not is_instance_valid(caster) or not fighter(caster) or caster.kind != "general" or caster not in game.units \
			or caster.summon_id >= 0 or id not in caster.unlocked_skills:
		return "武将不可用或未习得此技"
	var rank: int = caster.magic.ranks.get(id, 0)
	var info := Rules.describe(id, rank)
	if not info.supported:
		return "效果待核实，暂不可用"
	if info.passive:
		return "被动技能会自动生效"
	if caster.magic.locked() or caster.magic.controlled() or caster.magic.anchored() or not caster.magic.pending.is_empty():
		return "武将暂时无法行动"
	if caster.cooldown > 0.0:
		return "武将动作尚未结束"
	if caster.magic.mana < Rules.mana_cost(id, rank, caster.data):
		return "法力不足"
	return ""


static func eligible(game: RtsMatch, caster: RtsUnit, target: RtsUnit, info: Dictionary) -> bool:
	if not is_instance_valid(target) or caster.map_index != target.map_index:
		return false
	if info.id not in [18, 19] and not fighter(target) and not (info.id == 7 and target.kind == "worker" and target.on_ground()):
		return false
	if caster.side == 0 and target.side != 0 and not target.visible:
		return false
	if info.target == "enemy":
		if not game.can_target_unit(caster, target):
			return false
	elif info.target == "own":
		if caster.side != target.side:
			return false
	elif info.target != "ally" or game.diplomacy.relation(caster.side, target.side) != "ally":
		return false
	match info.id:
		7, 18, 19: return true
		13, 35: return RtsMatch.Summons.can_copy(game, caster, target)
		24: return caster.on_ground() and ControlEffects.movable(caster, target)
		37: return target.summon_id == -1 and target.on_ground() and not target.magic.effects.has(37) and target.magic.accepts(info)
		1: return target.stamina_points() < target.stamina_limit()
		3: return target.health < target.data.hp
		8: return target.stamina_points() > 0
		20: return target.combat_condition < 100
		34: return target.combat_condition > 0
		36: return target.mount != null and target.on_ground()
		41: return target.health > 1
	return info.duration != 0 and target.magic.accepts(info)


static func _apply(game: RtsMatch, target: RtsUnit, info: Dictionary, caster: RtsUnit) -> bool:
	match info.id:
		1: target.change_stamina(info.amount)
		3: target.health = Rules.healed_hp(maxi(1, floori(target.health)), target.data.hp, info.rank)
		14, 17, 26, 31, 37, 39:
			if not target.magic.grant(info):
				return false
			target.clear_orders()
			target.cancel_bow()
			target.magic.search_after = 0
			if info.id == 31:
				target.transient_target = caster
			if info.id == 37 and target.side != 0:
				target.visible = false
		8: target.change_stamina(-info.amount)
		20: target.combat_condition = mini(100, target.combat_condition + info.amount)
		21:
			if not target.magic.grant(info):
				return false
			target.set_mirrors(true)
		34: target.combat_condition = maxi(0, target.combat_condition - info.amount)
		41: target.health = maxf(1, target.health - info.amount)
		36:
			if not RtsMatch.Stable.release(game, target, true):
				return false
			target.clear_orders()
			target.cancel_bow()
		_: return target.magic.grant(info)
	return true


## 607B84 / 606E80. Player and computer orders share approach, contact
## and release. Unit indices are stable across death and in-place restores.
static func request(game: RtsMatch, caster: RtsUnit, id: int, target: RtsUnit = null,
		cell := Vector2i(-1, -1), side := 0) -> String:
	var reason := blocked(game, caster, id)
	if not reason.is_empty():
		return reason
	if caster.side != side:
		return "不能指挥该武将"
	var region := game.maps[caster.map_index]
	var info := Rules.describe(id, caster.magic.ranks.get(id, 0))
	if info.target == "ground":
		if not region.playable_cells.has_point(cell) or (id == 40 and cell == region.world_to_cell(caster.position)):
			return "请另选地格"
		target = null
	else:
		if info.self_centered:
			target = caster
		elif not eligible(game, caster, target, info) or target not in game.units:
			return "目标不符合条件，或状态栏已满"
		cell = region.world_to_cell(target.position)
	var lead := int(RtsUnit.CAST_FRAME.get(caster.data.get("model", ""), 0))
	var nearby := Rules.in_range(region.world_to_cell(caster.position), cell, caster.combat_level)
	if nearby and lead == 0:
		return ground(game, caster, id, cell, side) if target == null else execute(game, caster, id, target, side)
	caster.clear_orders()
	caster.guard_map = -1
	caster.returning_to_post = false
	caster.magic.pending = {"id": id, "map": caster.map_index, "target": game.units.find(target),
			"cell": cell, "left": -1, "blocked": 0}
	caster.intent = "准备" + RtsUnit.Skills.label(id)
	return ""


static func advance(game: RtsMatch, caster: RtsUnit, delta: float) -> void:
	var cast := caster.magic.pending
	var target: RtsUnit = game.units[cast.target] if cast.target >= 0 and cast.target < game.units.size() else null
	var info := Rules.describe(cast.id, caster.magic.ranks.get(cast.id, 0))
	if caster.map_index != cast.map or not fighter(caster) or (cast.target >= 0 and not info.self_centered \
			and not eligible(game, caster, target, info)):
		_cancel(game, caster, "目标已失效")
		return
	var region := game.maps[caster.map_index]
	if target != null:
		cast.cell = region.world_to_cell(target.position)
	var point := region.cell_center(cast.cell)
	if target != caster:
		caster.face(point)
	if not Rules.in_range(region.world_to_cell(caster.position), cast.cell, caster.combat_level):
		cast.left = -1
		caster.intent = "接近施法目标"
		var goal := region.nearest_open(point, caster.position)
		var before := caster.position
		if not caster.on_ground() or goal.x < 0 or caster.walk(region, goal, delta) == RtsUnit.Walk.BLOCKED:
			_cancel(game, caster, "无法接近施法目标")
			return
		cast.blocked = cast.blocked + 1 if caster.position.is_equal_approx(before) else 0
		if cast.blocked >= 90:
			_cancel(game, caster, "施法路径受阻")
		return
	if cast.left < 0:
		caster.reset_path()
		var model: String = caster.data.get("model", "")
		cast.left = int(RtsUnit.CAST_FRAME.get(model, 0))
		if model == "mystic" and game.has_method("_draw_sample"):
			cast.gesture = int(game.call("_draw_sample")) % 3
		caster.intent = "施放" + RtsUnit.Skills.label(cast.id)
	if cast.left > 0:
		if game.combat.action_step(caster):
			cast.left -= 1
		caster.cast_pose(cast.left, cast.get("gesture", 0))
		if cast.left > 0:
			return
	caster.magic.pending = {}
	var queued := caster.orders.duplicate()
	var reason := ground(game, caster, cast.id, cast.cell, caster.side) if cast.target < 0 \
			else execute(game, caster, cast.id, target, caster.side)
	if not reason.is_empty():
		_cancel(game, caster, reason)
	elif not queued.is_empty() and not caster.magic.anchored():
		caster.orders.assign(queued)


static func _cancel(game: RtsMatch, caster: RtsUnit, reason: String) -> void:
	caster.magic.pending.clear()
	caster.reset_task()
	if caster.side == 0:
		game.notice.emit(reason + "，未扣除法力。")


static func ground(game: RtsMatch, caster: RtsUnit, id: int, cell: Vector2i, side := 0) -> String:
	var reason := blocked(game, caster, id)
	if not reason.is_empty():
		return reason
	if Rules.describe(id).target != "ground" or caster.side != side:
		return "请点选有效的地格"
	var rank: int = caster.magic.ranks.get(id, 0)
	var fired := false
	if id == 40:
		fired = game.ice.launch(game, caster, cell, rank)
	elif id == 4:
		fired = game.summons.launch(game, caster, id, rank, cell)
		if not fired:
			return "请在射程内选择留有遗体且附近能落脚的地格"
	else:
		fired = game.fields.launch(game, caster, id, rank, cell)
	if not fired:
		return "请在施法范围内选择其他地格"
	caster.face(game.maps[caster.map_index].cell_center(cell))
	_finish(game, caster, id, rank, 0)
	return ""


static func execute(game: RtsMatch, caster: RtsUnit, id: int, target: RtsUnit, side := 0) -> String:
	var reason := blocked(game, caster, id)
	if not reason.is_empty():
		return reason
	if caster.side != side or not is_instance_valid(target) or target not in game.units:
		return "请点选有效的武将或军士"
	var rank: int = caster.magic.ranks.get(id, 0)
	var info := Rules.describe(id, rank)
	if info.target == "ground":
		return "请选择地面"
	if info.self_centered:
		target = caster
	elif not eligible(game, caster, target, info):
		if id == 36:
			return "请选择敌方骑乘的武将或军士"
		return "目标不符合条件，或状态栏已满"
	var map := game.maps[caster.map_index]
	var center := map.world_to_cell(target.position)
	if not Rules.in_range(map.world_to_cell(caster.position), center, caster.combat_level):
		return "超出施法距离"
	if id in [13, 18, 19, 24, 35]:
		var hits := 0
		if id == 24:
			hits = ControlEffects.recall(game, caster, target, info.radius)
			if hits == 0:
				return "附近没有可用的落脚位置"
		elif id in [13, 35]:
			if not game.summons.launch(game, caster, id, rank, center, target):
				return "目标无法复制，或附近没有空位"
		elif not game.fields.launch(game, caster, id, rank, center, target):
			return "请另选敌方目标"
		caster.face(map.cell_center(center))
		_finish(game, caster, id, rank, hits)
		return ""
	# Snapshot the eligible set before any forced dismount changes occupancy.
	if id == 9:
		if caster.side != 0 or not map.scouting:
			return "当前地图无需探索"
		map.reveal(caster.position, int(info.radius), true)
		var point := caster.position + Vector3.UP * 0.13
		game._animate_effect(caster.map_index, Sigil.new(id, false), point, point, Sigil.duration(id))
		_finish(game, caster, id, rank, 0)
		return ""
	var recipients: Array[RtsUnit] = []
	if not info.self_centered:
		recipients.append(target)
	if info.count > 1:
		for other in game.units:
			if other != target and eligible(game, caster, other, info) \
					and Rules.affects(target.position, other.position, info.count):
				recipients.append(other)
	var affected := 0
	var shown := 0
	for person in recipients:
		if id == 7:
			# The null-source damage path splits the hit with the horse before the shield.
			game.combat._hit(person, info.amount)
			caster.health = minf(caster.data.hp, caster.health + floorf(info.amount / 4.0))
		if id == 7 or _apply(game, person, info, caster):
			affected += 1
			if person.visible:
				if id == 41 and shown == 0 and caster.visible:
					var origin := caster.position + Vector3.UP * 0.13
					game._animate_effect(caster.map_index, Sigil.new(id, true), origin, origin, Sigil.duration(id))
				var at := person.position + Vector3.UP * 0.13
				var mark := Sigil.new(id, info.target == "enemy", shown > 0 or id == 41)
				mark.place(id, person, caster)
				game._animate_effect(person.map_index, mark, at, at, Sigil.duration(id))
				shown += 1
	if affected == 0:
		return "附近没有可用的落脚位置" if id == 36 else "范围内没有有效目标"
	if caster != target:
		caster.face(target.position)
	_finish(game, caster, id, rank, affected)
	return ""


static func _finish(game: RtsMatch, caster: RtsUnit, id: int, rank: int, affected: int) -> void:
	caster.magic.mana -= Rules.mana_cost(id, rank, caster.data)
	caster.magic.last_skill = id
	caster.gain_combat_xp(1)
	# Occupy the existing action cycle. No speculative second per-spell timer.
	caster.cooldown = caster.data.period
	caster.clear_orders()
	caster.cancel_bow()
	caster.intent = RtsUnit.Skills.label(id)
	if caster.side == 0:
		var count := "，影响%d人" % affected if affected > 0 else ""
		game.notice.emit("%s施放%s%s。" % [caster.data.label, caster.intent, count])
