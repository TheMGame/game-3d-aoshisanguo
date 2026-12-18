extends RefCounted
## Pure-logic city state and rules:
## ECON-R001/002/003 (tax rate, slider draft, tax income)
## POP-R001/002/003/004 (population update [A-grade READY_FOR_REWRITE], band, labor capacity)
## PROD-R001/002/003 (recruitment arch queue, cancel, progress and delivery).

const SimMath := preload("res://scripts/sim/sim_math.gd")

var city_id: int = 0
var map_id: String = ""
var owner_side: int = 0
var owner_kind: int = 0
var population: int = 10000
var morale: int = 85
var rate: int = 10
var draft: int = 10
var last_rate: int = 10
var tax_base: int = 0
var tax: int = 0
var pop_floor: int = 1000
var pop_ceiling: int = 50000
var band: int = 0

var has_base: bool = true
var base_weight: int = 8
var contributor: int = 0
var per_weight: int = 4
var capacity: int = 8
var used: int = 0

var recruit_count: int = 0
var recruit_active: bool = false
var recruit_progress: int = 0
var recruit_keep_count: bool = false
var recruit_speed_parameter: int = 0
var recruit_fast: bool = false
var recruit_accepted: bool = false

var stocks: Dictionary = {
	"grain": 0, "meat": 0, "wood": 0, "iron": 0, "food": 0, "wine": 0
}


static func step_state(s: Dictionary, cmd: Dictionary) -> void:
	var kind: String = str(cmd.get("type", ""))
	match kind:
		"ECON-R001":
			s["rate"] = clampi(int(cmd["requested"]), 0, 100)
		"ECON-R003":
			var action: String = str(cmd["action"])
			if action == "left" or action == "right":
				s["draft"] = clampi(int(s["draft"]) + (1 if action == "right" else -1), 0, 100)
			elif action == "confirm":
				s["rate"] = int(s["draft"])
			elif action == "cancel":
				s["draft"] = int(s["rate"])
			else:
				push_error("Unknown ECON-R003 action: " + action)
		"ECON-R002":
			var prod := SimMath.signed32(int(s["population"]) * int(s["rate"]))
			var raw := SimMath.trunc_div(SimMath.trunc_div(prod, 100), 25 + int(s["taxBase"]))
			var mult := 2 if int(s["ownerKind"]) == 3 else 1
			s["tax"] = SimMath.u16(raw * mult)
			s["lastRate"] = int(s["rate"])
		"POP-R001", "POP-R004":
			var delta := SimMath.trunc_div((int(s["morale"]) - 50) * 240, 100)
			var next_pop := SimMath.signed32(int(s["population"]) + delta)
			s["population"] = clampi(next_pop, int(s["floor"]), int(s["ceiling"]))
		"POP-R002":
			var p := int(s["population"])
			s["band"] = 0 if (p >= 1000 and p < 30000) else (1 if (p >= 30000 and p < 50000) else 2)
		"POP-R003":
			var cap := (int(s["baseWeight"]) if bool(s["hasBase"]) else 0) + maxi(0, int(s["contributor"])) * int(s["perWeight"])
			s["capacity"] = mini(70, SimMath.u16(cap))
		"PROD-R001":
			var accepted := int(s["count"]) < 10
			s["accepted"] = accepted
			if accepted:
				s["count"] = int(s["count"]) + 1
		"PROD-R002":
			if int(s["count"]) > 0:
				if int(s["count"]) == 1 and bool(s["active"]):
					s["active"] = false
					s["progress"] = 0
				s["count"] = int(s["count"]) - 1
		"PROD-R003":
			if int(s["used"]) < int(s["capacity"]):
				var threshold := 250
				if int(s["ownerKind"]) == 3 and int(s["speedParameter"]) >= 1:
					@warning_ignore("integer_division")
					threshold = 250 / (int(s["speedParameter"]) + 1)
				if int(s["progress"]) < threshold:
					s["progress"] = int(s["progress"]) + (10 if bool(s["fast"]) else 1)
				elif cmd.has("delivery_succeeded") and bool(cmd["delivery_succeeded"]):
					s["progress"] = 0
					s["active"] = false
					if not bool(s["keepCount"]):
						s["count"] = int(s["count"]) - 1
		_:
			push_error("Unsupported city command: " + kind)


func to_rule_state() -> Dictionary:
	return {
		"population": population, "morale": morale, "rate": rate, "draft": draft,
		"lastRate": last_rate, "taxBase": tax_base, "tax": tax, "ownerKind": owner_kind,
		"floor": pop_floor, "ceiling": pop_ceiling, "band": band,
		"hasBase": has_base, "baseWeight": base_weight, "contributor": contributor,
		"perWeight": per_weight, "capacity": capacity, "used": used,
		"count": recruit_count, "active": recruit_active, "progress": recruit_progress,
		"keepCount": recruit_keep_count, "speedParameter": recruit_speed_parameter,
		"fast": recruit_fast, "accepted": recruit_accepted,
	}


func apply_rule_state(s: Dictionary) -> void:
	population = int(s.get("population", population))
	morale = int(s.get("morale", morale))
	rate = int(s.get("rate", rate))
	draft = int(s.get("draft", draft))
	last_rate = int(s.get("lastRate", last_rate))
	tax_base = int(s.get("taxBase", tax_base))
	tax = int(s.get("tax", tax))
	owner_kind = int(s.get("ownerKind", owner_kind))
	pop_floor = int(s.get("floor", pop_floor))
	pop_ceiling = int(s.get("ceiling", pop_ceiling))
	band = int(s.get("band", band))
	has_base = bool(s.get("hasBase", has_base))
	base_weight = int(s.get("baseWeight", base_weight))
	contributor = int(s.get("contributor", contributor))
	per_weight = int(s.get("perWeight", per_weight))
	capacity = int(s.get("capacity", capacity))
	used = int(s.get("used", used))
	recruit_count = int(s.get("count", recruit_count))
	recruit_active = bool(s.get("active", recruit_active))
	recruit_progress = int(s.get("progress", recruit_progress))
	recruit_keep_count = bool(s.get("keepCount", recruit_keep_count))
	recruit_speed_parameter = int(s.get("speedParameter", recruit_speed_parameter))
	recruit_fast = bool(s.get("fast", recruit_fast))
	recruit_accepted = bool(s.get("accepted", recruit_accepted))
