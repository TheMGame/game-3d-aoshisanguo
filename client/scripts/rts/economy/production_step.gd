extends RefCounted
const Disasters := preload("res://scripts/rts/economy/temple_disasters.gd")
## The worker owns the current sub-step. A plot owns its growth and stock.

const GRAIN_MATURE := 61 # 428850 compares growth > 60
const PIG_MATURE := 340 # 4276d0 compares growth >= 340
const MILL_THRESHOLD := 32000
const FIELD_WORK_STEPS := 202 # First pose + previous counter values 0 through 200.


static func initialize(plot: Dictionary) -> void:
	plot.growth_points = 0
	plot.ready = false
	plot.remaining = 0
	plot.capacity = 100 if plot.job == "grain" else 120
	plot.retire_at = -1.0


static func maturity(plot: Dictionary) -> float:
	if plot.ready:
		return 1.0
	return float(plot.growth_points) / (GRAIN_MATURE if plot.job == "grain" else PIG_MATURE)


static func _progress(worker: RtsUnit, rate: int, threshold: int) -> bool:
	if worker.labor_progress < threshold:
		worker.labor_progress += rate
		return false
	worker.labor_progress = 0
	return true


# Return true only on a growth increment or a unit of harvested produce.
static func farm(worker: RtsUnit, plot: Dictionary, multiplier := 1, disasters := {}) -> bool:
	var grain: bool = plot.job == "grain"
	var rate := (worker.labor_level + 4) * (6 if grain else 2)
	if not grain and plot.ready:
		if not _progress(worker, 1, 28):
			return false
	elif not _progress(worker, rate, 1000):
		return false
	if not plot.ready:
		plot.growth_points += 1 if grain else 10
		if grain:
			worker.gain_labor(1)
		if plot.growth_points >= (GRAIN_MATURE if grain else PIG_MATURE):
			# 428850/4276d0 determine yield on maturity. Research completed
			# after that point cannot refill a partially harvested plot.
			plot.capacity = (100 + worker.worker_modifier(3)) if grain else (120 + worker.worker_modifier(4))
			plot.capacity = Disasters.yield_after_losses(plot.capacity * multiplier, grain, disasters)
			plot.ready = true
			plot.remaining = plot.capacity
			plot.growth_points = 0
	else:
		plot.remaining -= 1
		worker.material_kind = plot.job
		worker.cargo_material += 1
		worker.gain_labor(1)
		worker.collecting_plot = plot.remaining > 0 and worker.cargo_material < worker.carry_capacity()
	return true


static func workshop(worker: RtsUnit, multiplier := 1) -> bool:
	# 444a60 applies the speed percentage to the increment before division.
	@warning_ignore("integer_division")
	var rate := (worker.labor_level + 4) * 8 * (100 + worker.worker_modifier(5)) / 100
	return _progress(worker, rate * multiplier, MILL_THRESHOLD)


static func process_batch(worker: RtsUnit, job: String, stock: RtsStock) -> int:
	var capacity := worker.carry_capacity()
	if job == "food":
		var batches := mini(floori(mini(capacity >> 1, stock.count("grain")) / 3.0), stock.count("meat"))
		stock.pay({"grain": 3 * batches, "meat": batches})
		return 4 * batches
	var wine := mini(capacity, stock.count("grain"))
	stock.add("grain", -wine)
	return wine
