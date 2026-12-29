extends "res://test/market_test.gd"
## Interrupted construction and per-city consequences of a hostile act.


func _play() -> void:
	var house := _place("house", Vector2i(66, 40), false)
	if not check(house != null, "House foundation"):
		return
	house.health = float(house.data.hp) * 0.7
	house.progress = 0.7
	house._update_visuals()
	check(house.construction_stage() == 2, "Third stage before attack")
	game.combat._hit(house, float(house.data.hp) * 0.1, false, 1)
	check(is_equal_approx(house.progress, 0.6) and house.construction_stage() == 1
			and house._frame.scene_file_path.ends_with("house_stage_1.glb"), "Hit immediately changes the visible frame")
	if not check(_place("farm", Vector2i(75, 38)) != null and _place("workshop", Vector2i(78, 22)) != null,
			"Market prerequisites"):
		return
	site = _place("market", Vector2i(96, 20))
	if not check(site != null, "Place market"):
		return
	game.combat._hit(site, 30.0, false, 1)
	check(site.is_complete(), "Damage never turns a finished building back into a foundation")
	var town := game.first_building("office", 2, -1)
	var neutral := game.first_building("office", 3, -1)
	town.side = 0
	town.local_morale = 99
	game.morale = 80
	game.elapsed = Market.WEEK * game.STEP_SECONDS
	game.exchange.dispatch(game, Market.WEEK)
	var visit = game._visits[site]
	for i in 500:
		if visit.present():
			break
		visit.step(game.STEP_SECONDS)
	var shooter := game.units[6]
	game.combat._hit(visit, 100000, false, shooter.side, visit.location(), shooter.kind, shooter)
	check(game.morale == 54 and town.local_morale == 66, "Penalty applies to both attacker cities")
	check(game.home.merchant_block_until == 107 * Market.DAY and town.merchant_block_until == 107 * Market.DAY
			and neutral.merchant_block_until == 0, "Only cities owned at the attack are blocked")
	neutral.side = 0
	check(game.exchange.days_to_dispatch(game, 3) < game.exchange.days_to_dispatch(game, 2),
			"Newly acquired cities do not share a global timer")
	if not await _resume():
		return
	town = game.first_building("office", 2, 0)
	check(town.local_morale == 66 and town.merchant_block_until == 107 * Market.DAY
			and game.first_building("office", 3, 0).merchant_block_until == 0, "Per-city penalties survive save/load")
	var data := Snapshot.new().capture(ui)
	for row in data.structures:
		if row.kind == "house":
			check(is_equal_approx(row.progress, 0.6), "Damaged construction survives save/load")
		row.erase("merchant_block_until")
	data.avoided_until = 107 * Market.DAY
	check(Snapshot.valid(data) and Snapshot.new().restore(ui, data)
			and game.first_building("office", 3, 0).merchant_block_until == 107 * Market.DAY,
			"Legacy timers migrate to previously owned cities")
