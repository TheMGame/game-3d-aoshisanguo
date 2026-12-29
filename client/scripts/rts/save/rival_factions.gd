extends RefCounted
## Persist choices and work, then derive modifiers and prices from the current catalog.
const Research := preload("res://scripts/rts/economy/academy_research.gd")


static func capture(game: RtsMatch, identify: Callable) -> Dictionary:
	var result := {}
	for side in game.rival_factions:
		var lab := game.research_for(side)
		var offices := {}
		for role in RtsMatch.Office.values():
			var unit := game.appointed(role, side)
			if unit != null:
				offices[role] = identify.call(unit)
		var jobs := []
		for site in lab._jobs:
			var task := lab.current(site)
			jobs.append([identify.call(site), task.family, task.slot, task.elapsed_ticks, task.fraction])
		result[side] = {"level": lab.level, "revision": lab.revision, "completed": lab._completed.keys(),
				"offices": offices, "jobs": jobs, "fortune": game.rival_factions[side].fortune}
	return result


static func valid(rows: Variant, settings: Dictionary) -> bool:
	if not rows is Dictionary or rows.size() != settings.get("ai", 0):
		return false
	var assigned := {}
	var sites := {}
	for side in range(1, rows.size() + 1):
		var row: Variant = rows.get(side)
		if not row is Dictionary or not row.get("fortune") is int or row.fortune < 0 or row.fortune > 100 \
				or not row.get("level") is int or row.level < settings.tech or row.level > Research.MAX_LEVEL \
				or not row.get("revision") is int or row.revision < 0 or not row.get("completed") is Array \
				or not row.get("offices") is Dictionary or not row.get("jobs") is Array:
			return false
		for role in row.offices:
			var ref: Variant = row.offices[role]
			if not role is int or role not in RtsMatch.Office.values() or not ref is int or ref < 0 or assigned.has(ref):
				return false
			assigned[ref] = true
		var completed := {}
		for id in row.completed:
			if not id is int or id < 0 or id >= Research.TARGETS.size() * 3 or id % 3 > row.level or completed.has(id):
				return false
			completed[id] = true
		var families := {}
		for job in row.jobs:
			if not job is Array or job.size() != 5 or not job[0] is int or job[0] < 0 or sites.has(job[0]) \
					or not job[1] is int or job[1] < Research.UPGRADE or job[1] >= Research.TARGETS.size() or families.has(job[1]) \
					or not job[2] is int or job[2] < 0 or job[2] > row.level or completed.has(job[1] * 3 + job[2]) \
					or not job[3] is int or job[3] < 0 or not job[4] is float or not is_finite(job[4]) \
					or job[4] < -0.0000001 or job[4] >= Research.STEP:
				return false
			sites[job[0]] = true
			families[job[1]] = true
	return true


static func restore_tech(game: RtsMatch, rows: Dictionary) -> bool:
	# The starting tier is already applied before any building or unit spawns.
	for side in rows:
		var row: Dictionary = rows[side]
		var lab := game.research_for(side)
		lab.level = row.level
		game.rival_factions[side].fortune = row.fortune
		for item in lab._projects:
			var known := lab.has_project(item.family, item.slot)
			if item.family * 3 + item.slot in row.completed:
				if not known:
					lab._complete(item)
			elif known:
				return false
		if lab.completed_count() != row.completed.size():
			return false
	return true


static func restore_links(game: RtsMatch, rows: Dictionary, resolve: Callable) -> bool:
	for side in rows:
		var row: Dictionary = rows[side]
		var lab := game.research_for(side)
		for role in row.offices:
			var unit := resolve.call(row.offices[role]) as RtsUnit
			if not game.can_hold_office(unit, side):
				return false
			if role == RtsMatch.Office.SCIENCE:
				lab.officer = unit
			else:
				game.rival_factions[side].offices[role] = unit
		lab.revision = row.revision
		for job in row.jobs:
			var site := resolve.call(job[0]) as RtsStructure
			if site == null or site.kind != "academy" or not site.is_complete() or site.side != side:
				return false
			var task := {}
			if job[1] == Research.UPGRADE and lab.can_upgrade() and job[2] == lab.level:
				task = lab.upgrade_option()
			else:
				for item in lab._projects:
					if item.family == job[1] and item.slot == job[2]:
						task = item.duplicate()
						break
			if task.is_empty() or job[3] >= task.ticks:
				return false
			task.map_index = site.map_index
			task.elapsed_ticks = job[3]
			task.fraction = job[4]
			task.progress = (1.0 + 10 * task.elapsed_ticks) / (10 * task.ticks)
			lab._set_job(site, task)
	return true
