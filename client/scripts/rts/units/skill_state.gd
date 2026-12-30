extends RefCounted
## One unit's ranks, magic and active effects. No references to nodes in save data.
const Rules := preload("res://scripts/rts/units/skill_rules.gd")
const Skills := preload("res://scripts/rts/units/general_skills.gd")
var mana := 0
var ranks := {}
var preferred: Array[int] = []
var last_skill := -1
var effects := {}
var pending := {}
var search_after := 0
var _ordered: Array[Dictionary] = []


static func maximum(model: String, level: int) -> int:
	var category := Skills.MODELS.find(model)
	if category == -1:
		return 0
	# 601DA2..601E14 / 602147..60221B / 60202E. Strategists gain an
	# extra 10 on reaching each odd level after level one.
	var gain := level - 1
	if category == 2:
		gain *= 2
	elif category == 3:
		gain += (level - 1) >> 1
	return (6 + category + gain) * 10


func points(level: int) -> int:
	var available := (level - 1) * 2
	for spent: int in ranks.values():
		available -= spent
	return available


func improve(unit: RtsUnit, id: int) -> bool:
	# 603870..6038D6. Learning order changes when a class skill is added.
	# Record ranks by ID so a later insertion cannot steal a point.
	if not unit.alive or unit.kind != "general" or id not in unit.unlocked_skills or id not in Rules.SUPPORTED \
			or points(unit.combat_level) <= 0 or ranks.get(id, 0) >= Rules.MAX_RANK:
		return false
	ranks[id] = ranks.get(id, 0) + 1
	return true


func locked() -> bool:
	return effects.has(26) or effects.has(40)


func controlled() -> bool:
	return effects.has(14) or effects.has(17) or effects.has(31)


func anchored() -> bool:
	return effects.has(37) or effects.has(39)


func release_post() -> void:
	effects.erase(37)
	effects.erase(39)
	_ordered.clear()


func advance(unit: RtsUnit, step: int) -> void:
	# 606FC0. Every fourth hour, phase 0. The first hour is numbered 1.
	if unit.kind == "general" and step % 104 == 78 and not locked():
		mana = mini(unit.mana_limit(), mana + 4)
	if step % 26 == 0 and (unit.kind == "general" or unit.kind in RtsUnit.SOLDIERS or unit.kind in RtsUnit.ENGINES):
		var leader := unit if unit.kind == "general" else unit.commander
		if is_instance_valid(leader) and leader.alive and (leader != unit or not locked()) and leader.kind == "general" and leader.side == unit.side \
				and leader.map_index == unit.map_index and not unit.in_training and not unit.indoors:
			var distance := (leader.position.floor() - unit.position.floor()).abs()
			if distance.x + distance.z <= 20:
				_refresh_passives(leader)
	if effects.is_empty():
		return
	_tick_effects(unit, step)


func _refresh_passives(leader: RtsUnit) -> void:
	# 4A5910. Team members borrow the leader's rank without learning the skill.
	for id in leader.unlocked_skills:
		if id < 43 or id > 50:
			continue
		var info := Rules.describe(id, leader.magic.ranks.get(id, 0))
		if info.supported:
			grant(info)


func _tick_effects(unit: RtsUnit, step: int) -> void:
	for id in effects.keys():
		var effect: Dictionary = effects[id]
		if id == 27 and step % 26 == 0:
			unit.health = maxf(1.0, unit.health - 4.0)
		if id == 28 and step % 26 == 0:
			unit.change_stamina(-3)
		if effect.get("interval", 0) > 0:
			effect.clock = (effect.get("clock", 0) + 1) % effect.interval
			if effect.clock == 0:
				match id:
					47: unit.combat_condition = mini(100, unit.combat_condition + 1)
					49: unit.change_stamina(1)
					50: unit.health = minf(unit.data.hp, unit.health + 1)
		if effect.left > 0:
			effect.left -= 1
			if effect.left == 0:
				effects.erase(id)
				_ordered.clear()
				if id == 21:
					unit.set_mirrors(false)
				if id in [14, 17, 31, 39]:
					unit.transient_target = null
					unit.cancel_bow()
					unit.reset_path()
					search_after = 0


func ordered() -> Array[Dictionary]:
	if _ordered.size() != effects.size():
		_ordered.clear()
		for effect: Dictionary in effects.values():
			_ordered.append(effect)
		_ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.slot * 2 + a.group < b.slot * 2 + b.group)
	return _ordered


## 5E51DF / 5E522E clear one record in place. 5E53B9 refreshes an
## existing ID before 5E53CA looks for the first empty record in its bank.
func _slot(info: Dictionary) -> int:
	if effects.has(info.id):
		return effects[info.id].slot
	var mask := 0
	for effect: Dictionary in effects.values():
		if effect.group == info.group:
			mask |= 1 << int(effect.slot)
	for index in Rules.SLOTS_PER_GROUP:
		if not mask & (1 << index):
			return index
	return -1


func accepts(info: Dictionary) -> bool:
	return _slot(info) >= 0


func grant(info: Dictionary) -> bool:
	var index := _slot(info)
	if index < 0 or info.duration == 0:
		return false
	var effect := info.duplicate()
	effect.slot = index
	effect.left = info.duration
	effect.absorb = info.amount if info.id == 38 else 0
	effect.clock = effects.get(info.id, {}).get("clock", 0) % maxi(1, info.interval)
	effects[info.id] = effect
	_ordered.clear()
	return true


func absorb(damage: float) -> float:
	if not effects.has(38):
		return damage
	var shield: Dictionary = effects[38]
	var absorbed := minf(shield.absorb, damage)
	shield.absorb -= absorbed
	if shield.absorb <= 0:
		effects.erase(38)
		_ordered.clear()
	return damage - absorbed


func capture() -> Dictionary:
	var active := []
	for effect: Dictionary in effects.values():
		active.append([effect.id, effect.rank, effect.left, effect.clock, effect.absorb, effect.slot])
	var state := {"mana": mana, "ranks": ranks.duplicate(), "active": active}
	if not pending.is_empty():
		state.pending = pending.duplicate()
	if search_after > 0:
		state.search_after = search_after
	if not preferred.is_empty():
		state.preferred = preferred.duplicate()
	if last_skill >= 0:
		state.last_skill = last_skill
	return state


static func valid(data: Variant, general: bool, level: int) -> bool:
	if not data is Dictionary or not data.get("mana") is int or data.mana < 0 \
			or data.mana > (maxi(maximum("MODEL-025", level), maximum("MODEL-023", level)) if general else 0) \
			or not data.get("ranks") is Dictionary or not data.get("active") is Array:
		return false
	if not data.get("search_after", 0) is int or data.get("search_after", 0) < 0 or data.get("search_after", 0) > 59:
		return false
	if data.has("pending"):
		var cast: Variant = data.pending
		if not general or not cast is Dictionary or not cast.get("id") is int or cast.id not in Rules.SUPPORTED \
				or cast.id in range(43, 51) or not cast.get("cell") is Vector2i or not cast.get("target") is int \
				or not cast.get("map") is int or not cast.get("left") is int or cast.left < -1 or cast.left > 30 \
				or not cast.get("gesture", 0) is int or cast.get("gesture", 0) not in [0, 1, 2] \
				or not cast.get("blocked") is int or cast.blocked < 0 or cast.blocked > 90 \
				or (cast.target == -1) != (Rules.describe(cast.id).target == "ground") or cast.target < -1:
			return false
	if data.has("preferred"):
		if not general or not data.preferred is Array or data.preferred.size() != 2 or data.preferred[0] == data.preferred[1]:
			return false
		for id in data.preferred:
			if not id is int or Skills.label(id).is_empty():
				return false
	if data.has("last_skill") and (not general or not data.last_skill is int or data.last_skill not in Rules.SUPPORTED or data.last_skill in range(43, 51)):
		return false
	var budget := (level - 1) * 2
	for id in data.ranks:
		var rank: Variant = data.ranks[id]
		if not general or not id is int or id not in Rules.SUPPORTED or not rank is int or rank < 1 or rank > Rules.MAX_RANK:
			return false
		budget -= rank
	if budget < 0:
		return false
	var counts := [0, 0]
	var occupied := {}
	var seen := {}
	for row in data.active:
		if not row is Array or row.size() not in [5, 6] or not row[0] is int or not row[1] is int or not row[2] is int or seen.has(row[0]):
			return false
		var info := Rules.describe(row[0], row[1])
		if info.is_empty() or not info.supported or info.duration == 0:
			return false
		if not row[3] is int or row[3] < 0 or row[3] >= maxi(1, info.get("interval", 0)):
			return false
		if not (row[4] is int or row[4] is float) or not is_finite(row[4]):
			return false
		if info.id == 38 and (row[4] <= 0 or row[4] > info.amount):
			return false
		if info.id != 38 and row[4] != 0:
			return false
		if row[2] > info.duration or row[2] < (-1 if info.duration == -1 else 1):
			return false
		var slot: Variant = row[5] if row.size() == 6 else counts[info.group]
		if not slot is int or slot < 0 or slot >= Rules.SLOTS_PER_GROUP or occupied.has(Vector2i(info.group, slot)):
			return false
		occupied[Vector2i(info.group, slot)] = true
		seen[row[0]] = true
		counts[info.group] += 1
		if counts[info.group] > Rules.SLOTS_PER_GROUP:
			return false
	return true


func restore(unit: RtsUnit, data: Dictionary) -> bool:
	if not valid(data, unit.kind == "general", unit.combat_level) or data.mana > unit.mana_limit():
		return false
	for id in data.ranks:
		if id not in unit.unlocked_skills:
			return false
	if data.has("last_skill") and data.last_skill not in unit.unlocked_skills:
		return false
	if data.has("preferred"):
		var category := Skills.MODELS.find(unit.data.model_id)
		for id in data.preferred:
			if category < 0 or id not in Skills.COMMON[category]:
				return false
	preferred.assign(data.get("preferred", []))
	pending = data.get("pending", {}).duplicate()
	if not pending.is_empty() and pending.id not in unit.unlocked_skills:
		return false
	search_after = data.get("search_after", 0)
	last_skill = data.get("last_skill", -1)
	mana = data.mana
	ranks = data.ranks.duplicate()
	effects.clear()
	_ordered.clear()
	for row in data.active:
		var info := Rules.describe(row[0], row[1])
		info.slot = row[5] if row.size() == 6 else _slot(info)
		info.left = row[2]
		info.clock = row[3]
		info.absorb = row[4]
		effects[info.id] = info
	return true
