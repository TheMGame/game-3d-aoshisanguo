extends Node3D
## Market visitors are visual actors, outside the player's unit and occupation lists.
## The match advances them so pause, speed and construction use the same clock.

const Market := preload("res://scripts/rts/economy/market.gd")
const STAY := 4001
enum Phase { APPROACH, PRESENT, LEAVING, AWAY }
var phase := Phase.AWAY
var side := -1
var map_index := 0
var health := 600.0
var max_health := 600.0
var ticks := 0
var buy := Market.EMPTY.duplicate()
var sell := Market.EMPTY.duplicate()
const TURN_SECONDS := 1.85
const FINAL_YAW := -0.38
var merchant := CharacterModel.new()
var porter := CharacterModel.new()
var _region: RtsRegion
var _stop: Vector3
var _travel_time := 0.0
var _speed := 0.0
var _elapsed := 0.0


func setup(market: RtsStructure, region: RtsRegion, profiles: Dictionary) -> void:
	name = "MerchantVisit"
	market.add_child(self)
	map_index = market.map_index
	max_health = float(profiles["MODEL-019"].hp)
	health = max_health
	hide()
	_region = region
	for entry in [[merchant, "MODEL-019"], [porter, "MODEL-178"]]:
		var actor: CharacterModel = entry[0]
		var profile: Dictionary = profiles[entry[1]]
		actor.name = profile.character_asset
		add_child(actor)
		actor.scale = Vector3.ONE * 1.16 * float(profile.display_scale)
		actor.setup("res://assets/characters/" + str(profile.character_asset))
		actor.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_find_approach(market.occupied)

func dispatch() -> void:
	phase = Phase.APPROACH
	ticks = 0
	_elapsed = 0.0
	health = max_health
	show()
	_walk()


func withdraw() -> void:
	phase = Phase.AWAY
	hide()


func attackable() -> bool:
	return phase != Phase.AWAY and health > 0 and is_instance_valid(get_parent()) and not get_parent().destroyed


func location() -> Vector3:
	return get_parent_node_3d().position + merchant.position


func _find_approach(bounds: Rect2i) -> void:
	# Look for a clear strip on the camera-facing side first. Shorten the
	# approach in crowded streets instead of walking through another building.
	var center := bounds.get_center()
	var best := -1
	var spot := Vector2i(center.x, bounds.end.y + 1)
	for edge: Vector2i in [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP]:
		for offset: int in [0, -2, 2, -4, 4]:
			var cell := center + edge * (bounds.size / 2 + Vector2i.ONE) + Vector2i(edge.y, edge.x) * offset
			if not _region.is_open(cell):
				continue
			var width := 0
			for x in range(1, -5, -1):
				var column := cell + Vector2i(x, 0)
				if not (_region.is_open(column) and _region.is_open(column + Vector2i.UP)
						and _region.is_open(column + Vector2i.DOWN)):
					break
				width += 1
			if width > best:
				best = width
				spot = cell
			if best == 6:
				break
		if best == 6:
			break
	_stop = _region.cell_center(spot)
	# Each contact phase covers 40 cm in 60% of a walking cycle.
	_speed = merchant.scale.x * 0.4 / (0.6 * merchant.action_info("lead_horse").duration)
	_travel_time = maxi(0, best - 4) / _speed


func _place() -> void:
	# Follow a circular arc onto the apron. The porter trails the horse on the
	# straight section so neither actor strays beyond the market's sight radius.
	var turn := clampf((_elapsed - _travel_time) / TURN_SECONDS, 0.0, 1.0)
	var yaw := lerpf(PI / 2.0, FINAL_YAW, turn)
	var radius := _speed * TURN_SECONDS / (PI / 2.0 - FINAL_YAW)
	var at := _stop + Vector3(cos(yaw) - cos(FINAL_YAW), 0, sin(FINAL_YAW) - sin(yaw)) * radius
	at.x -= maxf(0, _travel_time - _elapsed) * _speed
	merchant.position = _region.ground_position(at) - get_parent_node_3d().position
	merchant.rotation.y = yaw
	var spacing := Vector3(-0.28, 0, -1.34).lerp(Vector3(-0.96, 0, -0.62), turn)
	var companion := at + Basis(Vector3.UP, yaw) * spacing
	porter.position = _region.ground_position(companion) - get_parent_node_3d().position
	porter.rotation.y = yaw + 0.24 * turn


func present() -> bool:
	return phase == Phase.PRESENT


func sold() -> void:
	merchant.play("trade")
	merchant.anim.seek(0.0, true)
	if porter.current_action == "idle":
		porter.play("put_down")


func _walk() -> void:
	_place()
	merchant.play("lead_horse")
	porter.play("walk", porter.action_info("walk").duration / merchant.action_info("lead_horse").duration)
	if phase == Phase.LEAVING:
		merchant.rotation.y += PI
		porter.rotation.y += PI


func capture() -> Dictionary:
	return {"health": health, "phase": phase, "ticks": ticks, "elapsed": _elapsed, "buy": buy.duplicate(), "sell": sell.duplicate()}


static func valid(state: Variant) -> bool:
	if not state is Dictionary or not state.get("phase") is int or state.phase not in Phase.values():
		return false
	if not state.get("health") is float or not is_finite(state.health) or state.health < 0 or state.health > 600:
		return false
	if state.health == 0 and state.phase != Phase.AWAY:
		return false
	if not state.get("ticks") is int or state.ticks < 0 or state.ticks > STAY:
		return false
	if not state.get("elapsed") is float or not is_finite(state.elapsed) or state.elapsed < 0 or state.elapsed > 60:
		return false
	return Market.valid_order(state.get("buy")) and Market.valid_order(state.get("sell"))


func restore(state: Dictionary) -> void:
	health = state.health
	phase = state.phase
	ticks = state.ticks
	_elapsed = state.elapsed
	buy = state.buy.duplicate()
	sell = state.sell.duplicate()
	visible = phase != Phase.AWAY
	_place()
	if present():
		merchant.play("lead_idle")
		porter.play("idle")
	elif visible:
		_walk()


func step(delta: float) -> void:
	if phase == Phase.AWAY or delta <= 0:
		return
	if phase == Phase.APPROACH:
		_elapsed = minf(_elapsed + delta, _travel_time + TURN_SECONDS)
		_place()
		if _elapsed >= _travel_time + TURN_SECONDS:
			phase = Phase.PRESENT
			porter.play("idle")
			merchant.play("greet")
	elif phase == Phase.PRESENT:
		# 477780 checks the stay counter before incrementing it.
		if ticks >= STAY:
			phase = Phase.LEAVING
			_walk()
		else:
			ticks += 1
	elif phase == Phase.LEAVING:
		_elapsed = maxf(0, _elapsed - delta)
		_place()
		merchant.rotation.y += PI
		porter.rotation.y += PI
		if _elapsed <= 0:
			withdraw()
			return
	merchant.anim.advance(delta)
	porter.anim.advance(delta)
	if not merchant.anim.is_playing():
		merchant.play("lead_idle")
	if not porter.anim.is_playing():
		porter.play("rest" if porter.current_action == "put_down" else "idle")
	if porter.current_action == "rest" and merchant.current_action == "lead_idle":
		porter.play("pick_up")
