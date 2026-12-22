extends SceneTree

const Match := preload("res://scripts/rts/map/multi03_opening.gd")
const Visit := preload("res://scripts/rts/map/merchant_visit.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1


func check_actor(actor: CharacterModel, expected: int) -> void:
	check(actor.action_names().size() == expected, "Action count")
	var stats := actor.measured_stats()
	check(stats.tris <= 7000 and stats.bones >= 21, "Budget and skin")
	check(stats.textures.size() > 0, "Embedded materials")
	for info: Dictionary in actor.meta.actions:
		actor.play(info.name)
		actor.anim.advance(0.0)
		check(actor.current_action == info.name, info.name + " playable")
		check(is_equal_approx(actor.anim.current_animation_length, info.duration), info.name + " duration")
		for item in info.props:
			check(actor.props.has(item) and actor.props[item].visible, info.name + " missing " + item)
		for item in actor.props:
			check(actor.props[item].visible == info.props.has(item), info.name + " visibility " + item)


func _run() -> void:
	var game := Match.new()
	game.mission_file = "res://data/mvp/multi03_buildings.json"
	game.auto_economy = false
	root.add_child(game)
	game.set_physics_process(false)
	var region := game.maps[0]
	var count := game.units.size()
	var market := game.spawn_structure("market", 0, 0, region.cell_center(Vector2i(76, 34)), false)
	check(not market.has_node("MerchantVisit"), "No guests during construction")
	game.economy.work_hp[market] = int(market.data.hp) - 10
	game._tick_structures(game.STEP_SECONDS, true)
	check(market.is_complete() and market.has_node("MerchantVisit"), "Visit on completion")
	var visit := market.get_node("MerchantVisit") as Visit
	check(not visit.visible, "No instant arrival at construction")
	game.elapsed = (Match.Market.WEEK - 1) * game.STEP_SECONDS
	game._advance_step(game.STEP_SECONDS)
	check(visit.visible, "Dispatch at week two")
	check(game.units.size() == count, "Civilian visitors do not use population")
	check(visit.merchant.current_action == "lead_horse" and visit.porter.current_action == "walk", "Approach")
	var origin := visit.merchant.position
	game.advance(0.5)
	check(origin.distance_to(visit.merchant.position) > 0.01, "Guests move towards market")
	game.paused = true
	var frozen := visit.merchant.anim.current_animation_position
	game.advance(0.3)
	check(is_equal_approx(frozen, visit.merchant.anim.current_animation_position), "Pause")
	game.paused = false
	var stock := game.stocks[0]
	var gold := game.treasury
	stock.amounts.wood = 380
	game.exchange.submit(game, market, false, [0, 0, 100, 0, 0, 0])
	check(game.treasury == gold and stock.count("wood") == 380, "No settlement on approach")
	var traded := false
	for i in 170:
		game.advance(0.1)
		traded = traded or visit.merchant.current_action == "trade"
	check(traded, "Early sale plays on arrival")
	check(visit.merchant.current_action == "lead_idle" and visit.porter.current_action == "idle", "Wait for customers")
	stock.amounts.iron = 19
	game.exchange.submit(game, market, false, [0, 0, 0, 100, 0, 0])
	check(visit.merchant.current_action == "lead_idle" and game.treasury == gold + 48, "No trade on shortfall")
	game.exchange.submit(game, market, false, [0, 0, 100, 0, 0, 0])
	game.advance(1.0)
	check(visit.merchant.current_action == "trade" and visit.porter.current_action == "put_down", "Hand over and unload")
	check(visit.merchant.props.Payment.visible and not visit.merchant.props.Parcel.visible, "Merchant pays seller")
	game.exchange.submit(game, market, false, [0, 0, 100, 0, 0, 0])
	check(visit.merchant.anim.current_animation_position < 0.01 and game.treasury == gold + 144, "Repeat sale")
	game.advance(1.1)
	check(visit.porter.current_action == "rest", "Set load down")
	for i in 50:
		game.advance(0.1)
	check(visit.merchant.current_action == "lead_idle" and visit.porter.current_action == "idle", "Recover after sale")
	check_actor(visit.merchant, 9)
	check_actor(visit.porter, 5)
	game.destroy_structure(market)
	await process_frame
	check(not is_instance_valid(visit) and game._visits.is_empty(), "Remove visitors on demolition")
	game.queue_free()
	await process_frame
	print("Merchant visit failures: ", failures)
	quit(1 if failures else 0)
