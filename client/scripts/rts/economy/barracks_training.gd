extends RefCounted
## Ordinary halls train workers and keep a separate roster of resting soldiers.
## The elite hall promotes regular soldiers in one mixed queue. Only its head pays.

const STEP := preload("res://scripts/rts/map/worker_clock.gd").STEP
const CAPACITY := 10
const DISMISS_LOSS := 33
const TRAIN_SECONDS := 1000 * STEP
const PROMOTIONS := {"swordsman": "axeman", "spearman": "gold_spearman", "archer": "crossbowman"}
# The upgrade price is independent of both MODEL.MDL base cost and training.
const UPGRADE_GOLD := {"axeman": 35, "gold_spearman": 40, "crossbowman": 60}
const UPGRADE_SECONDS := 500 * STEP
const RECOVERY_PERIOD := 26 * STEP
const SUPPLY_STEPS := 12 * 26
const STAMINA_PERIOD := SUPPLY_STEPS * STEP
const STAMINA_GAIN := 5

var _game: RtsMatch


func _init(game: RtsMatch) -> void:
	_game = game


func on_completed(site: RtsStructure) -> void:
	if not site.is_barracks() or not site.is_complete():
		return
	var map := _game.maps[site.map_index]
	var exit := _game._spawn_point(site)
	site.default_rally = map.cell_center(map.nearest_open(exit + Vector3.BACK * 2.0, exit))
	if not site.rally.is_finite():
		site.rally = site.default_rally


func accepts(unit: RtsUnit, order: RtsOrder) -> bool:
	var site := order.target as RtsStructure
	return _eligible(site, unit) and order.map_index == site.map_index and course(site, unit) == order.option


func course(site: RtsStructure, unit: RtsUnit) -> String:
	if site.kind == "elite_barracks":
		return PROMOTIONS.get(unit.kind, "")
	return site.data.get("trains", "")


func _eligible(site: RtsStructure, unit: RtsUnit) -> bool:
	return is_instance_valid(site) and site.is_complete() and site.is_barracks() \
			and unit.map_index == site.map_index and site.side == unit.side \
			and unit.alive and not unit.in_training and unit.garrison_gate == null \
			and (site.kind != "elite_barracks" or unit.kind in PROMOTIONS) \
			and (unit.kind == "worker" or unit.kind in RtsUnit.SOLDIERS)


func count(site: RtsStructure, recovery: bool) -> int:
	var total := 0
	for job in site.queue:
		if job.get("recovery", false) == recovery:
			total += 1
	return total


func fee(definition: Dictionary, training: float) -> Dictionary:
	var cost := {}
	for key: String in definition.cost:
		cost[key] = floori(definition.cost[key] * (100.0 - training) / 100.0)
	return cost


## Local supply approximation. Use the city's food availability without a
## second debit. Long shortages reduce training only after exhaustion.
func update_readiness() -> void:
	for unit in _game.units:
		if not unit.alive or unit.kind not in RtsUnit.SOLDIERS or unit.in_training:
			continue
		# Garrison supply follows the office, including after a change of owner.
		var local := _game.first_building("office", unit.map_index, unit.side) != null
		var supplied := local and (unit.aboard == null or unit.home_city == unit.map_index) and _game.stocks[unit.map_index].count("food") > 0
		if not supplied and unit.aboard != null and unit.aboard.kind == "supply_cart" and unit.aboard.deployed:
			if unit.aboard.cargo_food > 0:
				supplied = true
				if unit.stamina < 100:
					unit.aboard.cargo_food -= 1
		if not supplied:
			var camp := _game.first_building("camp", unit.map_index, unit.side)
			supplied = camp != null and camp.food_stock > 0 and unit.position.distance_to(camp.position) <= 26.0
		unit.stamina = clampf(unit.stamina + (STAMINA_GAIN if supplied else -1), 0.0, 100.0)
		unit.hungry = not supplied and unit.stamina < 20.0
		if unit.hungry:
			unit.training = maxf(0.0, unit.training - 1.0)


func enter(site: RtsStructure, unit: RtsUnit) -> void:
	if not _eligible(site, unit):
		return
	var promotion := site.kind == "elite_barracks"
	var recovery := not promotion and unit.kind != "worker"
	if count(site, recovery) >= CAPACITY:
		var destination := site.rally
		var arch := _game.first_building("arch", site.map_index, site.side)
		if unit.kind == "worker" and arch != null and arch.default_rally.is_finite():
			destination = arch.default_rally
		unit.finish_order()
		if destination.is_finite() and unit.orders.is_empty():
			_game.send_to_rally_point(unit, destination, true, site.side)
		if site.side == 0:
			if promotion:
				_game.notice.emit("精锐兵营已满，军士前往集结点。")
			else:
				_game.notice.emit("驻军已满，军士前往集结点。" if recovery else "训练队列已满，民夫返回牌楼。")
		return
	var kind := unit.kind if recovery else course(site, unit)
	var definition: Dictionary = _game.config.units[kind]
	var duration := float(definition.seconds)
	var cost := {}
	if recovery:
		duration = maxf(RECOVERY_PERIOD * (100.0 - unit.training),
				STAMINA_PERIOD * ceilf((100.0 - unit.stamina) / STAMINA_GAIN))
		unit.hungry = false
	elif promotion:
		cost = definition.cost.duplicate()
	else:
		duration *= (100.0 - unit.training) / 100.0
		cost = fee(definition, unit.training)
	site.queue.append({
		"unit": unit, "kind": kind, "recovery": recovery, "started": recovery,
		"duration": duration, "remaining": duration, "cost": cost,
	})
	unit.clear_orders()
	unit.in_training = true
	unit.interior = site
	unit.select(false)
	unit.hide()


func advance(site: RtsStructure, delta: float) -> void:
	if site.queue.is_empty():
		if (site.drills != null and site.drills.running) or (site.elite_drills != null and site.elite_drills.running):
			_site_effects(site, 0.0, "")
		return
	var head := -1
	var active := ""
	for index in site.queue.size():
		var job := site.queue[index]
		if job.get("recovery", false):
			if job.remaining > 0.0:
				_recover(job, delta)
		elif head < 0:
			head = index
	if head >= 0:
		var job := site.queue[head]
		# Version 1 saved every queued recruit already paid, with no started flag.
		if not job.get("started", true):
			job.started = _game.pay(site.map_index, job.cost)
			if not job.started and not job.get("warned", false) and site.side == 0:
				job.warned = true
				if site.kind == "elite_barracks":
					_game.notice.emit("精锐兵营还差 %d 金，补齐后自动升级。" % (job.cost.gold - _game.treasury))
				else:
					_game.notice.emit("%s资源不足，补齐后自动开训。" % site.data.label)
		if job.get("started", true):
			job.remaining = maxf(0.0, job.remaining - delta)
			if job.remaining <= 0.000001:
				site.queue.remove_at(head)
				var unit: RtsUnit = job.unit
				_convert(unit, job.kind)
				_leave(site, unit, true, true)
				_game.unit_ready.emit(unit)
			else:
				active = job.kind
	_site_effects(site, delta, active)


func _recover(job: Dictionary, delta: float) -> void:
	var unit: RtsUnit = job.unit
	var before: float = job.duration - job.remaining
	job.remaining = maxf(0.0, job.remaining - delta)
	var after: float = job.duration - job.remaining
	var points := floori(after / RECOVERY_PERIOD + 0.000001) - floori(before / RECOVERY_PERIOD + 0.000001)
	var rests := floori(after / STAMINA_PERIOD + 0.000001) - floori(before / STAMINA_PERIOD + 0.000001)
	unit.training = minf(100.0, unit.training + points)
	unit.stamina = minf(100.0, unit.stamina + rests * STAMINA_GAIN)
	if job.remaining < 0.000001:
		unit.training = 100.0
		unit.stamina = 100.0
		job.remaining = 0.0


func _convert(unit: RtsUnit, kind: String) -> void:
	var fraction := unit.health / float(unit.data.hp)
	var retained := maxf(0.0, unit.training - DISMISS_LOSS)
	unit.change_role(kind, _game.config.units[kind])
	# Promotion refills HP and training, but keeps stamina, identity and command.
	if kind not in RtsUnit.ELITES:
		unit.health = maxf(1.0, floorf(fraction * unit.data.hp))
	unit.cooldown = 0.0
	unit.hungry = false
	if kind == "worker":
		unit.training = retained
		unit.commander = null
	elif kind not in RtsUnit.ELITES:
		unit.stamina = 100.0
	if unit.side > 0 and _game.config.has("skirmish"):
		unit.set_team_color(_game.city_color(unit.home_city))


## An unspecified member means all stationed soldiers. Recruits stay in line.
func release(site: RtsStructure, member: RtsUnit = null, dismiss := false) -> bool:
	if _game.paused or _game.finished or not is_instance_valid(site) or site.side != 0 \
			or not site.is_complete() or not site.is_barracks() or site not in _game.structures \
			or (dismiss and member == null):
		return false
	var released := 0
	for job: Dictionary in site.queue.duplicate():
		var unit: RtsUnit = job.unit
		var recovery: bool = job.get("recovery", false)
		if (member == null and not recovery) or (member != null and unit != member):
			continue
		if dismiss:
			if not recovery or unit.kind in RtsUnit.ELITES:
				return false
			_convert(unit, "worker")
		elif not recovery and job.get("started", true):
			# Refund the actual debited resources, including any veteran discount.
			_game.refund(site.map_index, job.cost)
		site.queue.erase(job)
		_leave(site, unit)
		released += 1
	if released > 0:
		refresh_effects(site)
	return released > 0


func _leave(site: RtsStructure, unit: RtsUnit, rally := true, graduated := false) -> void:
	unit.in_training = false
	unit.clear_interior_visual()
	unit.clear_orders()
	var map := _game.maps[site.map_index]
	unit.position = _game._arrival_position(map, site.map_index, _game._spawn_point(site), unit)
	unit.visible = unit.side == 0 or map.can_see(unit.position)
	# Only new graduates follow a promotion order. A discharged worker or a
	# resting soldier should never enter a paid course on release.
	if graduated and site.data.has("trains") and is_instance_valid(site.rally_target):
		var next := site.rally_target as RtsStructure
		if next != null and next.kind == "elite_barracks" and next.is_complete():
			var order := RtsOrder.new(RtsOrder.Kind.TRAIN, site.map_index, next.position, next, course(next, unit))
			if _game.command(unit, order, false, site.side):
				return
	if rally and site.rally.is_finite():
		var point := site.default_rally if is_instance_valid(site.rally_target) else site.rally
		_game.send_to_rally_point(unit, point, true, site.side)


func evacuate(site: RtsStructure) -> void:
	for job in site.queue:
		if site.kind == "elite_barracks" and job.started:
			_game.refund(site.map_index, job.cost)
		if job.unit.alive:
			_leave(site, job.unit, false)
	_site_effects(site, 0.0, "")


func refresh_effects(site: RtsStructure) -> void:
	# The lanterns signal paid training. Recovery alone leaves them dark.
	for job in site.queue:
		if not job.get("recovery", false):
			_site_effects(site, 0.0, job.kind if job.get("started", true) else "")
			return
	_site_effects(site, 0.0, "")


func _site_effects(site: RtsStructure, delta: float, active: String) -> void:
	var seen := site.map_index == _game.active_map and (site.side == 0 or _game.maps[site.map_index].can_see(site.position))
	if site.drills != null:
		site.drills.advance(delta, int(seen and not active.is_empty()))
	if site.elite_drills != null:
		site.elite_drills.advance(delta, active if seen else "")
