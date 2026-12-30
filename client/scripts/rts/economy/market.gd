extends RefCounted
## A single exchange per match. Each building holds two independent order sheets.
const GOODS := ["grain", "meat", "wood", "iron", "food", "wine"]
const NAMES := ["谷物", "生肉", "木材", "镔铁", "食物", "酒水"]
const MINIMUM := [35, 30, 32, 60, 45, 40]
const DAY := 26 * 12
const WEEK := DAY * 7
const MONTH := WEEK * 4
const LOT := 100
const LIMIT := 9000
const EMPTY := [0, 0, 0, 0, 0, 0]
const Rules := preload("res://scripts/sim/sim_rules.gd")
var prices := []


func _init() -> void:
	# 46A6FA / 4714C8. Initial sale prices truncate 1.5 times the floor.
	for low: int in MINIMUM:
		prices.append(floori(low * 1.5))


func dispatch(game, step: int) -> void:
	# 4718CF and 471BA0. Each city gets one caravan at the start of week two.
	if step % MONTH != WEEK:
		return
	var busy := {}
	for site: RtsStructure in game._visits:
		if game._visits[site].attackable():
			busy[site.map_index] = true
	for site: RtsStructure in game._visits:
		if site.side >= 0 and site.is_complete() and not busy.has(site.map_index):
			var office: RtsStructure = game.first_building("office", site.map_index, site.side)
			if office == null or step < office.merchant_block_until:
				continue
			office.merchant_block_until = 0
			game._visits[site].dispatch()
			busy[site.map_index] = true


func lose_caravan(game, visit, shooter: RtsUnit) -> void:
	visit.withdraw()
	if not is_instance_valid(shooter) or not shooter.alive or shooter.side < 0:
		return
	# COMBAT-R001. Only cities held by the attacker at this instant are affected.
	var day := floori(game.elapsed / (DAY * game.STEP_SECONDS) + 0.000001)
	for court: RtsStructure in game.structures:
		if court.kind != "office" or court.side != shooter.side or not court.is_complete():
			continue
		var index := court.map_index
		var ai_home: bool = shooter.side > 0 and index == shooter.side + 1 and game.opponents.cities.has(index)
		var morale := court.local_morale
		if court == game.home:
			morale = game.morale
		elif ai_home:
			morale = game.opponents.cities[index].morale
		court.merchant_block_until = (day + 100) * DAY
		var penalty := Rules.merchant_attacked({"operation": "cities", "now": day, "morale": [morale]})
		court.local_morale = penalty.morale[0]
		if court == game.home:
			game.morale = court.local_morale
		elif ai_home:
			game.opponents.cities[index].morale = court.local_morale
	if shooter.side == 0:
		game.notice.emit("错误攻击商队，导致民心下降。商队将在百日内避开我方城市。")


func days_to_dispatch(game, index := 0) -> int:
	var step := roundi(game.elapsed / game.STEP_SECONDS)
	var court: RtsStructure = game.first_building("office", index, 0)
	var earliest := maxi(step + 1, court.merchant_block_until if court != null else 0)
	var dispatch_step := earliest + posmod(WEEK - earliest, MONTH)
	return ceili(float(dispatch_step - step) / DAY)


func quote(index: int, buying: bool) -> int:
	return prices[index] * (2 if buying else 1)


static func valid_prices(values: Variant) -> bool:
	if not values is Array or values.size() != GOODS.size():
		return false
	for i in GOODS.size():
		if not values[i] is int or values[i] < MINIMUM[i] or values[i] > MINIMUM[i] * 2:
			return false
	return true


static func valid_order(values: Variant) -> bool:
	if not values is Array or values.size() != GOODS.size():
		return false
	for value in values:
		if not value is int or value < 0 or value > LIMIT or value % LOT != 0:
			return false
	return true


func submit(game, site: RtsStructure, buying: bool, amounts: Array) -> bool:
	if game.paused or game.finished or not is_instance_valid(site) or site.side != 0 or not site.is_complete() \
			or not game._visits.has(site) or not valid_order(amounts):
		return false
	var visit = game._visits[site]
	if buying:
		visit.buy = amounts.duplicate()
	else:
		visit.sell = amounts.duplicate()
	if amounts != EMPTY:
		if not visit.present():
			game.notice.emit("订单已登记，等待商队到达。")
		elif not settle(game, site, visit):
			game.notice.emit("金钱或库存不足，订单已保留。")
	return true


# 41E960 checks purchases before sales for each good. A pending purchase
# blocks that good's sale even when there isn't enough gold for a single lot.
@warning_ignore("integer_division")
func settle(game, site: RtsStructure, visit) -> bool:
	if game.paused or game.finished or not visit.present() or site.side != 0 or not site.is_complete():
		return false
	var stock: RtsStock = game.stocks[site.map_index]
	var traded := false
	for i in GOODS.size():
		var buying: bool = visit.buy[i] > 0
		var sheet: Array = visit.buy if buying else visit.sell
		if sheet[i] == 0:
			continue
		var price := quote(i, buying)
		var key: String = GOODS[i]
		var available: int = game.treasury / price if buying else stock.count(key) / LOT
		var lots := mini(sheet[i] / LOT, available)
		if lots <= 0:
			continue
		var direction := 1 if buying else -1
		var quantity := lots * LOT
		game.treasury -= direction * lots * price
		if buying:
			stock.amounts[key] = mini(65535, stock.count(key) + quantity)
		else:
			stock.add(key, -quantity)
		sheet[i] -= quantity
		# 471970 rounds each fill separately. No fractional carry to the next sale.
		prices[i] = clampi(prices[i] + direction * (quantity / 500), MINIMUM[i], MINIMUM[i] * 2)
		traded = true
	if traded:
		visit.sold()
		game.notice.emit("交易完成！")
	return traded
