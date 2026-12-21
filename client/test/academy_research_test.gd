extends SceneTree
## Godot --headless --path client -s res://test/academy_research_test.gd
const Research := preload("res://scripts/rts/economy/academy_research.gd")
const STEP := Research.STEP
var failures := 0
var checks := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		push_error(message)
		failures += 1


func make_academy() -> RtsStructure:
	var item := RtsStructure.new()
	item.kind = "academy"
	item.progress = 1
	return item


func families(research: Research) -> Array:
	return research.options().map(func(project): return project.family)


func _initialize() -> void:
	var game := RtsMatch.new()
	game.stocks[0] = RtsStock.new({"wood": 10000, "iron": 10000})
	var a := make_academy()
	var b := make_academy()
	var general := RtsUnit.new()
	general.kind = "general"
	general.data = {"label": "郭嘉", "intelligence": 99, "strength": 24, "leadership": 95, "loyalty": 99}
	var lab := Research.new(game)
	check(families(lab) == [0, 1, 12, 16, 17, 23, 24], "Opening choices, in family order")
	check(lab.options()[0].label == "斗鸡" and lab.options()[0].cost == {"gold": 40, "wood": 180},
			"Ordinary starting quote")
	check(not lab.start(a, 0) and game.stocks[0].count("wood") == 10000, "Insufficient gold cannot consume materials")
	game.treasury = 10000
	a.progress = 0.9
	check(not lab.start(a, 0), "No research before completion")
	a.progress = 1.0
	check(not lab.start(a, 2) and not lab.start(a, -1), "No early research or upgrade")
	check(lab.start(a, 0) and game.treasury == 9960 and game.stocks[0].count("wood") == 9820, "Pay once at start")
	check(not lab.start(b, 0) and not lab.start(a, 1) and 0 not in families(lab), "One academy per project, one project per academy")
	check(lab.start(b, 1) and game.stocks[0].count("iron") == 9990, "Parallel, different projects")
	game.paused = true
	lab.advance(5.0)
	check(lab.current(a).elapsed_ticks == 0 and not lab.cancel(a), "Pause freezes research")
	game.paused = false
	lab.advance(299 * STEP)
	check(lab.completed_count() == 0 and lab.current(a).progress < 1, "299 of 300 ticks")
	check(lab.cancel(b) and game.treasury == 9960 and game.stocks[0].count("iron") == 10000, "Refund after partial work")
	lab.advance(STEP)
	check(lab.completed_count() == 1 and lab.current(a).is_empty() and 2 not in families(lab), "One prerequisite is insufficient")
	check(lab.start(a, 1), "Restart after cancellation")
	lab.advance(300 * STEP)
	check(lab.modifier(1) == 6 and 2 in families(lab) and 3 in families(lab), "Both farming branches open")
	check(lab.start(a, 2) and lab.start(b, 3), "Both unlocked projects can run")
	lab.advance(400 * STEP)
	check(lab.tier_count() == 4 and lab.can_upgrade(), "Four completions allow upgrade")
	var money := game.treasury
	check(lab.start(a, -1) and game.treasury == money - 200 and not lab.start(b, -1), "Single shared upgrade for 200 gold")
	lab.advance(1999 * STEP)
	check(lab.level == 0 and lab.cancel(a) and game.treasury == money and lab.can_upgrade(), "Cancel just before upgrade")
	check(lab.start(b, -1), "Upgrade again")
	lab.advance(2000 * STEP)
	check(lab.level == 1 and lab.tier_count() == 0 and lab.completed_count() == 4, "Level separates completed and tier counts")
	check(lab.start(a, 4), "Unfinished lower level projects stay available")
	a.destroyed = true
	lab.advance(STEP)
	check(lab.current(a).is_empty() and 4 in families(lab), "Losing an academy clears its reservation")
	a.destroyed = false
	lab = Research.new(game, 1)
	check(lab.completed_count() == 22 and lab.modifier(1) == 6 and lab.options().is_empty(), "Intermediate start and officer gate")
	lab.officer = general
	check(lab.officer_rating() == 85, "Officer score combines three attributes and loyalty")
	general.data.loyalty = 0
	check(lab.officer_rating() == 0, "Zero loyalty is not a missing value")
	general.data.loyalty = 99
	check(lab.has_officer() and lab.start(a, 1), "Appointed general opens advanced projects")
	lab.advance(300 * STEP)
	check(lab.modifier(1) == 12, "Second carry bonus stacks")
	general.alive = false
	lab.advance(STEP)
	check(lab.options().is_empty() and not lab.has_officer(), "Death closes the advanced list")
	general.alive = true
	lab.officer = general
	for i in 3:
		var task: Dictionary = lab.options()[0]
		check(lab.start(a, task.family), "Take the next intermediate project")
		lab.advance(STEP * task.ticks)
	money = game.treasury
	check(lab.can_upgrade() and lab.start(a, -1) and game.treasury == money - 600, "Second upgrade costs 600")
	lab.officer = null
	lab.advance(STEP * 2000)
	check(lab.level == 2 and not lab.can_upgrade(), "Top level reached")
	lab = Research.new(game, 2)
	lab.officer = general
	check(lab.completed_count() == 47 and lab.modifier(1) == 12, "Advanced start")
	for i in 23:
		var options := lab.options()
		if options.is_empty():
			break
		var task: Dictionary = options[0]
		check(lab.start(a, task.family), "Reach advanced project " + task.label)
		lab.advance(STEP * task.ticks)
	check(lab.completed_count() == 70 and lab.modifier(1) == 18 and lab.options().is_empty() and not lab.can_upgrade(),
			"All 70 real slots complete, no phantom choices")
	for item in lab.completed_projects():
		var entry := lab.describe(item)
		check(entry.name == item.label and not entry.effect.is_empty() and not entry.description.is_empty()
				and ResourceLoader.exists("res://ui/assets/academy/topic_%02d.png" % lab.topic_id(item)),
				"Original name, facts, history and icon for " + item.label)
	game.player_name = "刘备"
	lab = Research.new(game)
	check(lab.options()[0].cost == {"gold": 26, "wood": 120}, "Faction quote truncates the discount")
	a.free()
	b.free()
	general.free()
	game.free()
	print("Academy research: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)
