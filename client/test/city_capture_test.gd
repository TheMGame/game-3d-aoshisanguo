extends "res://test/warehouse_test.gd"


func _settings() -> Dictionary:
	return {"tech": 2, "map": 2, "cities": 3, "ai": 2, "fog": false, "terrain_3d": false}


func _check_flags() -> void:
	var flags := game._gate_posts[2].battlements.banners
	check(not flags.is_empty() and flags.all(func(flag):
		return flag.material_override.get_shader_parameter("team") == game.team_color), "Captured city flags use the new owner's color")


func _play() -> void:
	var general := game.units.filter(func(u): return u.side == 0 and u.kind == "general")[0] as RtsUnit
	game.security_officer = general
	game.administration_officer = general
	var court := game.first_building("office", 2, 1)
	var arch := game.first_building("arch", 2, 1)
	var region := game.maps[2]
	var gate := game.city_gate(2)
	var stock := game.stocks[2]
	check(not game.owns_city(2) and not game.owns_city(1), "No building rights on hostile soil or field")
	for u in game.units:
		if u.side == 1 and u.kind != "worker":
			u.position = region.cell_center(region.nearest_open(Vector3(12,0,12), u.position))
	var worker := game.spawn_unit("worker", 1, 2, game._spawn_point(arch))
	var crew := game.spawn_unit("swordsman", 0, 2, game._spawn_point(court))
	var gun := game.spawn_unit("catapult", 0, 2, crew.position + Vector3.RIGHT * 6)
	var strike := RtsOrder.new(RtsOrder.Kind.ATTACK, 2, court.position, court)
	check(game.command(gun, strike), "Artillery can shell a healthy office")
	game.combat._hit(court, court.data.hp * 2.0)
	game.combat._hit(arch, arch.data.hp * 2.0)
	check(not arch.destroyed and arch.health > 0, "Arch survives")
	check(not game.command(gun, strike), "Artillery cannot enter the court")
	game._advance_step(game.STEP_SECONDS)
	check(gun.orders.is_empty() and court.capture == 0, "No remote capture")
	game.combat._hit(court, 100.0)
	check(court.health == float(court.data.hp) * RtsCombat.COURT_THRESHOLD, "Court damage floor")
	check(not game.command(worker, strike, false, 1), "Former owner cannot attack own office")
	court.health += 1.0
	ui._switch(2)
	ui._choose([crew] as Array[RtsUnit], false)
	game.center_camera(court.position)
	await process_frame
	ui._context(game.camera().unproject_position(court.position + Vector3.UP * 3), court.position, 2, false)
	if not check(not crew.orders.is_empty() and crew.orders[0].target == court, "Right-click office"):
		return
	for i in 240:
		game._advance_step(game.STEP_SECONDS)
		if court.capture > 0.0:
			break
	check(court.health == float(court.data.hp) * RtsCombat.COURT_THRESHOLD, "Soldier weakens office")
	if not check(court.capture > 0, "Occupying on contact " + str([crew.position, crew.intent, court.position, crew.orders.size()])):
		return
	crew.clear_orders()
	game._advance_step(game.STEP_SECONDS)
	check(court.capture == 0, "Cancelled order releases the claim")
	var guard := game.spawn_unit("spearman", 1, 2, crew.position)
	check(game.command(crew, RtsOrder.new(RtsOrder.Kind.CAPTURE, 2, court.position, court)), "Explicit occupation")
	game._advance_step(game.STEP_SECONDS)
	check(court.capture == 0, "Nearby soldier contests occupation")
	guard.position = region.cell_center(region.nearest_open(Vector3(8,0,10), guard.position))
	guard.clear_orders()
	arch.queue.append({"kind":"worker","started":false,"progress":0})
	var before := stock.count("wood")
	gate.locked = true
	for i in 420:
		game._advance_step(game.STEP_SECONDS)
		if court.side == 0:
			break
	if not check(game.owns_city(2) and not game.finished, "One remaining enemy"):
		return
	_check_flags()
	check(arch.side == 0 and arch.queue.is_empty() and gate.side == 0 and not gate.locked, "Arch and gate switch control")
	check(worker.side == 0 and worker.home_city == 2 and guard.side == 1, "Workers change sides, defenders do not")
	check(stock.count("wood") == before and game.recruit(arch), "Local stock and recruitment")
	check(game.tax_ledger().any(func(row): return row.item == court), "Court tax entry")
	stock.amounts.food = 200
	crew.home_city = 0
	crew.stamina = 20
	guard.stamina = 20
	# 5F49A1. On day two both sides can lose stamina.
	game.barracks.advance_supply(game.barracks.SUPPLY_STEPS + 3)
	check(crew.stamina > 20 and guard.stamina == 19, "Supply follows local ownership")
	var cart := game.spawn_unit("supply_cart", 0, 2, game._spawn_point(arch))
	cart.home_city = 0
	cart.cargo_food = cart.supply_limit() - 7
	RtsMatch.Siege.load_food(game, cart)
	check(cart.cargo_food == cart.supply_limit() and stock.count("food") == 193, "Resupply cart from captured stores")
	game.commit_tax(39, court)
	var home_morale := game.morale
	var home_order := game.public_order
	court.local_morale = 75
	court.local_order = 63
	game.temples.disasters[2] = {0: 1, 6: 1}
	game.TempleDisasters._city_day(game, court, game.TempleDisasters.PERIOD, func(): return 0, {})
	check(game.city_morale(2) == 50 and court.local_order == 42 and game.morale == home_morale and game.public_order == home_order, "Local disaster settlement")
	check(court.tax_rate == 39 and game.tax_rate != 39, "Separate taxes")
	ui._choose([worker] as Array[RtsUnit], false)
	ui._refresh_text()
	check(not ui.worker_hud.commands.get_node("build").disabled, "Build button unlocked")
	var treasury := game.treasury
	var home_wood := game.stocks[0].count("wood")
	var site_built: RtsStructure
	for z in range(12,100,4):
		for x in range(12,100,4):
			var point := region.cell_center(Vector2i(x,z))
			if game.can_build("warehouse", 2, point):
				site_built = game.build("warehouse", 2, point, [worker] as Array[RtsUnit])
				if site_built != null:
					break
		if site_built != null:
			break
	if not check(site_built != null, "New warehouse in captured city"):
		return
	var cost: Dictionary = site_built.data.cost
	check(stock.count("wood") == before - cost.wood and game.treasury == treasury - cost.gold and game.stocks[0].count("wood") == home_wood, "Local wood and shared treasury")
	var fraction := 1.0 - site_built.progress
	game.cancel_structure(site_built)
	check(stock.count("wood") == before - cost.wood + floori(cost.wood * fraction) and game.treasury == treasury - cost.gold + floori(cost.gold * fraction), "Refund to original accounts")
	if not await _reload():
		return
	check(game.owns_city(2) and game.city_gate(2).side == 0 and game.first_building("arch", 2, 0) != null, "Restore city")
	check(game.first_building("office", 2, 0).tax_rate == 39 and game.worker_count(0, 2) > 0, "Restore population and taxes")
	check(game.city_morale(2) == 50 and game.first_building("office", 2, 0).local_order == 42, "Restore local morale and order")
	_check_flags()
	check(game.appointed(RtsMatch.Office.SECURITY) != null and game.security_officer == game.administration_officer, "Restore both officer assignments")
	check(game.city_color(2) == game.team_color and game.city_color(3) == game.faction_color(2), "Ownership colors after reload")
	for site in game.structures:
		if site.kind == "village":
			game.set_village_owner(site, 2)
	game.elapsed = 2.0 * game.config.opponent_scout_seconds
	game.opponents._campaign(game, 3, game.opponents.cities[3], false)
	var marching := 0
	for unit in game.units:
		if unit.side == 2 and unit.map_index == 3 and not unit.orders.is_empty() and unit.orders[0].map_index == 0:
			marching += 1
	check(marching >= 3, "Idle home troops march directly against player after securing villages")
	var post := game._gate_posts[0]
	# Follow the actual sortie through both map transitions without teleporting troops.
	for step in 9000:
		if step % 312 == 52:
			game.opponents._campaign(game, 3, game.opponents.cities[3], false)
		game._advance_step(game.STEP_SECONDS)
		if post.gate.health < post.gate.MAX_HEALTH:
			break
	check(post.gate.health < post.gate.MAX_HEALTH, "Home army reaches and damages the player gate")
	var enemy := game.spawn_unit("swordsman", 2, 1, post.outside)
	check(game.opponents._siege(game, enemy, 0) and enemy.orders[0].map_index == 0, "AI enters hostile city from field")
	game._advance_step(game.STEP_SECONDS)
	check(enemy.map_index == 0, "AI crosses city boundary")
	enemy.clear_orders()
	check(game.opponents._siege(game, enemy, 0) and enemy.orders[0].target == post.gate, "AI attacks closed gate")
	enemy.clear_orders()
	game.damage_gate(0, 1000000)
	enemy.position = game._spawn_point(game.home)
	game.spawn_unit("swordsman", 0, 0, enemy.position)
	check(game.opponents._siege(game, enemy, 0) and enemy.orders[0].target is RtsUnit, "AI clears defending troops")
	enemy.clear_orders()
	for u in game.units:
		if u.side == 0 and u.map_index == 0 and RtsCombat.can_take_village(u):
			u.position = post.land_entry
	check(game.opponents._siege(game, enemy, 0) and enemy.orders[0].target == game.home, "AI targets office after breach")
	game.take_city(game.first_building("office", 3, 2), 0)
	check(game.finished, "Victory when final hostile court falls")
