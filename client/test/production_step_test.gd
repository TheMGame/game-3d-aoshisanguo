extends SceneTree
## Effective job dispatches only. Travel, breaks and changing field rows are
## exercised by facility_play_test, worker_harvest_test and worker_build_test.
const Production := preload("res://scripts/rts/economy/production_step.gd")
const Harvest := preload("res://scripts/rts/map/harvest_step.gd")
var checks := 0
var failures := 0


func check(result: bool, what: String) -> void:
	checks += 1
	if not result:
		failures += 1
		push_error(what)


func _initialize() -> void:
	var worker := RtsUnit.new()
	var field := {"job": "grain"}
	var pen := {"job": "meat"}
	Production.initialize(field)
	Production.initialize(pen)
	for i in 60 * 35:
		Production.farm(worker, field)
	check(not field.ready and field.growth_points == 60 and worker.labor_xp == 60, "Growth 60 is still unripe")
	for i in 34:
		Production.farm(worker, field)
	check(worker.labor_progress == 1020 and not field.ready, "At the threshold wait until next dispatch")
	Production.farm(worker, field)
	check(field.remaining == 100 and field.ready and worker.labor_xp == 61 and worker.labor_progress == 0, "61st increment ripens 100 grain")
	for i in 24 * 35:
		Production.farm(worker, field)
	check(worker.cargo_material == 24 and worker.labor_xp == 85 and field.remaining == 76 and not worker.collecting_plot,
			"First full load leaves 76 grain")
	worker.reset_production()
	worker.cargo_material = 0
	for i in 16 * 35:
		Production.farm(worker, field)
	check(worker.labor_level == 2 and worker.labor_xp == 0 and worker.collecting_plot, "Upgrade on XP 101 while gathering")
	for i in 28:
		Production.farm(worker, field)
	check(worker.labor_progress == 1008 and worker.cargo_material == 16, "Second level earns 36 per growing step")
	Production.farm(worker, field)
	check(worker.labor_progress == 0 and worker.cargo_material == 17, "Surplus from 1008 is lost")
	worker.reset_production()
	worker.cargo_material = 0
	worker.labor_level = 1
	worker.labor_xp = 0
	for i in 34 * 101 - 1:
		Production.farm(worker, pen)
	check(not pen.ready and pen.growth_points == 330 and worker.labor_xp == 0, "Ten per pig growth step, no experience")
	Production.farm(worker, pen)
	check(pen.ready and pen.remaining == 120 and worker.labor_progress == 0, "Ready when growth reaches 340")
	for i in 28:
		Production.farm(worker, pen)
	check(worker.cargo_material == 0 and pen.remaining == 120, "No meat on step 28")
	Production.farm(worker, pen)
	check(worker.cargo_material == 1 and pen.remaining == 119 and worker.labor_xp == 1, "Meat on step 29")
	for i in 23 * 29:
		Production.farm(worker, pen)
	check(worker.cargo_material == 24 and pen.remaining == 96 and not worker.collecting_plot, "First load leaves 96 of 120")
	for level in range(1, 6):
		worker.reset_production()
		worker.labor_level = level
		var steps := 1
		while steps < 1000 and not Production.workshop(worker):
			steps += 1
		check(steps == [801, 668, 573, 501, 446][level-1] and worker.labor_progress == 0, "Workshop level %d" % level)
		for key in ["wood", "iron"]:
			var progress := 0
			var expected: int = [26, 22, 19, 17, 15][level - 1] if key == "wood" else [101, 85, 73, 64, 57][level - 1]
			var count := 0
			for i in 110:
				count += 1
				var result := Harvest.step(key, level, 0, 0, worker.carry_capacity(), 80, progress)
				progress = result.progress
				if result.taken == 1:
					break
			check(count == expected, "%s dispatch count at level %d" % [key, level])
	worker.labor_level = 1
	var stock := RtsStock.new({"grain": 11, "meat": 2})
	check(Production.process_batch(worker, "food", stock) == 8 and stock.count("grain") == 5 and stock.count("meat") == 0,
			"Meat bounds food batch count")
	check(Production.process_batch(worker, "food", stock) == 0 and stock.count("grain") == 5, "No partial material loss")
	check(Production.process_batch(worker, "wine", stock) == 5 and stock.count("grain") == 0, "Short brewing load")
	worker.free()
	print("Production timing: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
