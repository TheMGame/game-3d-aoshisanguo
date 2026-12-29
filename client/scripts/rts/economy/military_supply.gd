extends RefCounted
## Skirmish food, stamina, attack condition and treatment. The match step is
## saved already, so loading a match never restarts an interval.

const DAY := 12 * 26
const RATION_CHECK := 3
const CONDITION_CHECK := 8 * 26 + 3


static func advance(game: RtsMatch, step: int) -> void:
	# 45C001, 45C100, 4E8466 and 4E8511. Taking a ration and checking
	# for food are independent. Even a rested military unit eats.
	var city_food := step % 375 == 1
	var city_wine := step % 125 == 53
	var camp_food := step % 250 == 11
	var camp_wine := step % 125 == 86
	var readiness := step % DAY == RATION_CHECK
	var condition := step % DAY == CONDITION_CHECK
	var regeneration := step % (4 * 26) == 3 * 26
	if not (city_food or city_wine or camp_food or camp_wine or readiness or condition or regeneration):
		return
	var owners := {}
	if city_food or city_wine or readiness:
		for site in game.structures:
			if site.kind == "office" and site.is_complete():
				owners[site.map_index] = site.side
	for unit in game.units:
		# 45C082 -> 5E9070 excludes flags 2 / 2000. A phantom has its
		# own actor class and is not a soldier in the original army roster.
		if not unit.alive or unit.summon_id >= 0:
			continue
		if (camp_food or camp_wine) and unit.kind == "supply_cart" and unit.deployed:
			_serve_camp(unit, camp_food)
		if unit.in_training or (unit.kind != "general" and unit.kind not in RtsUnit.SOLDIERS):
			continue
		if regeneration and unit.kind == "general" and unit.combat_level == 9 and not unit.magic.locked():
			# 60700A. This does not consume wine.
			unit.health = minf(unit.data.hp, unit.health + 3.0)
		if condition:
			# 5F4700. This is a separate byte from barracks training.
			unit.hungry = unit.lacks_rations and unit.stamina_points() < 20
			if unit.hungry:
				unit.combat_condition = maxi(0, unit.combat_condition - 1)
		if not (city_food or city_wine or readiness):
			continue
		var city: RtsStock
		var carrier := unit.aboard
		var owner: int = owners.get(unit.map_index, -1)
		if carrier == null and owner >= 0 and game.diplomacy.relation(unit.side, owner) == "ally" and _inside_city(game, unit):
			city = game.stocks.get(unit.map_index)
		if city != null:
			if city_food:
				city.pay({"food": 1})
			if city_wine and unit.health < unit.data.hp and city.pay({"wine": 1}):
				unit.health = minf(unit.data.hp, unit.health + 4.0)
		if readiness:
			var fed := city != null and city.count("food") > 0
			if is_instance_valid(carrier) and carrier.kind == "supply_cart" and carrier.deployed \
					and carrier.alive and carrier.side == unit.side:
				fed = carrier.cargo_food > 0
			unit.lacks_rations = not fed
			# 5F49A1. Computer factions lose stamina on even days of the week.
			var day := floori(float(step) / DAY) % 7 + 1
			var loss := 0 if unit.side > 0 and day % 2 == 1 else 1
			unit.change_stamina(5 if fed else -loss)


static func _inside_city(game, unit: RtsUnit) -> bool:
	# 490840 / 4907E0 both require the city interior. Gate garrisons use city food.
	var post = game._gate_posts.get(unit.map_index)
	return unit.garrison_gate != null or unit.on_wall() or post == null or not post.wall.is_exterior(unit.position)


static func _serve_camp(cart: RtsUnit, food: bool) -> void:
	# Only actual occupants share this inventory, in boarding order.
	for guest in cart.passengers:
		if not is_instance_valid(guest) or not guest.alive or guest.aboard != cart \
				or guest.side != cart.side or (guest.kind not in RtsUnit.SOLDIERS and guest.kind != "general"):
			continue
		if food:
			if cart.cargo_food <= 0:
				break
			cart.cargo_food -= 1
		elif guest.health < guest.data.hp:
			if cart.cargo_wine <= 0:
				break
			cart.cargo_wine -= 1
			guest.health = minf(guest.data.hp, guest.health + 4.0)
