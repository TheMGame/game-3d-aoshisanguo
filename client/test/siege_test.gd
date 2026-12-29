extends "res://test/arsenal_production_test.gd"

const Ops := RtsMatch.Siege


func _preview(key: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/arm_" + key + ".png")


func _vehicle(kind: String) -> RtsUnit:
	for u in game.units:
		if u.kind == kind and u.side == 0:
			return u
	return null


func _passenger(cart: RtsUnit) -> RtsUnit:
	var soldier := game.spawn_unit("swordsman", 0, cart.map_index, cart.position)
	check(game.command(soldier, RtsOrder.new(RtsOrder.Kind.BOARD, cart.map_index, cart.position, cart)), "Board " + cart.kind)
	for i in 150:
		if soldier.orders.is_empty():
			break
		game._advance_step(game.STEP_SECONDS)
	return soldier


func _play() -> void:
	for entry in [["farm", Vector2i(75, 38)], ["workshop", Vector2i(78, 22)], ["academy", Vector2i(51, 35)]]:
		if not check(_place(entry[0], entry[1]) != null, "Place " + str(entry[0])):
			return
	site = _place("arsenal", Vector2i(96, 20))
	var worker := game.spawn_unit("worker", 0, 0, game._spawn_point(site))
	ui._choose([worker] as Array[RtsUnit], false)
	await process_frame
	ui._context(game.camera().unproject_position(site.position), site.position, 0, false)
	for i in 400:
		game._advance_step(game.STEP_SECONDS)
		if worker.indoors:
			break
	ui._refresh_text()
	await process_frame
	for kind: String in Arsenal.TYPES:
		var button := _button("制造" + game.config.units[kind].label)
		check(button != null and button.icon != null and button.disabled == (Arsenal.TYPES[kind][1] >= 0), "Basic availability " + kind)
		var spec: Array = Arsenal.TYPES[kind]
		if spec[1] >= 0:
			game.research._complete({"family": spec[1], "slot": spec[2]})
	game.research.revision += 1
	for key in ["wood", "iron", "food"]:
		game.stocks[0].amounts[key] = FUNDS
	game.treasury = FUNDS
	ui._refresh_text()
	for kind: String in Arsenal.TYPES:
		await process_frame
		_click(_button("制造" + game.config.units[kind].label))
		if not check(not site.queue.is_empty() and site.queue.back().kind == kind, "Click " + kind):
			return
	await _preview("menu")
	check(site.queue.size() == 7 and game.stocks[0].count("wood") == FUNDS - 150, "Mixed queue pays only first")
	if not await _resume():
		return
	for kind: String in Arsenal.TYPES:
		Arsenal.advance(game, site, 50)
		var cart := _vehicle(kind)
		if not check(cart != null and cart._model.get_child_count() > 0, "Produce " + kind):
			return
		cart.clear_orders()
		ui._choose([cart] as Array[RtsUnit], false)
		ui._refresh_text()
		await process_frame
	check(site.queue.is_empty(), "All delivered")
	var supply := _vehicle("supply_cart")
	check(supply.cargo_food == 150, "Supply starts loaded")
	check(supply.supply_limit() == 400, "50ABB5 sets food and wine limits independently")
	game.research._complete({"family": 22, "slot": 0})
	Ops.load_food(game, supply)
	check(supply.supply_limit() == 500 and supply.cargo_food == 500, "Wooden ox increases capacity by 100")
	ui._choose([supply] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	game.stocks[0].amounts.wine = 437
	var load_wine := _button("装酒")
	if not check(load_wine != null and load_wine.icon != null, "Load wine command and icon"):
		return
	_click(load_wine)
	check(supply.cargo_wine == 437 and game.stocks[0].count("wine") == 0, "Load available city wine")
	_click(_button("扎营"))
	check(supply.deployed and supply._model.tent.visible, "Camp button and tent")
	check(supply.supply_limit() == 500 and supply.cargo_food == 500 and supply.cargo_wine == 437,
			"4E92D7 sets the same research-adjusted camp capacity, retaining actual cargo")
	var guest := await _passenger(supply)
	guest.stamina = 20
	guest.home_city = 1
	game.barracks.advance_supply(3)
	check(guest.stamina == 25 and supply.cargo_food == 500, "Camp readiness precedes ration debit")
	game.barracks.advance_supply(11)
	check(guest.stamina > 20 and supply.cargo_food == 499, "Field rations")
	Ops.deploy(game, supply)
	check(guest.aboard == null and guest.visible, "Break camp")
	check(supply.cargo_food == 499 and supply.cargo_wine == 437, "Packing preserves partial stocks, no refill")
	var kite := _vehicle("kite_cart")
	var rider := await _passenger(kite)
	check(rider.aboard == kite and rider.indoors, "Kite passenger")
	var home := kite.position
	var travel := RtsOrder.new(RtsOrder.Kind.MOVE, 1, game.passages.links[0].exit)
	game._cross_gate(kite, travel, 1, travel.point)
	check(rider.map_index == 1 and rider.get_parent() == game.maps[1], "Passengers travel with vehicle")
	game._cross_gate(kite, travel, 0, home)
	var lantern := _vehicle("lantern_cart")
	var goal := guest.position
	check(Ops.launch(game, kite, goal), "Launch kite")
	ui._choose([lantern] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	_click(_button("放飞孔明灯"))
	check(ui.order_mode == "sortie", "Lantern target mode")
	ui._use_mode(game.camera().unproject_position(goal), false)
	check(lantern.flight > 0 and ui.order_mode.is_empty(), "Launch lantern")
	Ops.advance(game, lantern, 0.4)
	Ops.advance(game, kite, 0.4)
	if not await _resume():
		return
	kite = _vehicle("kite_cart")
	lantern = _vehicle("lantern_cart")
	if not check(kite.flight > 0 and kite.passengers.size() == 1 and lantern.flight > 0, "Restore sorties"):
		return
	rider = kite.passengers[0]
	Ops.advance(game, kite, 30)
	Ops.advance(game, lantern, 30)
	check(rider.visible and rider.aboard == null and rider.position.distance_to(goal) < 5, "Kite landing")
	check(lantern.flight == 0, "Lantern end")
	for kind in ["catapult", "thunder_cart"]:
		var gun := _vehicle(kind)
		var target := game.spawn_unit("swordsman", 1, 0, gun.position + Vector3.RIGHT * 7)
		var hp := target.health
		game.combat._attack(gun, target, target.position, 0.024)
		check(game.combat._arrows.back().stone and game.combat._arrows.back().rise > 0 and target.health == hp, "Projectile " + kind)
		game.combat.tick_arrows(1.0)
		check(target.health < hp, "Impact " + kind)
	var gun := _vehicle("catapult")
	var siege_order := RtsOrder.new(RtsOrder.Kind.ATTACK, 0, site.position, site)
	check(not game.command(gun, siege_order), "Reject friendly fire")
	site.side = 1
	check(game.command(gun, siege_order), "Siege enemy building")
	var before := site.health
	for step in 160:
		game._tick_unit(gun, game.STEP_SECONDS)
		game.combat.tick_arrows(game.STEP_SECONDS)
		if site.health < before:
			break
	check(site.health < before, "Stone damaged a building")
	site.side = 0
	gun.clear_orders()
	var ladder := _vehicle("ladder")
	Ops.deploy(game, ladder)
	check(not ladder.deployed, "Cannot scale home wall")
	for index in game._gate_posts:
		var post = game._gate_posts[index]
		if post.gate.side == 0 or post.battlements.wings.is_empty():
			continue
		var region := game.maps[index]
		var wing = post.battlements.wings[0]
		for offset in range(2, int(wing.walk.get_baked_length())):
			for side in [-1, 1]:
				var cell := region.world_to_cell(wing.point(offset) + wing.outward(offset) * side * 3.5)
				if not region.is_open(cell) or not post.wall.is_exterior(region.cell_center(cell)):
					continue
				var engine := game.spawn_unit("ladder", 0, index, region.cell_center(cell))
				Ops.deploy(game, engine)
				if engine.deployed:
					var climber := await _passenger(engine)
					check(climber.on_wall(), "Climb enemy wall")
					return
	check(false, "Find enemy wall")
