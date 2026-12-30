extends RefCounted
## Ordinary skirmish city clock. Mission mode keeps its own timers.
const City := preload("res://scripts/sim/sim_city.gd")
const DAY := 26 * 12
const WEEK := DAY * 7
# 628CFB copies PERSON-020 to the local ruler slot. Its +266 word is 0.
const RULER_WORD := 0


static func order_change(score: int, population: int, order: int, draw: int) -> int:
	# 45C560 uses the post-growth population band and the security officer.
	var band := {"population": population}
	City.step_state(band, {"type": "POP-R002"})
	var skill := -1
	for threshold in [30, 45, 65, 80]:
		if score >= threshold:
			skill += 1
	return 2 * (skill - int(band.band)) + (1 if draw % 2 == 0 else -1) + (5 if order < 60 else 0)


static func morale_change(rate: int, order: int, ruler_word := RULER_WORD) -> int:
	# 45C48E..45C4D6 reads +2CF = ruler record +1C5 plus 0x10A.
	var baseline := 20 + floori(maxi(0, ruler_word - 50) / 10.0)
	return int((baseline - rate) * 140 / 500.0) + int((order - 50) * 60 / 500.0)


static func advance(game: RtsMatch, step: int, draw: Callable) -> void:
	if step <= 0 or step % DAY != 0 or game.paused or game.finished:
		return
	var weekly := step % WEEK == 0
	for site in game.structures:
		if site.kind == "village" and not site.destroyed:
			game.economy.advance_village_population(site)
		elif site.kind == "office" and site.side >= 0 and site.is_complete():
			_city(game, site, weekly, draw)
	if not weekly:
		return
	for entry in game.tax_ledger():
		game.treasury += int(entry.amount)
	for site in game.structures:
		if site.kind not in ["office", "village"] or not site.is_complete() or not game.rival_factions.has(site.side):
			continue
		# 4607A0 pools each faction's receipts, even after its first city falls.
		var capital := game.diplomacy.Transfer.capital(game, site.side)
		if capital < 0:
			continue
		# Only 45C390 (city) doubles computer income. 429FB0 (village) does not.
		var city := site.kind == "office"
		var row := {"population": site.villagers, "rate": site.tax_rate,
				"taxBase": 50 if city else 0, "ownerKind": 3 if city else 0}
		City.step_state(row, {"type": "ECON-R002"})
		game.stocks[capital].add("gold", row.tax)


static func _city(game: RtsMatch, site: RtsStructure, weekly: bool, draw: Callable) -> void:
	var home := site == game.home
	var morale := game.morale if home else site.local_morale
	var growth := {"population": game.residents if home else site.villagers, "morale": morale,
			"floor": 1000, "ceiling": 80000}
	City.step_state(growth, {"type": "POP-R004"})
	if home:
		game.residents = growth.population
	else:
		site.villagers = growth.population
	if not weekly:
		return
	var order: int = game.get("public_order") if home else site.local_order
	if site.side > 0:
		# 46AB00 selects the separate computer branches in 45C560 and 45C420.
		if order < 80:
			order = 80 + int(draw.call()) % 10
		if morale < 80:
			morale = 80 + int(draw.call()) % 10
	else:
		var security := game.appointed(RtsMatch.Office.SECURITY)
		var score := game.office_rating(RtsMatch.Office.SECURITY, security)
		order = clampi(order + order_change(score, growth.population, order, draw.call()), 0, 100)
		var rate := game.tax_rate if home else site.tax_rate
		morale = clampi(morale + morale_change(rate, order), 0, 100)
	if home:
		game.set("public_order", order)
		game.morale = morale
	else:
		site.local_order = order
		site.local_morale = morale
