extends RefCounted
## Pure-logic rule kernels for units, buildings, combat, generals, tech and AI.
## Each function directly corresponds to a tracked rule ID in handoff/rules/.

const SimMath := preload("res://scripts/sim/sim_math.gd")

var persons_by_id: Dictionary = {}
var skills_by_id: Dictionary = {}
var skill_order: Array = []
var tech_families: Array = []


func load_tables(data_dir: String = "res://data/original/handoff") -> bool:
	var persons_path := data_dir + "/persons.json"
	var skills_path := data_dir + "/skills.json"
	var tech_path := data_dir + "/technology.json"
	if not (FileAccess.file_exists(persons_path) and FileAccess.file_exists(skills_path) and FileAccess.file_exists(tech_path)):
		return false
	persons_by_id.clear()
	for row: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(persons_path)):
		persons_by_id[str(row["id"])] = row
	skills_by_id.clear()
	skill_order.clear()
	for row: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(skills_path)):
		var sid := str(row["id"])
		skills_by_id[sid] = row
		skill_order.append(sid)
	var tech_doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tech_path))
	tech_families = tech_doc.get("families", [])
	return true


# ---- UNIT ----

static func worker_gain_xp(level: int, experience: int, increment: int) -> Dictionary:
	# UNIT-R101
	var xp := SimMath.u16(experience + increment)
	if level >= 1 and level <= 4 and xp > 100 * level:
		return {"level": level + 1, "experience": 0}
	return {"level": level, "experience": xp}


static func worker_carry_capacity(level: int, faction_carry_bonus: int) -> int:
	# UNIT-R102
	@warning_ignore("integer_division")
	return (480 * (level + 4)) / 100 + faction_carry_bonus


# ---- BUILD ----

static func building_construction_stage(under_construction: bool, current: int, maximum: int, stage: int) -> int:
	# BUILD-R301
	if not under_construction:
		return stage
	var v := 3 * current
	return (1 if v >= maximum else 0) + (1 if v >= 2 * maximum else 0)


static func building_refresh_hp(old_max: int, current: int, health_base_config: int,
		class_index: int, owner_bonus: int) -> Dictionary:
	# BUILD-R101
	var cap := old_max
	var cur := current
	if cap != 0:
		var bonus := 0 if (class_index == 21 or class_index == 22 or class_index == 43) else owner_bonus
		var target := SimMath.u16(health_base_config + bonus)
		var scaled := SimMath.trunc_div(SimMath.signed32(mini(cur, target) * target), cap)
		cur = mini(target, SimMath.u16(scaled))
		cap = target
	return {"current": cur, "max": cap}


# ---- COMBAT ----

static func merchant_attacked(args: Dictionary) -> Dictionary:
	# COMBAT-R001
	var op: String = str(args["operation"])
	if op == "cities":
		var out_morale: Array = []
		var out_stamps: Array = []
		var now := int(args["now"])
		for m in args["morale"]:
			var mv := int(m)
			@warning_ignore("integer_division")
			out_morale.append(clampi(mv - mv / 3, 0, 100))
			out_stamps.append(now)
		return {"morale": out_morale, "stamps": out_stamps}
	if op == "gate":
		var stamp := int(args["stamp"])
		var now := int(args["now"])
		var passes := (stamp == 0) or (SimMath.u32(now - stamp) >= 100)
		return {"passes": passes, "stamp": 0 if passes else stamp}
	push_error("Unrecognized COMBAT-R001 operation: " + op)
	return {}


static func combat_damage_modifier(flags: int, amount: int, slot_selectors: Array,
		parameter_active: bool, random_value: int) -> Dictionary:
	# COMBAT-R002
	var dmg := amount
	var draws := 0
	var feedback := false
	if (flags & 8192) != 0:
		dmg = 0
	elif (flags & 64) != 0:
		dmg = SimMath.signed32(dmg * 2)
	elif (flags & 131072) != 0:
		var slot: Variant = null
		for x in slot_selectors:
			if x != null:
				slot = int(x)
				break
		if slot != null:
			draws = 1
			var thresholds := [5, 10, 11, 12, 13, 14, 15, 16, 17]
			var threshold: int = thresholds[int(slot)] if parameter_active else 0
			if (random_value % 100) < threshold:
				dmg = SimMath.signed32(dmg * 2)
				feedback = true
	return {"damage": dmg, "random_draws": draws, "requested_feedback": feedback}


# ---- GENERAL ----

func general_skill_prefix(person_id: String) -> Array:
	# GENERAL-R001
	var person: Dictionary = persons_by_id[person_id]
	var slots: Array = person["personal_slots"]
	var idx := slots.find(null)
	if idx < 0:
		return []
	return slots.slice(0, idx)


func general_skill_refresh(args: Dictionary) -> Dictionary:
	# GENERAL-R002
	var person: Dictionary = persons_by_id[str(args["person"])]
	var slots: Array = person["personal_slots"]
	var entries: Array = []
	for e: Dictionary in args["current"]:
		entries.append(e.duplicate(true))
	var old_count := entries.size()
	var category := int(args.get("class_index", person["class_index"]))
	var eligibility := int(args["eligibility_value"])

	var generic_candidates: Array = []
	for sid: String in skill_order:
		if bool(skills_by_id[sid]["generic_scan"]):
			generic_candidates.append(sid)

	var passes := [
		{"source": 0, "candidates": generic_candidates},
		{"source": 1, "candidates": slots},
	]
	for p: Dictionary in passes:
		var source := int(p["source"])
		for ident in p["candidates"]:
			if entries.size() >= 14:
				break
			if ident == null:
				continue
			var sid := str(ident)
			var s: Dictionary = skills_by_id[sid]
			var threshold: Variant = s["thresholds"][category]
			if (not bool(s["enabled"])) or threshold == null or int(threshold) > eligibility:
				continue
			var exists := false
			for e: Dictionary in entries:
				if str(e["skill"]) == sid:
					exists = true
					break
			if exists:
				continue
			var new_entry := {"skill": sid, "value": 0, "source": source}
			var new_thresh := int(threshold)
			var pos := entries.size()
			for i in entries.size():
				var es := int(entries[i]["source"])
				var et := int(skills_by_id[str(entries[i]["skill"])]["thresholds"][category])
				if es > source or (es == source and et > new_thresh):
					pos = i
					break
			entries.insert(pos, new_entry)
	return {"entries": entries, "changed": entries.size() != old_count}


# ---- TECH ----

static func tech_tier(family_ordinal: int) -> int:
	# TECH-R101
	var tier := 1
	for n in [10, 15, 22]:
		if family_ordinal > n:
			tier += 1
	return tier


func tech_cost_quote(family_ordinal: int, slot: int, selector: int) -> Array:
	# TECH-R102
	var f: Dictionary = tech_families[family_ordinal]
	var group := int(f["group"])
	var num := 1
	var den := 1
	if (selector == 0 and group == 1) or (selector == 1 and group == 3):
		num = 2
		den = 3
	elif selector == 2 and (group == 1 or group == 3):
		num = 4
		den = 5
	var rows: Array = []
	var cost_base: Dictionary = f["cost_base"]
	for key in [9, 2, 3, 4]:
		var b := int(cost_base[str(key)])
		var product := SimMath.signed32(b * (1 + slot) * num * 100)
		var amount := SimMath.trunc_div(SimMath.trunc_div(product, den), 100)
		rows.append({"resource": key if b != 0 else null, "amount": amount})
	return rows


func tech_accumulate_modifier(family_ordinal: int, slot: int, previous_modifier: int) -> int:
	# TECH-R103
	var f: Dictionary = tech_families[family_ordinal]
	return SimMath.u32(previous_modifier + int(f["modifiers"][slot]))


# ---- AI ----

static func ai_recruit_choose(difficulty: int, funds: int, candidates: Array) -> Dictionary:
	# AI-R001
	var divisors := [32, 24, 16]
	var divisor: int = divisors[difficulty]
	var selected: Variant = null
	var draws := 0
	var fee_checks := 0
	var object_checks := 0
	for index in candidates.size():
		var cand: Dictionary = candidates[index]
		draws += 1
		if (int(cand["draw"]) % divisor) != 0:
			continue
		fee_checks += 1
		if funds <= 2 * int(cand["fee"]):
			continue
		object_checks += 1
		if bool(cand["available"]):
			selected = index
			break
	return {
		"selected": selected,
		"draws": draws,
		"fee_checks": fee_checks,
		"object_checks": object_checks,
	}
