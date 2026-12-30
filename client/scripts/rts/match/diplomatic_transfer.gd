extends RefCounted
## Transfer existing balances, troops and structures. No synthetic reinforcements.


static func capital(game, side: int) -> int:
	var index := 0 if side == 0 else side + 1
	if game.first_building("office", index, side) != null:
		return index
	for site: RtsStructure in game.structures:
		if site.kind == "office" and site.side == side and site.is_complete():
			return site.map_index
	return -1


static func gold(game, side: int) -> int:
	if side == 0:
		return game.treasury
	var city := capital(game, side)
	return game.stocks[city].count("gold") if city >= 0 else 0


static func adjust(game, side: int, amount: int) -> void:
	if side == 0:
		game.treasury += amount
	else:
		game.stocks[capital(game, side)].add("gold", amount)


static func pay(game, from: int, to: int, amount: int) -> void:
	adjust(game, from, -amount)
	adjust(game, to, amount)


static func withdraw(game, a: int, b: int) -> void:
	for unit: RtsUnit in game.units:
		if unit.side not in [a, b] or not unit.alive:
			continue
		var other := b if unit.side == a else a
		if is_instance_valid(unit.transient_target) and unit.transient_target.side == other:
			unit.transient_target = null
			unit.cancel_bow()
		for i in range(unit.orders.size() - 1, -1, -1):
			var order := unit.orders[i]
			if order.kind in [RtsOrder.Kind.ATTACK, RtsOrder.Kind.CAPTURE] and is_instance_valid(order.target) and order.target.side == other:
				if i == 0:
					unit.cancel_bow()
					unit.finish_order()
				else:
					unit.orders.remove_at(i)


static func soldiers(game, side: int) -> Array[RtsUnit]:
	var result: Array[RtsUnit] = []
	for unit: RtsUnit in game.units:
		if unit.side == side and unit.kind in RtsUnit.SOLDIERS and _free(unit):
			result.append(unit)
	return result


static func _free(unit: RtsUnit) -> bool:
	return unit.on_ground() and unit.summon_id < 0 and not unit.deployed and unit.passengers.is_empty() \
			and unit.aboard == null and unit.mount == null and unit.flight <= 0 and unit.magic.pending.is_empty() \
			and not unit.magic.locked() and not unit.magic.anchored() and not unit.magic.controlled()


# 5952BF / 461140 sends the selected squad, excluding workers, heroes
# and kite carts. Only independent land units can march to a court here.
static func available_group(game, group: Array) -> Array[RtsUnit]:
	var result: Array[RtsUnit] = []
	for unit in group:
		if not is_instance_valid(unit) or not unit is RtsUnit or unit.side != 0 or unit not in game.units or unit in result:
			continue
		if (unit.kind in RtsUnit.SOLDIERS or unit.kind in RtsUnit.ENGINES) and unit.kind != "kite_cart" and _free(unit):
			result.append(unit)
	return result


static func _switch(game, unit: RtsUnit, owner: int, city: int) -> void:
	unit.clear_orders()
	unit.cancel_bow()
	unit.transient_target = null
	unit.commander = null
	unit.side = owner
	unit.home_city = city
	unit.research = game.research_for(owner)
	unit.set_team_color(game.faction_color(owner))
	if not unit.indoors and unit.aboard == null and unit.garrison_gate == null:
		unit.visible = owner == 0 or game.maps[unit.map_index].can_see(unit.position)


static func aid(game, donor: int, owner: int) -> int:
	var group := soldiers(game, donor)
	if group.is_empty():
		return 0
	var count := mini(3, maxi(1, floori(group.size() / 2.0)))
	return send_group(game, donor, owner, group.slice(0, count))


static func send_group(game, donor: int, owner: int, group: Array[RtsUnit]) -> int:
	var city := capital(game, owner)
	var site: RtsStructure = game.first_building("office", city, owner)
	for unit in group:
		_switch(game, unit, owner, city)
		game.command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, city, site.position), false, owner)
	for unit: RtsUnit in game.units:
		if unit.side == donor and unit.commander in group:
			unit.commander = null
	withdraw(game, owner, donor)
	return group.size()


static func annex(game, former: int, owner: int) -> void:
	var city := capital(game, owner)
	pay(game, former, owner, gold(game, former))
	# Reuse the existing capture path to release guards, clear local disasters,
	# evacuate barracks and transfer workers before changing the remaining army.
	for court: RtsStructure in game.structures.duplicate():
		if court.kind == "office" and court.side == former and court.is_complete():
			court.side = owner
			court.capture = 0.0
			game._transfer_city(court, former)
			# Computer cities keep local balances, including any academy refunds.
			# The player only spends gold from a single shared treasury.
			if owner == 0:
				var stock: RtsStock = game.stocks[court.map_index]
				var amount := stock.count("gold")
				stock.add("gold", -amount)
				game.treasury += amount
	for site: RtsStructure in game.structures:
		if site.side != former or site.destroyed:
			continue
		if site.kind == "village":
			game.set_village_owner(site, owner)
		else:
			site.side = owner
			site.apply_faction(game.faction_color(owner))
			game._refresh_building_stats(site)
	for unit: RtsUnit in game.units:
		if unit.side == former and unit.alive:
			_switch(game, unit, owner, city)
	# A pending shot belongs to the merged force. Impact still checks hostility.
	for arrow: Dictionary in game.combat._arrows:
		if arrow.side == former:
			arrow.side = owner
	for shot: Dictionary in game.ice._shots:
		if shot.side == former:
			shot.side = owner
	for field: Dictionary in game.fields._active:
		if field.side == former:
			field.side = owner
	for other in range(game.config.skirmish.ai + 1):
		if not game.hostile(owner, other):
			withdraw(game, owner, other)
	game._update_exploration()
