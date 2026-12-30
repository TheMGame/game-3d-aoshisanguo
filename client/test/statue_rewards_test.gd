extends "res://test/warehouse_test.gd"

const Gifts := preload("res://scripts/rts/economy/statue_rewards.gd")
const Sim := preload("res://scripts/sim/sim_math.gd")


func _play() -> void:
	var worker := game.spawn_unit("worker", 0, 0, Vector3(93.5,0,115.5))
	worker.home_city = 0
	var s := game.statues
	var center: Vector3 = s.bodies["0/26"].position
	var region := game.maps[0]
	for tier in [1,2,3,4,5,6,7,8,9,10,11,12,13,14]:
		var count := game.units.size()
		var gold := game.treasury
		var seed_before := game.random_state
		var waiting: int = game.inns.pool.keys().back()
		game.inns.pool[waiting] = 3
		s._reward(worker, tier, center)
		var group := game.units.slice(count)
		var kinds := group.map(func(unit): return unit.kind)
		var cells := {}
		for member in group:
			cells[region.world_to_cell(member.position)] = true
		check(cells.size() == group.size() and group.all(func(unit):
			return unit.home_city == 0 and unit.side == 0 and unit.map_index == 0 and unit.position.distance_to(center) < 29
		), "Unique spawn sites owned by restorer, tier %d" % tier)
		match tier:
			1,2:
				check(group.is_empty() and game.treasury - gold in range(tier*100,tier*100+50), "Coin tier %d" % tier)
			3,5:
				check(kinds.count("worker") == kinds.size() and (kinds.size() in [2,3] if tier == 3 else kinds.size() == 5), "Civilian tier %d" % tier)
			4:
				check(kinds == ["worker", "horse", "horse"], "Handler with two pack animals")
				check(group[0].pack_horses == group.slice(1) and group[1].pack_leader == group[0]
						and group[2].pack_leader == group[0] and group[1].pack_goods in game.STORES
						and group[2].pack_goods in game.STORES, "Both horses carry a commodity for the handler")
			6:
				var expected := []
				for i in 5:
					var sample := Sim.rng_step(seed_before)
					seed_before = sample.seed_state
					expected.append(Gifts.TROOPS[sample.value % 3])
				check(kinds == expected and game.random_state == seed_before, "Five independent troop rolls")
			7:
				if not check(kinds.count("horse") == 5, "Five horses"):
					return
				for horse in group:
					var turn := Sim.rng_step(seed_before)
					var breed := Sim.rng_step(turn.seed_state)
					seed_before = breed.seed_state
					check(horse.warhorse == (breed.value % 5 == 1), "Breed follows heading roll")
				check(game.random_state == seed_before, "Exactly ten horse rolls")
			13:
				check(game.treasury - gold == 888 and group.is_empty(), "Lucky coin reward")
			14:
				check(kinds == ["general"] and not game.inns.pool.has(group[0].get_meta("person_id")), "General leaves common pool")
				check(game.inns.pool[waiting] == 3, "Inn redraw does not tick weekly cooldown")
			_:
				check(kinds == [Gifts.ENGINES[tier-8]], "Engine tier %d" % tier)
				if tier == 12:
					var cart: RtsUnit = group[0]
					check(cart.cargo_food == cart.supply_limit() and cart.cargo_wine == cart.supply_limit(), "Full provisions")
	var count := game.units.size()
	if not await _reload():
		return
	check(game.units.size() == count and game.units.back().kind == "general", "Restore every reward type")
