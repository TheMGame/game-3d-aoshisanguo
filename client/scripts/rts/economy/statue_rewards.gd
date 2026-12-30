extends RefCounted
## 47A050 / 47B708. A single outcome can place several different units.
const Search := preload("res://scripts/rts/map/opening_workers.gd")
const Pack := preload("res://scripts/rts/economy/pack_horses.gd")
const Goods := preload("res://scripts/rts/economy/market.gd").GOODS
const Transfer := preload("res://scripts/rts/match/diplomatic_transfer.gd")
const ENGINES := ["ballista", "catapult", "ladder", "kite_cart", "supply_cart"]
const TROOPS := ["spearman", "swordsman", "archer"]
var game: RtsMatch
var worker: RtsUnit
var region: RtsRegion
var anchor: Vector2i
var taken := {}


func grant(owner: RtsMatch, porter: RtsUnit, result: int, point: Vector3, bodies: Dictionary) -> String:
	game = owner
	worker = porter
	region = game.maps[worker.map_index]
	anchor = region.world_to_cell(point if point.is_finite() else worker.position)
	if result in [1, 2, 13]:
		return _credit(888 if result == 13 else result * 100 + game._draw_sample() % 50)
	for unit in game.units:
		if unit.map_index == worker.map_index and unit.on_ground():
			taken[region.world_to_cell(unit.position)] = true
	for statue: Node3D in bodies.values():
		if statue.get_meta("statue_map") == worker.map_index:
			var center := region.world_to_cell(statue.position)
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					taken[center + Vector2i(dx, dz)] = true
	match result:
		3, 5:
			var count: int = 5 if result == 5 else 2 + game._draw_sample() % 2
			return _group("worker", count, "名民夫")
		4:
			var handler := _place("worker", anchor)
			if handler == null:
				return ""
			var horses := 0
			for i in 2:
				var horse := _place("horse", region.world_to_cell(handler.position), 15)
				if horse != null:
					Pack.bind_load(handler, horse, Goods[game._draw_sample() % 6])
					horses += 1
			return "1 名民夫和 %d 匹载货马" % horses if horses else "1 名民夫"
		6:
			return _group("soldier", 5, "名军士")
		7:
			return _group("horse", 5, "匹马")
		14:
			for id: int in game.inns.pool:
				if game.inns.pool[id] != 0 or game.temples.fallen.has(id):
					continue
				if _place("general", anchor, 20, id) == null:
					return ""
				game.inns.pool.erase(id)
				game.inns.refresh(game._draw_sample, false)
				return game.config.generals[id].label
			return _credit(666)
		_:
			var kind: String = ENGINES[result - 8]
			return game.config.units[kind].label if _place(kind, anchor) != null else ""


func _group(kind: String, attempts: int, label: String) -> String:
	var placed := 0
	for i in attempts:
		if _place(kind, anchor) != null:
			placed += 1
	return "%d %s" % [placed, label] if placed else ""


func _eligible(cell: Vector2i) -> bool:
	return not taken.has(cell) and region.is_open(cell)


func _place(kind: String, center: Vector2i, radius := 20, person := -1) -> RtsUnit:
	var cell := Search.find_cell(region.playable_cells.size, center, _eligible, 1, radius)
	if cell == Search.MISSING:
		return null
	# The random calls only happen for units for which a cell was found.
	if kind == "soldier":
		kind = TROOPS[game._draw_sample() % 3]
	var unit := game.spawn_unit(kind, worker.side, worker.map_index, region.cell_center(cell), person)
	taken[region.world_to_cell(unit.position)] = true
	unit.home_city = worker.home_city
	if kind == "horse":
		unit.rotation.y = TAU * (game._draw_sample() % 8) / 8.0
		if game._draw_sample() % 5 == 1:
			unit.set_warhorse(game.config.profiles["MODEL-185"])
	elif kind == "supply_cart":
		unit.cargo_food = unit.supply_limit()
		unit.cargo_wine = unit.supply_limit()
	if worker.side == 0:
		game.unit_ready.emit(unit)
	return unit


func _credit(gold: int) -> String:
	if worker.side == 0:
		game.treasury += gold
	else:
		var city := Transfer.capital(game, worker.side)
		if city >= 0:
			game.stocks[city].add("gold", gold)
	return "%d 金钱" % gold
