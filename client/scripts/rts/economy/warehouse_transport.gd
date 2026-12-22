extends RefCounted
## Worker dispatch (44A0B0). Only cargo in the worker's hands has left city stock.
const GOODS := preload("res://scripts/rts/economy/market.gd").GOODS


static func valid_counts(values: Variant) -> bool:
	if not values is Array or values.size() != GOODS.size():
		return false
	for value in values:
		if not value is int or value < 0 or value > 1100:
			return false
	return true


static func endpoints(worker: RtsUnit, depot: RtsStructure, dest: Node3D) -> bool:
	if not is_instance_valid(worker) or not worker.alive or worker.kind != "worker" or not is_instance_valid(depot) or depot.destroyed or not depot.is_complete() \
			or depot.side != worker.side or depot.kind != "warehouse" or not is_instance_valid(dest):
		return false
	if dest is RtsUnit:
		return dest.side == worker.side and dest.alive and dest.kind == "supply_cart" and dest.aboard == null
	return dest is RtsStructure and not dest.destroyed and dest.side == worker.side and dest.is_complete() \
			and (dest.kind == "camp" or (dest.kind == "warehouse" and dest.map_index != depot.map_index))


static func dispatch(game: RtsMatch, worker: RtsUnit, depot: RtsStructure, dest: Node3D, amounts: Array, continuous: bool) -> bool:
	if not endpoints(worker, depot, dest) or not valid_counts(amounts):
		game.notice.emit("请选择己方其他城市的仓库、辎重车或行营。")
		return false
	var order := RtsOrder.new(RtsOrder.Kind.HAUL, depot.map_index, depot.position, depot, "repeat" if continuous else "once")
	order.pickup = depot
	order.recipient = dest
	order.manifest = amounts.duplicate()
	if dest.kind != "warehouse":
		if order.manifest.max() == 0:
			for i in [4, 5]:
				order.manifest[i] = _limit(dest) if continuous else _space(game, dest, GOODS[i])
		elif order.manifest.slice(0, 4).max() > 0:
			game.notice.emit("只有食物和酒可以运送给%s。" % ("行营" if dest is RtsStructure or dest.deployed else "辎重车"))
			for i in 4:
				order.manifest[i] = 0
			if order.manifest.max() == 0:
				return false
	if order.manifest.max() == 0:
		game.notice.emit("请先选定物资。" if dest.kind == "warehouse" else "食物和酒都已装满。")
		return false
	order.remaining = order.manifest.duplicate()
	return game.command(worker, order)


static func accepts(worker: RtsUnit, order: RtsOrder) -> bool:
	return endpoints(worker, order.pickup, order.recipient) and worker.cargo_material == 0 \
			and order.target == order.pickup and order.option in ["once", "repeat"] \
			and valid_counts(order.manifest) and order.manifest.max() > 0 and order.remaining == order.manifest \
			and (order.recipient.kind == "warehouse" or order.manifest.slice(0, 4).max() == 0)


static func _leg(worker: RtsUnit, order: RtsOrder, target: Node3D) -> void:
	worker.reset_path()
	order.target = target
	order.point = target.position
	order.map_index = target.map_index
	order.gate_key = ""
	order.travel_link = {}
	order.passing_gate = false


static func prepare(worker: RtsUnit, order: RtsOrder) -> bool:
	if not endpoints(worker, order.pickup, order.recipient):
		return false
	var target: Node3D = order.pickup if worker.cargo_material == 0 else order.recipient
	if order.target != target or target.map_index != order.map_index:
		_leg(worker, order, target)
	order.point = target.position
	return true


static func _limit(dest: Node3D) -> int:
	return dest.supply_limit() if dest is RtsUnit else 150


static func _space(game: RtsMatch, dest: Node3D, key: String) -> int:
	if dest.kind == "warehouse":
		return 65535 - game.stocks[dest.map_index].count(key)
	if key not in ["food", "wine"]:
		return 0
	var used: int
	if dest is RtsUnit:
		used = dest.cargo_food if key == "food" else dest.cargo_wine
	else:
		used = dest.food_stock if key == "food" else dest.wine_stock
	return maxi(0, _limit(dest) - used)


static func advance(game: RtsMatch, worker: RtsUnit, order: RtsOrder, delta: float) -> void:
	var dest := order.recipient
	var target := order.target
	worker.intent = "装货" if target == order.pickup else "送货"
	if target is RtsStructure:
		if not game.approach(worker, target.occupied, delta, target.areas):
			return
	elif worker.position.distance_to(target.position) > 1.8:
		var cell := game.maps[worker.map_index].world_to_cell(target.position)
		if not game.approach(worker, Rect2i(cell, Vector2i.ONE), delta):
			return
	if target == order.pickup:
		var stock := game.stocks[order.pickup.map_index]
		var capacity := 100 if worker.mount != null else worker.carry_capacity()
		for i in GOODS.size():
			var key: String = GOODS[i]
			var amount := mini(order.remaining[i], mini(stock.count(key), capacity))
			if amount <= 0:
				continue
			amount = mini(amount, _space(game, dest, key))
			if amount <= 0:
				continue
			stock.add(key, -amount)
			worker.material_kind = key
			worker.cargo_material = amount
			order.remaining[i] -= amount
			_leg(worker, order, dest)
			worker.play("carry_walk")
			return
		if order.option == "repeat":
			order.remaining = order.manifest.duplicate()
			worker.intent = "等待装货"
			worker.play("idle")
		else:
			worker.finish_order()
		return
	if not worker.unload(delta):
		return
	var key := worker.material_kind
	var amount := mini(worker.cargo_material, _space(game, dest, key))
	if amount > 0:
		if dest.kind == "warehouse":
			game.stocks[dest.map_index].add(key, amount)
		elif dest is RtsUnit:
			if key == "food":
				dest.cargo_food += amount
			else:
				dest.cargo_wine += amount
		elif key == "food":
			dest.food_stock += amount
		else:
			dest.wine_stock += amount
		worker.cargo_material -= amount
	if worker.cargo_material > 0:
		worker.intent = "等待卸货"
		return
	if order.remaining.max() == 0:
		if order.option == "once":
			worker.finish_order()
			return
		order.remaining = order.manifest.duplicate()
	_leg(worker, order, order.pickup)
	worker.play("walk")
