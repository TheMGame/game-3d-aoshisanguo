extends SceneTree
## Godot --headless --path client --script res://test/wall_defense_test.gd [-- --terrain-3d --multi03]

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Access := preload("res://scripts/rts/map/wall_access_art.gd")
const WallJoint := preload("res://scripts/rts/map/source_wall_joint.gd")
var game: Opening
var ui: Control
var failures := 0
var checks := 0
var shots := 0
var bolts := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, detail: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(detail)
	return ok


func _run() -> void:
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2 if "--multi03" in OS.get_cmdline_user_args() else 0,
			"cities": 2, "ai": 0, "fog": true, "tech": 0,
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	await process_frame
	var post := game._gate_posts[0]
	var crown := 2.0 * WallJoint.HALF_CROWN * Opening.CityGate.MODEL_SCALE
	var height := WallJoint.DECK * Opening.CityGate.MODEL_SCALE
	check(crown >= height and crown <= height * 14.0 / 12.0, "Keep the crown in proportion to the height")
	check(Access.WIDTH / crown <= 1.0 / 3.0 and Access.ROAD_WIDTH >= 1.65 and Access.ROAD_WIDTH < 2 * 1.14,
			"The bank fits one ballista with clearance, never two abreast")
	for city in game._gate_posts.values():
		var towers: Array[Node3D] = []
		for root_node in city.region.placements.get_children():
			if root_node.has_node("Tower"):
				towers.append(root_node.get_node("Tower"))
		for wing in city.battlements.wings:
			print("INFO ", city.gate.map_index, " ramp ", wing.foot, " to ", wing.point(wing.landing), " slots ", wing.slots.size())
			check(city.region.is_open(city.region.world_to_cell(wing.foot)), "Ramp base is accessible")
			var start: Vector3 = wing.ramp.get_point_position(1)
			var path: Curve3D = wing.ramp
			check(start.y < 1.0 and path.get_point_position(0).distance_to(wing.foot) < 0.01,
					"The shared track starts at ground level")
			check(path.get_point_position(path.point_count - 1).distance_to(wing.point(wing.landing)) < 0.01, "Level deck transition")
			var clear := true
			var climbs := true
			for i in range(2, path.point_count):
				var step := path.get_point_position(i) - path.get_point_position(i - 1)
				if step.y < -0.02 or step.y > step.slide(Vector3.UP).length() * 0.85:
					climbs = false
			check(climbs, "Continuous slope with a level turn onto the walk")
			for p in path.get_baked_points():
				for tower in towers:
					var local := tower.to_local(p)
					if absf(local.x) < 3.33 and local.z > -3.53 and local.z < 4.68:
						clear = false
			check(clear, "The ramp clears solid tower masonry")
		check(city.battlements.wings.any(func(w): return w.east) and city.battlements.wings.any(func(w): return not w.east), "Walks on both sides of the gate")
	if "--multi03" in OS.get_cmdline_user_args():
		var hefei := game._gate_posts[2]
		check(hefei.battlements.blocks_site(Rect2i(127, 93, 1, 1), {}) and not hefei.region.is_open(Vector2i(127, 93)),
				"The angled end of Hefei's wall blocks the last column")
		var has_post := false
		for wing in hefei.battlements.wings:
			for offset in wing.slots:
				if wing.point(offset).x > 124.0:
					has_post = true
		check(has_post, "Defenders can stand beyond Hefei's eastern tower")
	if not post.battlements.wings.is_empty():
		_exercise()
		if not "--multi03" in OS.get_cmdline_user_args():
			_cross_tower()
	print("Wall defense %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _exercise() -> void:
	var post := game._gate_posts[0]
	var region := post.region
	var wing := post.battlements.wings[0]
	for section in post.battlements.wings:
		if section.slots.size() > wing.slots.size():
			wing = section
	var lane := post.battlements.wings.find(wing)
	var foot := wing.foot
	var at := wing.point(wing.landing)
	game.toggle_city_gate(0)
	var archer := game.spawn_unit("archer", 0, 0, foot)
	var cart := game.spawn_unit("ballista", 0, 0, foot + Vector3.FORWARD * 2)
	var guard := game.spawn_unit("swordsman", 0, 0, foot + Vector3.FORWARD * 4)
	var party: Array[RtsUnit] = [archer, cart, guard]
	region.reveal(at, 32)
	game.center_camera(at)
	ui._choose(party, false)
	var screen := game.camera().unproject_position(at)
	ui.hand.scan(screen, 0.2)
	check(is_instance_valid(ui.hand.target) and ui.hand.target.has_meta("wall_walk") and ui.hand.icon() == ui.hand.POINT,
			"The wall uses the ordinary move pointer")
	ui.hand.scan(screen, ui.hand.CYCLE * 0.5)
	check(ui.hand.icon() == ui.hand.POINT, "No alternating gather frames above the wall")
	ui._context(screen, game.ground_point(screen), 0, false)
	check(ui.hand.icon() == ui.hand.POINT and ui.hand._click_left == 0.0, "Moving onto the wall never confirms a work order")
	check(ui._overlay.clicked_at == game.elapsed and game.camera().unproject_position(ui._overlay.clicked_world).distance_to(screen) < 0.1,
			"Normal move ring projects at the clicked pixel")
	if not check(party.all(func(u): return not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.WALL), "Right-click orders a mixed group onto the wall"):
		return
	check(archer.orders[0].point != cart.orders[0].point and guard.orders[0].point != cart.orders[0].point, "Distinct posts")
	check(not game.command(game.units[0], RtsOrder.new(RtsOrder.Kind.WALL, 0, at)), "Only combat units may deploy")
	check(not game.command(cart, RtsOrder.new(RtsOrder.Kind.WALL, 0, foot)), "A ground point cannot create a wall post")
	check(game.obstructs_passage(0, Rect2i(region.world_to_cell(foot), Vector2i.ONE)), "Buildings cannot cover a ramp")
	game.advance(1.2)
	check(archer.wall_lane == lane and not archer.on_wall() and archer.position.y > foot.y, "Walk up the slope")
	var snap := Snapshot.new().capture(ui)
	check(Snapshot.valid(snap), "Ramp progress can be saved")
	var idx := game.units.find(archer)
	var offset := archer.wall_offset
	if not check(Snapshot.new().restore(ui, snap), "Load a mixed group during ascent"):
		return
	archer = game.units[idx]
	cart = game.units[idx + 1]
	guard = game.units[idx + 2]
	party = [archer, cart, guard]
	check(archer.wall_offset == offset and archer.wall_lane == lane, "Resume at same height")
	var reveal := game._occlusion
	var main := game.camera()
	var original_mask := main.cull_mask
	game.center_camera(archer.position)
	reveal._process(0.0)
	if check(not reveal._ramp.is_empty(), "Restoring a climber also restores ramp visibility"):
		var capture := reveal._ramp
		check(archer._capture_layers == RtsUnit.RAMP_LAYER and main.cull_mask & RtsUnit.RAMP_LAYER == 0,
				"A climber only appears in the translucent pass")
		check(capture.image.self_modulate.a > 0.4 and capture.image.self_modulate.a < 0.7,
				"The ramp image stays translucent")
		var point := archer.position + Vector3.UP
		var pixel: Vector2 = capture.camera.unproject_position(point) + capture.image.position
		check(pixel.distance_to(main.unproject_position(point)) < 0.1, "The ramp image aligns with the main view")
		game.set_occlusion_reveal_enabled(false)
		reveal._process(0.0)
		check(reveal._ramp.is_empty() and main.cull_mask == original_mask and archer._capture_layers == 0,
				"Turning off reveal restores the main camera and the ordinary character")
		game.set_occlusion_reveal_enabled(true)
		reveal._process(0.0)
	game.center_camera(at)
	game.advance(24.0)
	reveal._process(0.0)
	check(reveal._ramp.is_empty() and main.cull_mask == original_mask and party.all(func(u): return u._capture_layers == 0),
			"Everyone is opaque again on the wall walk")
	for member in party:
		print("INFO ", member.kind, " ", member.position, " ", member.intent)
		check(member.on_wall() and member.orders.is_empty() and member.visible and not member.indoors and member.position.y > 5.7, "Stationed " + member.kind)
	check(post.gate.garrison.is_empty() and post.gate.locked and not post.gate.is_open, "No gate admission or opening")
	screen = game.camera().unproject_position(cart.position + Vector3.UP)
	ui._click_select(screen, false)
	check(ui.selected_units == [cart], "Click on the elevated ballista")
	archer.clear_orders()
	var before := archer.position
	# Put the target in both weapons' range even if the nearest posts are
	# on opposite sides of a ramp mouth.
	var front := archer.position.lerp(cart.position, 0.5) + wing.outward(wing.landing) * 4.6
	var target := game.spawn_unit("swordsman", 1, 0, front)
	target.position = region.surface_position(front)
	target.health = 2000
	game._update_exploration()
	check(not game.command(target, RtsOrder.new(RtsOrder.Kind.WALL, 0, at), false, 1), "An attacker cannot mount the defender's ramp")
	check(not game.can_target_unit(target, archer), "No melee through masonry")
	game.combat.arrow_fired.connect(func(_index, _origin): shots += 1)
	game.combat.bolt_fired.connect(func(_index, _origin): bolts += 1)
	game.advance(3.8)
	check(archer.position == before and archer.on_wall(), "Stop and automatic defense hold the station")
	check(shots > 0 and bolts > 0 and target.health < 2000, "Arrows and heavy bolts hit through the wall edge")
	target.position = region.surface_position(guard.position + wing.outward(guard.wall_offset) * 3.8)
	guard.cooldown = 0
	game.advance(Opening.STEP_SECONDS)
	check(game.combat._arrows.any(func(a): return a.get("stone", false)), "Infantry defend the foot of the wall with stones")
	target.alive = false
	target.hide()
	var other := wing.point(wing.slots[1] if absf(wing.slots[1] - wing.landing) > absf(wing.slots[-2] - wing.landing) else wing.slots[-2])
	check(game.command(cart, RtsOrder.new(RtsOrder.Kind.WALL, 0, other)), "Order a new station")
	game.advance(1.0)
	check(cart.on_wall() and cart.position.y > 4.7, "A same-wing order never descends")
	var ground := region.cell_center(region.nearest_open(foot + Vector3.FORWARD * 3, foot))
	check(game.command(cart, RtsOrder.new(RtsOrder.Kind.MOVE, 0, ground)), "Leave the wall")
	game.advance(20.0)
	check(cart.wall_lane == -1 and cart.orders.is_empty() and cart.position.distance_to(ground) < 0.1 and is_zero_approx(cart.rotation.x), "Walk down and resume the ground move")
	var counter := game.spawn_unit("archer", 1, 0, target.position)
	counter.position = target.position
	game._update_exploration()
	check(game.can_target_unit(counter, guard), "An enemy archer can fire back")
	guard.health = 1000
	game.command(counter, RtsOrder.new(RtsOrder.Kind.ATTACK, 0, guard.position, guard), false, 1)
	game.advance(2.0)
	check(guard.health < 1000 and guard.on_wall(), "Return fire hits without entering the wall")


func _cross_tower() -> void:
	# Tongguan: the short shoulder between the gatehouse and the first
	# eastern watchtower must accommodate the entire three-unit selection.
	var post := game._gate_posts[0]
	var wall := post.battlements
	var shoulder := Vector3(66.09, 5.7672, 83.69)
	var east := wall.wings.filter(func(w): return w.east)
	if not check(east.size() == 2, "Both ends of the long eastern wall have their own entrances"):
		return
	var near = east[0]
	var far = east[1]
	check(near.foot.x < 70.0 and far.foot.x > 95.0, "A real entrance beside the gate and another at the far end")
	# From the middle of the city, the near ramp is closer on the ground
	# even when the destination is at the other end of the wall.
	var approach := game.spawn_unit("spearman", 0, 0, Vector3(85.5, 0.0, 73.5))
	var remote := RtsOrder.new(RtsOrder.Kind.WALL, 0, far.point(far.slots[-1]))
	check(wall.assign(approach, remote) and wall.wings[remote.option.to_int()] == near,
			"Take the closest accessible ramp before crossing the wall")
	approach.position = far.foot
	var back := RtsOrder.new(RtsOrder.Kind.WALL, 0, shoulder)
	check(wall.assign(approach, back) and wall.wings[back.option.to_int()] == far,
			"Troops at the other entrance climb there even for posts near the gate")
	var party: Array[RtsUnit] = []
	for kind in ["archer", "ballista", "swordsman"]:
		party.append(game.spawn_unit(kind, 0, 0, near.foot + Vector3.FORWARD * party.size() * 1.8))
	game.center_camera(shoulder)
	post.region.reveal(shoulder, 32)
	ui._choose(party, false)
	var screen := game.camera().unproject_position(shoulder)
	ui._context(screen, game.ground_point(screen), 0, false)
	if not check(party.all(func(u): return not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.WALL \
			and wall.wings[u.orders[0].option.to_int()] == near and u.orders[0].point.x < 68.0),
			"Clicking the shoulder assigns three posts and uses the near entrance"):
		return
	game.advance(28.0)
	check(party.all(func(u): return u.on_wall() and u.orders.is_empty() and u.position.x < 68.0),
			"The whole group reached the gate side through the arch")
	for member in party:
		check(game.command(member, RtsOrder.new(RtsOrder.Kind.WALL, 0, near.point(near.landing))),
				"Order a change of station past the watchtower")
	var crossed := {}
	var stayed_up := true
	for tick in 800:
		game.advance(Opening.STEP_SECONDS)
		for member in party:
			if not member.on_wall() or absf(member.position.y - shoulder.y) > 0.03:
				stayed_up = false
			if absf(member.position.x - 70.5) < 0.25:
				crossed[member] = true
		if party.all(func(u): return u.orders.is_empty()):
			break
	check(stayed_up and crossed.size() == 3, "Infantry and artillery pass through the tower at deck height")
	check(party.all(func(u): return u.orders.is_empty() and u.position.x > 73.5), "Every unit finished redeploying")
	# A direct click on a slope must override automatic entrance selection.
	var p: Vector3 = far.ramp.get_point_position(3)
	post.region.reveal(p, 24)
	var hit := wall.pick(p + Vector3.UP * 20, Vector3.DOWN)
	var replacement := game.spawn_unit("spearman", 0, 0, near.foot)
	ui._choose([replacement] as Array[RtsUnit], false)
	if check(hit.get("ramp", false), "Pick the far slope itself"):
		ui._order_wall(hit, Vector2.ZERO, false)
		check(not replacement.orders.is_empty() and wall.wings[replacement.orders[0].option.to_int()] == far,
				"Explicitly selected ramp is respected")
	var saved := Snapshot.new().capture(ui)
	saved.erase("wall_layout")
	var on_deck := game.units.find(party[0])
	var arriving := game.units.find(replacement)
	saved.units[on_deck].wall_lane = 99
	saved.units[on_deck].wall_offset = 1.0
	saved.units[arriving].wall_lane = 98
	saved.units[arriving].wall_offset = -6.0
	if check(Snapshot.new().restore(ui, saved), "Load a save with legacy wing numbers"):
		var guard := game.units[on_deck]
		var entry := game._gate_posts[0].battlements.wings[guard.wall_lane]
		check(guard.on_wall() and entry.point(guard.wall_offset).distance_to(guard.position) < 0.01,
				"The saved guard matches the continuous walk at the original post")
		var recruit := game.units[arriving]
		check(recruit.on_ground() and not recruit.orders.is_empty() and recruit.orders[0].option.to_int() >= 0,
				"A unit on the obsolete terrace resumes at a reachable entrance")
