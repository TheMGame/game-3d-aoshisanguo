extends SceneTree
## Exercise the actual academy table and job completion with a city worker.
const Production := preload("res://scripts/rts/economy/production_step.gd")
const Research := preload("res://scripts/rts/economy/academy_research.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func complete_worker_projects(research: Research, academy: RtsStructure) -> void:
	for family in 6:
		var started := research.start(academy, family)
		check(started, "Start worker research family %d" % family)
		if started:
			research.advance(research.current(academy).ticks * Research.STEP)


func _run() -> void:
	var game := RtsMatch.new()
	game.treasury = 10000
	game.stocks[0] = RtsStock.new({"wood": 10000, "iron": 10000})
	var academy := RtsStructure.new()
	academy.kind = "academy"
	academy.progress = 1
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/multi03_buildings.json")).units.worker
	stats.worker_hud = true
	stats.speed = 3
	var worker := RtsUnit.new()
	root.add_child(worker)
	worker.configure("worker", 0, 0, stats)
	var research := Research.new(game)
	worker.research = research
	worker.health = 124.0
	var field := {"job": "grain"}
	var pen := {"job": "meat"}
	Production.initialize(field)
	Production.initialize(pen)
	check(worker.pace() == 3 and worker.carry_capacity() == 24 and worker.data.hp == 250, "Baseline worker")
	complete_worker_projects(research, academy)
	worker.refresh_research()
	check(worker.data.hp == 290 and worker.health == 143.0 and stats.hp == 250, "Refresh wounded worker without changing shared stats")
	worker.refresh_research()
	check(worker.health == 143.0 and worker.pace() == 4 and worker.walk_pixels(false, 32.0) == 2, "Idempotent refresh and improved movement")
	worker.cargo_material = 1
	check(worker.pace() == 3 and worker.carry_capacity() == 30, "Loaded movement and carrying capacity")
	worker.cargo_material = 0
	for i in 61 * 35:
		Production.farm(worker, field)
	check(field.ready and field.capacity == 130 and field.remaining == 130, "First grain technology applies to the ripening field")
	worker.reset_production()
	for i in 34 * 101:
		Production.farm(worker, pen)
	check(pen.ready and pen.capacity == 160 and pen.remaining == 160, "First meat technology applies to the ripening pen")
	worker.reset_production()
	for i in 667:
		Production.workshop(worker)
	check(worker.labor_progress == 32016 and Production.workshop(worker), "Mill completes at tick 668 with 20 percent research")
	worker.labor_level = 2
	Production.workshop(worker)
	check(worker.labor_progress == 57, "Mill truncates the scaled increment before accumulation")
	worker.reset_production()
	var officer := RtsUnit.new()
	officer.kind = "general"
	research = Research.new(game, 2)
	research.officer = officer
	worker.research = research
	complete_worker_projects(research, academy)
	for i in 29:
		Production.farm(worker, field)
	check(field.capacity == 130 and field.remaining == 129, "Later technology does not refill a mature field")
	var recruit := RtsUnit.new()
	root.add_child(recruit)
	recruit.research = research
	recruit.configure("worker", 0, 0, stats)
	check(recruit.data.hp == 350 and recruit.health == 350 and recruit.pace() == 6 and recruit.carry_capacity() == 42,
			"Recruit starts with cumulative movement, carrying capacity and health")
	recruit.change_role("swordsman", stats)
	check(recruit.pace() == 3 and recruit.data.hp == 250, "Training drops worker modifiers")
	recruit.free()
	worker.free()
	officer.free()
	academy.free()
	game.free()
	print("Worker research: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
