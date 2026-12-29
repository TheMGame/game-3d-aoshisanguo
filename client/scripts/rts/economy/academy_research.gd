extends RefCounted
## One faction, ordinary skirmish. Its academies share completed research
## and the candidate list, but have independent, prepaid projects.
signal project_completed(upgrade: bool)

const SimRules := preload("res://scripts/sim/sim_rules.gd")
const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const TABLE := "res://data/mvp/academy_research.json"
const TEXT := "res://data/mvp/academy_descriptions.json"
const RESOURCES := {9: "gold", 2: "wood", 3: "iron", 4: "food"}
const UPGRADE := -1
const MAX_LEVEL := 2
const REQUIRED := 4

# SCIENCE.INX, 26 bytes per family. The handoff contains names, choices,
# prices and modifiers. +11 contains the work target, +23..25 the three
# prerequisite ranks (418aa0, 463a00). 418e30 adds ten per simulation tick.
const TARGETS := [3000, 3000, 4000, 4000, 4000, 6000, 6000, 6000, 5000, 6000,
		6000, 4000, 5000, 5000, 5000, 6000, 5000, 5000, 5000, 6000,
		5000, 5000, 4000, 6000, 6000, 8000, 8000, 10000, 6000]
const RANKS := [
	[0, 3, 6], [0, 3, 6], [1, 4, 7], [1, 4, 7], [2, 5, 8], [2, 5, 8],
	[3, 6, 9], [0, 6, 9], [4, 7, 10], [4, 7, 10], [0, 3, 0],
	[0, 0, 4], [0, 2, 4], [1, 3, 5], [1, 3, 5], [2, 4, 6],
	[0, 3, 6], [0, 4, 6], [1, 4, 7], [1, 5, 7], [2, 5, 8], [2, 6, 8], [3, 6, 9],
	[0, 0, 0], [0, 0, 0], [0, 0, 1], [0, 1, 0], [0, 1, 0], [0, 1, 0],
]

var level := 0
var side := 0
var revision := 0
var messages: Dictionary
var _descriptions: Dictionary
var officer: RtsUnit:
	set(value):
		if officer != value:
			officer = value
			revision += 1
var _game: RtsMatch
var _rules := SimRules.new()
var _projects: Array[Dictionary] = []
var _topic_ids := {}
var _jobs: Dictionary[RtsStructure, Dictionary] = {}
var _completed := {}
var _modifiers := {}
var _counts := [0, 0, 0]


func _init(game: RtsMatch, starting_level := 0, faction := 0) -> void:
	_game = game
	side = faction
	level = clampi(starting_level, 0, MAX_LEVEL)
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
	var descriptions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEXT))
	messages = descriptions.messages
	_descriptions = descriptions.items
	_rules.tech_families = catalog.families
	var names := {}
	for item: Dictionary in catalog.items:
		names[item.id] = item.name
	# 45e180 compares the lord's name, independently of the team colour.
	var lord := game.player_name if side == 0 else ""
	var selector: int = {"刘备": 0, "曹操": 1, "孙权": 2}.get(lord, 255)
	for row: Dictionary in catalog.families:
		var family := int(row.ordinal)
		for slot in row.choices.size():
			if row.choices[slot] == null:
				continue
			# SCIENCE.LIB item numbers are not in family order. Resolve them
			# from the catalog even for jobs loaded from an older save.
			_topic_ids[family * 3 + slot] = str(row.choices[slot]).trim_prefix("TECH-ITEM-").to_int()
			var cost := {}
			for part: Dictionary in _rules.tech_cost_quote(family, slot, selector):
				if part.resource != null:
					cost[RESOURCES[part.resource]] = part.amount
			var item := {"family": family, "slot": slot, "group": int(row.group),
					"label": names[row.choices[slot]], "cost": cost, "ticks": int(TARGETS[family] / 10),
					"rank": RANKS[family][slot], "amount": int(row.modifiers[slot])}
			_projects.append(item)
			# 45e480 grants every real slot below the chosen starting tier.
			if slot < level:
				_complete(item)


func _complete(item: Dictionary) -> void:
	_completed[item.family * 3 + item.slot] = true
	_counts[item.slot] += 1
	_modifiers[item.family] = _rules.tech_accumulate_modifier(item.family, item.slot, modifier(item.family))


func has_project(family: int, slot: int) -> bool:
	return _completed.has(family * 3 + slot)


func has_tower_ship() -> bool:
	return _completed.has(28 * 3 + 1)


func has_horse_manual() -> bool:
	return _completed.has(10 * 3 + 1)


func completed_count() -> int:
	return _completed.size()


func completed_projects() -> Array[Dictionary]:
	return _projects.filter(func(item): return _completed.has(item.family * 3 + item.slot))


func topic_id(item: Dictionary) -> int:
	return _topic_ids[item.family * 3 + item.slot]


func describe(item: Dictionary) -> Dictionary:
	return _descriptions[str(topic_id(item))]


func tier_count() -> int:
	return _counts[level]


func modifier(family: int) -> int:
	return _modifiers.get(family, 0)


func has_officer() -> bool:
	return _game.can_hold_office(officer, side)


func officer_rating() -> int:
	if not has_officer():
		return 0
	return _game.office_rating(RtsMatch.Office.SCIENCE, officer)


func can_upgrade() -> bool:
	return level < MAX_LEVEL and tier_count() >= REQUIRED and not _busy(UPGRADE)


func upgrade_option() -> Dictionary:
	# 463f10. Only the gold entry has an active resource id.
	return {"family": UPGRADE, "slot": level, "group": 0, "label": "提升科技等级",
			"cost": {"gold": 200 * (2 * level + 1)}, "ticks": 2000}


func _busy(family: int) -> bool:
	for site in _jobs:
		if _jobs[site].family == family:
			return true
	return false


func options() -> Array[Dictionary]:
	# 463a00 / 463ae0. Every lower rank in the same group must be
	# complete. A pending project does not satisfy this requirement.
	var result: Array[Dictionary] = []
	var first_rank := [255, 255, 255, 255, 255]
	for item in _projects:
		if not _completed.has(item.family * 3 + item.slot):
			first_rank[item.group] = mini(first_rank[item.group], item.rank)
	var highest := level if has_officer() else 0
	for item in _projects:
		if item.slot > highest or item.rank != first_rank[item.group]:
			continue
		if not _completed.has(item.family * 3 + item.slot) and not _busy(item.family):
			result.append(item)
	return result


func current(site: RtsStructure) -> Dictionary:
	return _jobs.get(site, {})


func start(site: RtsStructure, family: int) -> bool:
	if _game.paused or _game.finished or not is_instance_valid(site) or not site.is_complete() \
			or site.side != side or site.kind != "academy" or _jobs.has(site):
		return false
	var plan := {}
	if family == UPGRADE and can_upgrade():
		plan = upgrade_option()
	elif family >= 0:
		for project in options():
			if project.family == family:
				plan = project
				break
	if plan.is_empty():
		return false
	if not _game.pay(site.map_index, plan.cost):
		if side == 0:
			_game.notice.emit("%s所需资源不足，%s。" % [plan.label, _game._missing_materials(site.map_index, plan.cost)])
		return false
	var task := plan.duplicate()
	task.map_index = site.map_index
	task.elapsed_ticks = 0
	task.fraction = 0.0
	task.progress = 1.0 / (10 * plan.ticks)
	_set_job(site, task)
	revision += 1
	return true


func _set_job(site: RtsStructure, task: Dictionary) -> void:
	if task.is_empty():
		_jobs.erase(site)
	else:
		_jobs[site] = task
	site.set_academy_working(not task.is_empty())


func cancel(site: RtsStructure) -> bool:
	if _game.paused or _game.finished or not _jobs.has(site):
		return false
	# 418d20 / 463db0 return the full quote, including after partial work.
	var task := _jobs[site]
	# The court may have changed hands before the academies are transferred.
	for key: String in task.cost:
		if key == "gold" and side == 0:
			_game.treasury += int(task.cost[key])
		else:
			_game.stocks[task.map_index].add(key, int(task.cost[key]))
	_set_job(site, {})
	revision += 1
	return true


func advance(delta: float) -> void:
	if _game.paused or _game.finished:
		return
	if officer != null and not has_officer():
		officer = null
	if _jobs.is_empty():
		return
	for site: RtsStructure in _jobs.keys():
		if not site.is_complete() or site.side != side:
			cancel(site)
			continue
		var task := _jobs[site]
		task.fraction += delta
		var steps := floori((task.fraction + 0.0000001) / STEP)
		task.fraction -= steps * STEP
		task.elapsed_ticks += steps
		# 418ed0. Work starts at 1, then the threshold is tested after adding 10.
		task.progress = minf(1.0, (1.0 + 10 * task.elapsed_ticks) / (10 * task.ticks))
		if task.elapsed_ticks < task.ticks:
			continue
		_set_job(site, {})
		if task.family == UPGRADE:
			level += 1
		else:
			_complete(task)
		revision += 1
		project_completed.emit(task.family == UPGRADE)
		if side == 0:
			_game.notice.emit(messages.upgrade_complete if task.family == UPGRADE else messages.research_complete % task.label)
