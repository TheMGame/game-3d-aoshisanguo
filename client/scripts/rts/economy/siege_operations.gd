extends RefCounted
## Ground crews share the boarding order with ships. Only the cargo travels
## during a sortie, so the vehicle stays on its map and can still take damage.

# 4E8917 checks +B0 before appending to +B4. 4E8DF7 recognizes generals.
const CAMP_SEATS := 23

static func available(game: RtsMatch, cart: RtsUnit) -> bool:
	return not game.paused and not game.finished and is_instance_valid(cart) and cart.side == 0 \
			and cart.on_ground() and cart.flight == 0.0 and cart in game.units


static func wall_slot(game, cart: RtsUnit) -> Dictionary:
	var post = game._gate_posts.get(cart.map_index)
	if post == null or not game.hostile(cart.side, post.gate.side) or not post.wall.is_exterior(cart.position):
		return {}
	var best := 4.5
	var slot := {}
	for lane in post.battlements.wings.size():
		var wing = post.battlements.wings[lane]
		var offset: float = wing.walk.get_closest_offset(cart.position)
		var point: Vector3 = wing.point(offset)
		var distance := Vector2(point.x - cart.position.x, point.z - cart.position.z).length()
		if distance < best:
			best = distance
			slot = {"point": point, "lane": lane, "offset": offset}
	return slot


static func deploy(game: RtsMatch, cart: RtsUnit) -> void:
	if not available(game, cart) or cart.kind not in ["supply_cart", "ladder"]:
		return
	if not cart.deployed and cart.kind == "ladder":
		var slot := wall_slot(game, cart)
		if slot.is_empty():
			game.notice.emit("请将云梯移到敌城城墙外侧。")
			return
		cart.face(cart.position * 2 - slot.point)
	if cart.deployed:
		unload(game, cart)
	cart.clear_orders()
	if cart.kind == "supply_cart":
		# 50AE90 / 4E8B30. Each new form receives the two actual stocks
		# independently, up to its own research-adjusted limits (5D8560).
		var limit := cart.supply_limit()
		cart.cargo_food = clampi(cart.cargo_food, 0, limit)
		cart.cargo_wine = clampi(cart.cargo_wine, 0, limit)
		# Convert current HP to the target template first (50AF0F, 4E8BA3).
		# Camp research applies afterwards. Never heal to full on a zero quotient.
		var hp := int(cart._base_stats.hp if cart.deployed else cart._base_stats.camp_hp)
		cart.health = clampi(floori(cart.health * hp / cart.data.hp), 1, hp)
		cart.data.hp = hp
	cart.deployed = not cart.deployed
	if cart.kind == "supply_cart":
		cart.refresh_research()
	cart.intent = ("架梯" if cart.kind == "ladder" else "扎营") if cart.deployed else "待命"
	cart._model.deploy(cart.deployed)


static func load_food(game: RtsMatch, cart: RtsUnit) -> void:
	_load(game, cart, "food")


static func load_wine(game: RtsMatch, cart: RtsUnit) -> void:
	_load(game, cart, "wine")


static func _load(game: RtsMatch, cart: RtsUnit, key: String) -> void:
	# 50B720 / 50B800. Only the amount transferred is paid from this city.
	if not available(game, cart) or cart.kind != "supply_cart" or not game.owns_city(cart.map_index):
		return
	var held := cart.cargo_food if key == "food" else cart.cargo_wine
	var count := mini(cart.supply_limit() - held, game.stocks[cart.map_index].count(key))
	if count <= 0 or not game.pay(cart.map_index, {key: count}):
		return
	if key == "food":
		cart.cargo_food += count
	else:
		cart.cargo_wine += count


static func accepts(unit: RtsUnit, cart: RtsUnit) -> bool:
	if not is_instance_valid(cart) or not cart.on_ground() or cart.flight > 0 or not unit.on_ground() \
			or unit.side != cart.side or unit.map_index != cart.map_index or unit.mount != null or unit.summon_id >= 0:
		return false
	if unit.kind not in RtsUnit.SOLDIERS and not (cart.kind == "supply_cart" and unit.kind == "general"):
		return false
	match cart.kind:
		"ladder": return cart.deployed
		"supply_cart": return cart.deployed and cart.passengers.size() < CAMP_SEATS
		"kite_cart": return cart.passengers.size() < 2
	return false


static func board(game: RtsMatch, unit: RtsUnit, cart: RtsUnit, delta: float) -> void:
	if not accepts(unit, cart):
		unit.finish_order()
		return
	var region := game.maps[cart.map_index]
	if unit.position.distance_to(cart.position) > 1.8:
		if not game.approach(unit, Rect2i(region.world_to_cell(cart.position), Vector2i.ONE), delta):
			return
	if cart.kind == "ladder":
		var slot := wall_slot(game, cart)
		if slot.is_empty():
			unit.finish_order()
			return
		for other in game.units:
			if other.map_index == unit.map_index and other.alive and other.on_wall() and other.position.distance_to(slot.point) < 0.8:
				unit.intent = "等待登城"
				return
		unit.finish_order()
		unit.wall_lane = slot.lane
		unit.wall_offset = slot.offset
		unit.position = slot.point
		unit.intent = "登城"
		return
	unit.clear_orders()
	unit.aboard = cart
	unit.indoors = true
	unit.hide()
	unit.select(false)
	unit.intent = "休整" if cart.deployed else "乘鸢"
	unit.position = cart.position
	cart.passengers.append(unit)


static func unload(game: RtsMatch, cart: RtsUnit, index := -1, point := Vector3.INF) -> void:
	if not available(game, cart) or index >= cart.passengers.size() or cart.kind not in ["kite_cart", "supply_cart"]:
		return
	while not cart.passengers.is_empty():
		var unit := cart.passengers[index]
		cart.passengers.remove_at(index)
		unit.aboard = null
		unit.indoors = false
		unit.position = game._arrival_position(game.maps[cart.map_index], cart.map_index,
				point if point.is_finite() else cart.position, unit)
		unit.intent = ""
		unit.show()
		unit.play("idle")
		if index >= 0:
			break


static func launch(game: RtsMatch, cart: RtsUnit, point: Vector3) -> bool:
	if not available(game, cart) or cart.kind not in ["kite_cart", "lantern_cart"] or not point.is_finite():
		return false
	var region := game.maps[cart.map_index]
	var cell := region.world_to_cell(point)
	if not region.playable_cells.has_point(cell) or cart.position.distance_to(point) > 36.0:
		game.notice.emit("请选择三十六格内的目标。")
		return false
	if cart.kind == "kite_cart" and (cart.passengers.is_empty() or not region.is_open(cell)):
		game.notice.emit("天神鸢需搭载一至两名步兵，并选择空地降落。")
		return false
	cart.clear_orders()
	cart.face(point)
	cart.flight_goal = region.cell_center(cell)
	cart.flight = 0.00001
	cart.intent = "放飞"
	return true


static func advance(game: RtsMatch, cart: RtsUnit, delta: float) -> bool:
	for person in cart.passengers:
		person.position = cart.position
	if cart.flight <= 0:
		return cart.deployed
	var lantern := cart.kind == "lantern_cart"
	var duration := maxf(1.0, cart.position.distance_to(cart.flight_goal) / 5.0)
	cart.flight += delta
	var fraction := minf(1.0, cart.flight / duration)
	var point := cart.position.lerp(cart.flight_goal, fraction)
	point.y += 1.9 + (6.0 * sin(fraction * PI * (0.5 if lantern else 1.0)))
	cart._model.payload.global_position = point
	if cart.flight >= duration + (12.0 if lantern else 0.0):
		cart.flight = 0
		cart._model.payload.position = Vector3.UP * 1.83
		cart.intent = "待命"
		if not lantern:
			unload(game, cart, -1, cart.flight_goal)
	return true
