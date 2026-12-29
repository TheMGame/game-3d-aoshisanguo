extends SceneTree
## Godot --headless --path client --script res://test/skirmish_supply_test.gd

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Siege := RtsMatch.Siege
var game: Opening
var ui: Control
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1
	return ok


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "cities": 3, "ai": 2, "terrain_3d": false}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	_test_city()
	_test_condition_and_save()
	_test_camp()
	_test_capacity()
	_test_carriers()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Skirmish supply: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _test_city() -> void:
	var hero := game.units[5]
	var local := game.stocks[0]
	local.amounts.food = 50
	local.amounts.wine = 1
	hero.health -= 3
	check(hero.kind == "general" and hero.stamina_limit() == 150, "Level one general has 150 stamina")
	check(hero.spend_stamina(130) and hero.stamina_points() == 20, "Actual point cost survives normalized storage")
	check(not hero.spend_stamina(21) and not hero.spend_stamina(-1) and hero.stamina_points() == 20,
			"Rejected costs cannot alter stamina")
	game._advance_step(game.STEP_SECONDS)
	check(local.count("food") == 46, "One general and three regulars consume four rations even at full stamina")
	game._advance_step(game.STEP_SECONDS)
	check(hero.stamina_points() == 20, "No early stamina increase")
	game._advance_step(game.STEP_SECONDS)
	check(hero.stamina_points() == 25 and local.count("food") == 46, "Recovery does not debit a second ration")
	game.barracks.advance_supply(52)
	check(hero.health == hero.data.hp - 3, "No early city treatment")
	game.barracks.advance_supply(53)
	check(hero.health == hero.data.hp and local.count("wine") == 0, "Wine treatment caps at maximum HP")
	local.amounts.wine = 1
	game.barracks.advance_supply(178)
	check(local.count("wine") == 1, "No wine spent for healthy units")
	hero.restore_combat(9, 120)
	hero.health = 7
	game.barracks.advance_supply(78)
	check(hero.health == 10 and hero.stamina_limit() == 310, "Level nine passive healing and stamina limit")


func _test_condition_and_save() -> void:
	var hero := game.units[5]
	var spear := game.units[6]
	game.stocks[0].amounts.food = 0
	hero.change_stamina(20 - hero.stamina_points())
	spear.stamina = 20
	game.units[7].stamina = 19
	game.units[8].stamina = 21
	game.barracks.advance_supply(3)
	check(hero.stamina_points() == 19 and hero.hungry, "General shortage uses points, not percentages")
	check(spear.stamina == 19 and game.units[7].stamina == 18 and game.units[8].stamina == 20, "19/20/21 boundary")
	game.barracks.advance_supply(210)
	check(spear.combat_condition == 50 and game.combat._damage(spear, game.home) == 22, "No early attack penalty")
	spear.combat_condition = 40
	game.elapsed = 210 * game.STEP_SECONDS
	var state := Snapshot.new().capture(ui)
	if not check(Snapshot.valid(state), "Snapshot between ration check and condition tick"):
		return
	state.units[6].combat_condition = 101
	check(not Snapshot.valid(state), "Reject out-of-range condition")
	state.units[6].combat_condition = 40
	state.units[7].erase("combat_condition")
	state.units[7].erase("lacks_rations")
	if not check(Snapshot.new().restore(ui, state), "Restore new and legacy unit fields"):
		return
	spear = game.units[6]
	check(spear.lacks_rations and spear.combat_condition == 40 and game.units[7].combat_condition == 50,
			"Condition survives load and older units receive defaults")
	game._advance_step(game.STEP_SECONDS)
	check(spear.combat_condition == 39 and spear.training == 100 and game.combat._damage(spear, game.home) == 21,
			"20 + floor(5 * 39 / 100) = 21 without lowering training")
	check(game.units[5].combat_condition == 49 and game.units[7].combat_condition == 49 \
			and game.units[8].combat_condition == 50, "Only units under 20 points lose condition")
	for day in range(1, 61):
		game.barracks.advance_supply(312 * day + 3)
		game.barracks.advance_supply(312 * day + 211)
	check(spear.combat_condition == 0 and spear.stamina == 0 and spear.training == 100 \
			and game.combat._damage(spear, game.home) == 20, "Long shortage reaches the low end, never below zero")
	game.stocks[0].amounts.food = 20
	game.barracks.advance_supply(312 * 61 + 3)
	check(spear.stamina == 5 and not spear.hungry and spear.combat_condition == 0, "Food restores stamina only")


func _test_camp() -> void:
	var cart := game.spawn_unit("supply_cart", 0, 0, game.units[6].position)
	Siege.deploy(game, cart)
	cart.cargo_food = 50
	cart.cargo_wine = 50
	var guest := game.spawn_unit("spearman", 0, 0, cart.position)
	guest.position = cart.position
	Siege.board(game, guest, cart, game.STEP_SECONDS)
	if not check(guest.aboard == cart, "Deploy and board"):
		return
	guest.stamina = 30
	guest.health = 20
	for step in range(1, 212):
		game.barracks.advance_supply(step)
		if step == 3:
			check(guest.stamina == 35 and cart.cargo_food == 50, "Step 3 checks supply")
		if step == 11:
			check(cart.cargo_food == 49, "Step 11 takes a field ration")
		if step == 85:
			check(guest.health == 20 and cart.cargo_wine == 50, "No early camp treatment")
		if step == 86:
			check(guest.health == 24 and cart.cargo_wine == 49, "Step 86 consumes wine and heals four")
	check(guest.health == 28 and guest.stamina == 35 and cart.cargo_food == 49 and cart.cargo_wine == 48,
			"Step 211 matches the isolated camp trace")
	cart.cargo_food = 0
	game.barracks.advance_supply(315)
	game.barracks.advance_supply(336)
	check(guest.health == 32 and guest.stamina == 34 and guest.lacks_rations, "Wine treatment independent of food")
	cart.cargo_wine = 0
	game.barracks.advance_supply(461)
	check(guest.health == 32 and cart.cargo_wine == 0, "An empty camp cannot borrow city wine")


func _test_capacity() -> void:
	var hero := game.units[5]
	var cart := game.spawn_unit("supply_cart", 0, 0, hero.position)
	var stock := game.stocks[0]
	stock.amounts.food = 450
	stock.amounts.wine = 352
	Siege.load_food(game, cart)
	Siege.load_wine(game, cart)
	check(cart.supply_limit() == 400 and cart.cargo_food == 400 and cart.cargo_wine == 352
			and stock.count("food") == 50 and stock.count("wine") == 0, "Separate food and wine payments")
	cart.health = 150
	Siege.deploy(game, cart)
	check(cart.health == 1000 and cart.data.hp == 2000, "Half-damaged cart becomes a half-damaged camp")
	hero.position = cart.position
	check(game.command(hero, RtsOrder.new(RtsOrder.Kind.BOARD, 0, cart.position, cart)), "General can enter camp")
	Siege.board(game, hero, cart, game.STEP_SECONDS)
	check(hero.aboard == cart and cart.cargo_food == 400 and cart.cargo_wine == 352, "No refill on deployment")
	for i in 22:
		var guard := game.spawn_unit("spearman", 0, 0, cart.position)
		guard.position = cart.position
		Siege.board(game, guard, cart, game.STEP_SECONDS)
	check(cart.passengers.size() == 23 and not Siege.accepts(game.units[7], cart), "Reject the 24th guest")
	var index := game.units.find(cart)
	var state := Snapshot.new().capture(ui)
	if not check(Snapshot.valid(state) and Snapshot.new().restore(ui, state), "Load occupied camp"):
		return
	cart = game.units[index]
	check(cart.deployed and cart.passengers.size() == 23 and game.units[5].aboard == cart,
			"General and all 22 troops remain inside")
	check(cart.health == 1000 and cart.data.hp == 2000, "Save uses camp HP while deployed")
	game.barracks.advance_supply(11)
	check(cart.cargo_food == 377 and cart.cargo_wine == 352, "One ration for every guest")
	Siege.deploy(game, cart)
	check(not cart.deployed and cart.passengers.is_empty() and game.units[5].on_ground()
			and cart.cargo_food == 377 and cart.cargo_wine == 352, "Packing retains exact cargo and unloads the squad")
	check(cart.health == 150 and cart.data.hp == 300, "Packing restores cart maximum including pre-deployment damage")
	for slot in 3:
		game.research._complete({"family": 22, "slot": slot})
		check(cart.supply_limit() == 500 + slot * 100, "Supply research slot %d" % slot)
		Siege.deploy(game, cart)
		check(cart.supply_limit() == 500 + slot * 100 and cart.cargo_wine == 352, "Matching capacity after conversion")
	cart.cargo_food = 701
	Siege.deploy(game, cart)
	check(cart.cargo_food == 700 and cart.cargo_wine == 352, "Clamp only the over-capacity stock")


func _test_carriers() -> void:
	var guest := game.units[6]
	var ship := game.spawn_unit("reed_ship", 0, 0, guest.position)
	guest.aboard = ship
	guest.stamina = 40
	game.barracks.advance_supply(3)
	check(guest.stamina == 39 and guest.lacks_rations, "A ship is not a deployed supply cart")
	var opponent := game.spawn_unit("swordsman", 1, 0, guest.position)
	opponent.stamina = 25
	game.barracks.advance_supply(3)
	check(opponent.stamina == 25 and opponent.lacks_rations, "Computer faction skips odd-day loss")
	game.barracks.advance_supply(315)
	check(opponent.stamina == 24, "Computer faction loses a point on an even day")
	game.diplomacy.allies.append(1)
	game.barracks.advance_supply(627)
	check(opponent.stamina == 29 and not opponent.lacks_rations, "Allied city supplies visiting troops")
	opponent.position = game._gate_posts[0].approach
	game.barracks.advance_supply(939)
	check(opponent.stamina == 28 and opponent.lacks_rations, "Outside the gate is not inside the allied city")
