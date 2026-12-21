extends SceneTree
## Play through passage, garrison commands and a breach on an actual two-city map.

const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const CityGate := preload("res://scripts/rts/map/source_city_gate.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
var game: Opening
var ui: Control
var gate: CityGate
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _until(condition: Callable, limit := 2400) -> bool:
	for i in limit:
		if condition.call():
			return true
		game.advance(Opening.STEP_SECONDS)
	return condition.call()


func _order(kind: RtsOrder.Kind, target: CityGate) -> RtsOrder:
	return RtsOrder.new(kind, target.map_index, target.global_position, target)


func _run() -> void:
	root.size = Vector2i(1440, 810)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.opening_seed = 54321
	game.skirmish = Lobby.DEFAULTS.duplicate()
	if "--multi03" in OS.get_cmdline_user_args():
		game.skirmish.map = 2
	game.skirmish.terrain_3d = "--terrain-3d" in OS.get_cmdline_user_args()
	root.add_child(ui)
	current_scene = ui
	game.set_physics_process(false)
	game.config.opponent_scout_seconds = INF
	await process_frame
	gate = game.city_gate(0)
	var enemy := game.city_gate(2)
	check(gate.map_index == 0 and gate.side == 0 and gate.health == 10000
		and not gate.is_open and not gate.locked and not gate.broken, "Closed, unlocked home gate")
	check(gate.rally == Vector3.INF and gate.garrison.is_empty(), "No rally point or defenders initially")
	check(game.can_control_gate(0) and not game.can_control_gate(1) and not game.can_control_gate(2)
		and enemy.side == 1, "Only the player's city exposes commands")
	game.toggle_city_gate(2)
	check(not enemy.locked and not game.set_gate_rally(2, game.units[0].position),
		"Cannot lock or redirect an opponent's gate")
	_passage()
	await _garrison_panel()
	_breach_and_repair()
	await _siege(enemy)
	await _capacity()
	print("City gates: %d/%d checks passed" % [checks - failures, checks])
	ui.free()
	await process_frame
	quit(1 if failures else 0)


func _passage() -> void:
	var worker := game.units[0]
	var link := game._choose_gate(worker, 1, Vector3.ZERO)
	var home := worker.position
	var region := game.maps[0]
	var door := region.world_to_cell((gate.left_door.global_position + gate.right_door.global_position) * 0.5)
	var marker := game.maps[1].city_markers[0]
	check(not marker.has_node("FieldGate") and game.city_gate(1) == null, "The world landmark has no gate or HP")
	var post := game._gate_posts[0]
	check(region.route(post.land_entry, region.world_to_cell(post.inside)).is_empty()
			and not region.route(post.land_entry, region.world_to_cell(post.approach)).is_empty(),
			"The entrance leads to the outside face, with no path around the closed wall")
	check(not region.is_open(door) and region.is_open(region.world_to_cell(link.entry)),
		"Closed leaves block the doorway without blocking the waiting point")
	worker.position = link.entry
	game.toggle_city_gate(0)
	var move := RtsOrder.new(RtsOrder.Kind.MOVE, 1, link.exit)
	check(game.command(worker, move), "A lock does not discard new travel orders")
	check(_until(func(): return worker.intent == "等待开门") and worker.map_index == 0
		and worker.orders.front() == move and not gate.is_open, "Worker waits with the original order")
	game.advance(CityGate.LIFT_SECONDS + Opening.STEP_SECONDS)
	check(gate.portcullis.visible and not gate.is_passable(), "Lock lowers the portcullis")
	game.toggle_city_gate(0)
	check(not gate.locked and not gate.is_open, "Unlocking alone does not move the leaves")
	check(_until(func(): return move.passing_gate) and gate.is_open and worker.map_index == 0,
		"Traveler opens the gate automatically before leaving the wall")
	check(_until(func(): return not gate.portcullis.visible, 12) and gate.is_passable(), "Portcullis clears the passage")
	check(region.is_open(door) and not region.route(post.land_entry, region.world_to_cell(post.inside)).is_empty(),
		"An open doorway connects both sides of the wall")
	check(_until(func(): return not move.passing_gate) and post.wall.is_exterior(worker.position),
			"Traveler clears the wall before marching to the border")
	game.advance(199 * Opening.STEP_SECONDS)
	check(gate.is_open, "Door stays open until the 200th tick")
	game.advance(Opening.STEP_SECONDS)
	check(not gate.is_open and not gate.locked and not region.is_open(door),
		"Auto-close blocks the doorway and leaves it unlocked")
	check(_until(func(): return worker.map_index == 1), "Traveler reaches the field at the map edge")
	check(game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 0, home))
		and _until(func(): return worker.map_index == 0),
		"Friendly return first reaches the city outskirts")
	check(not gate.is_open and post.wall.is_exterior(worker.position)
			and _until(func(): return region.world_to_cell(worker.position) in post._passage),
			"Only walking up to the city gate opens it")
	worker.clear_orders()
	game.advance(201 * Opening.STEP_SECONDS)
	check(gate.is_open and not game.toggle_city_gate(0) and not gate.locked,
		"Neither the timer nor a lock command may close on a unit in the doorway")
	check(game.command(worker, RtsOrder.new(RtsOrder.Kind.MOVE, 0, home))
		and _until(func(): return worker.orders.is_empty()) and not gate.is_open,
		"The gate closes once its occupant moves clear")


func _garrison_panel() -> void:
	var party := game.units.slice(5, 7)
	check(not game.command(game.units[0], _order(RtsOrder.Kind.GARRISON, gate)), "Workers cannot garrison")
	game.maps[0].reveal(gate.global_position, 16)
	game.center_camera(gate.global_position)
	var screen := game.camera().unproject_position(gate.global_position + Vector3.UP * 6.4)
	ui._choose(party, false)
	# The first pavers on the right belong to the same mesh as the gate.
	# At this angle the ray goes through the gate bounds behind those pavers.
	var pavers := gate.to_global(Vector3(CityGate.RIGHT_WALK_X + 0.5, CityGate.WallJoint.DECK, 0))
	var shoulder := game.camera().unproject_position(pavers)
	var start := gate.to_local(game.camera().project_ray_origin(shoulder))
	var ray := gate.global_basis.inverse() * game.camera().project_ray_normal(shoulder)
	ui.hand.scan(shoulder, 0.2)
	check(CityGate.PICK_BOUNDS.intersects_ray(start, ray) != null and ui._gate_at(shoulder) == null,
		"The right wall surface takes precedence over the gate bounds behind it")
	check(is_instance_valid(ui.hand.target) and ui.hand.target.has_meta("wall_walk")
		and ui.hand.icon() == ui.hand.POINT and ui.hand.gate_caption().is_empty(),
		"The right shoulder shows the normal wall pointer")
	ui._context(shoulder, game.ground_point(shoulder), 0, false)
	check(party.all(func(u): return not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.WALL),
		"Clicking the visible shoulder sends troops to the walk")
	ui.hand.scan(screen, 0.2)
	check(ui.hand.target == gate and ui.hand.icon() in [ui.hand.REACH, ui.hand.GRIP]
		and ui.hand.gate_caption() == "驻守城门 0/23", "The gate hand displays the available garrison command")
	ui._context(screen, gate.global_position, 0, false)
	check(party.all(func(u): return not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.GARRISON),
		"Right-clicking the gate issues garrison orders to a general and soldier")
	check(_until(func(): return gate.garrison.size() == 2) and gate.braziers.visible
		and party.all(func(u): return u.indoors and not u.visible and u.garrison_gate == gate),
		"The general and soldier are hidden while stationed inside")
	if gate.garrison.size() != 2:
		return
	ui._choose([game.units[7]] as Array[RtsUnit], false)
	ui.hand.scan(screen, 0.2)
	check(ui.hand.gate_caption() == "驻守城门 2/23", "The hint counts troops actually stationed in the gate")
	ui._click_select(screen, false)
	ui._refresh_text()
	var rally := game.units[1].position
	ui._context(game.camera().unproject_position(rally), rally, 0, false)
	check(gate.rally.is_equal_approx(rally), "Right-click sets the defenders' rally point")
	ui._refresh_text()
	await process_frame
	var panel: Control = ui.worker_hud.opening
	var buttons: Array = ui._command_row.get_children()
	check(panel._hotspots.size() == 2 and buttons.size() == 4 and buttons[2].disabled and not buttons[3].disabled,
		"Two selectable portraits, only release-all enabled before choosing a defender")
	if panel._hotspots.size() != 2 or buttons.size() != 4:
		game.release_gate(0)
		return
	check(ui._command_row.columns == 2 and ui._command_row.is_visible_in_tree()
		and buttons.all(func(b): return b.icon != null and b.size == Vector2(35, 35)),
		"Gate command panel contains two rows of two square icons")
	check(panel.art("gate") != panel.art("market") and panel.art("gate").resource_path.ends_with("/market.png"),
		"Gate uses the gatehouse portrait despite the swapped source filenames")
	var selected := gate.garrison[0]
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = panel._hotspots[0].get_center() - panel._grid.position
	panel._grid.gui_input.emit(click)
	ui._refresh_text()
	buttons = ui._command_row.get_children()
	check(ui.gate_members == [selected] and not buttons[2].disabled, "Selecting a portrait enables release")
	buttons[2].pressed.emit()
	check(gate.garrison.size() == 1 and selected.visible and not selected.indoors and selected.garrison_gate == null,
		"Release returns only the selected defender")
	ui._refresh_text()
	ui._command_row.get_child(3).pressed.emit()
	check(gate.garrison.is_empty() and party.all(func(u): return u.visible and u.garrison_gate == null)
		and party.all(func(u): return not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.MOVE),
		"Release-all sends the remaining defenders toward the rally point")
	check(_until(func(): return selected.orders.is_empty()) and selected.position.distance_to(rally) < 2,
		"Released defender reaches the chosen rally point")


func _breach_and_repair() -> void:
	var worker := game.units[0]
	var guard := game.units[7]
	check(game.command(guard, _order(RtsOrder.Kind.GARRISON, gate))
		and _until(func(): return guard.garrison_gate == gate), "Guard enters before the siege")
	check(not game.command(worker, _order(RtsOrder.Kind.REPAIR, gate)), "A pristine gate needs no repairs")
	game.damage_gate(0, 400)
	check(gate.health == 9600 and not gate.broken, "Unlocked gate takes full damage")
	game.toggle_city_gate(0)
	game.damage_gate(0, 400)
	check(gate.locked and gate.health == 9400, "Lock halves damage")
	game.damage_gate(0, 16800)
	check(gate.health == 1000 and gate.broken and gate.is_open and not gate.locked, "Breach at 1000 HP")
	game.advance(CityGate.SWING_SECONDS + Opening.STEP_SECONDS)
	check(gate.get_node("Splinters").visible and gate.is_passable()
		and not game.maps[1].city_markers[0].has_node("FieldGate"), "Only the city shows the breach")
	check(gate.garrison.is_empty() and not gate.braziers.visible and guard.garrison_gate == null
		and guard.visible and not guard.indoors, "Breach evacuates defenders and puts out the braziers")
	check(not game.command(guard, _order(RtsOrder.Kind.GARRISON, gate)), "Cannot garrison a breached gate")
	game.toggle_city_gate(0)
	check(not gate.locked and gate.is_open, "Broken gate cannot be locked")
	ui._refresh_text()
	check(ui._command_row.get_child(1).disabled, "Lock button is unavailable after a breach")
	check(not game.command(game.units[5], _order(RtsOrder.Kind.REPAIR, gate)), "Only workers repair gates")
	var screen := game.camera().unproject_position(gate.global_position + Vector3.UP * 6.4)
	ui._choose([worker] as Array[RtsUnit], false)
	ui.hand.scan(screen, 0.2)
	check(ui.hand.target == gate and ui.hand.gate_caption() == "修理城门", "A worker sees the gate repair action")
	ui._context(screen, gate.global_position, 0, false)
	check(not worker.orders.is_empty() and worker.orders[0].kind == RtsOrder.Kind.REPAIR
		and _until(func(): return gate.health > 1000) and gate.health == 1020, "Worker repairs the first 20 HP")
	if gate.health != 1020:
		return
	game.advance(30 * Opening.STEP_SECONDS)
	check(gate.health == 1020, "No early second repair")
	game.advance(Opening.STEP_SECONDS)
	check(gate.health == 1040, "Exactly 20 HP every 31 ticks")
	game.advance(198 * 31 * Opening.STEP_SECONDS)
	check(gate.health == 5000 and gate.broken, "Half health still leaves the gate breached")
	game.advance(31 * Opening.STEP_SECONDS)
	check(gate.health == 5020 and not gate.broken, "The first repair above half health restores the gate")
	worker.clear_orders()


func _right_click(screen: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = screen
		event.global_position = screen
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = down
		root.push_input(event, true)


func _preview(label: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		ui._refresh_text()
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../temp/city_" + label + ".png"))


func _siege(enemy: CityGate) -> void:
	game.advance(6.1)
	var city := enemy.map_index
	var post := game._gate_posts[city]
	var field := game.maps[1]
	var region := post.region
	var marker := field.city_markers[city]
	var link := game._city_gate(1, city, Vector3.ZERO)
	var soldier := game.spawn_unit("swordsman", 0, 1, link.entry)
	var archer := game.spawn_unit("archer", 0, 1, link.entry + Vector3.RIGHT)
	var scout := game.spawn_unit("spearman", 0, 1, link.entry + Vector3.LEFT)
	var party: Array[RtsUnit] = [soldier, archer, scout]
	check(not game.command(soldier, _order(RtsOrder.Kind.ATTACK, gate)), "No friendly gate attacks")
	check(not game.command(soldier, _order(RtsOrder.Kind.ATTACK, enemy)), "No field attacks on a gate")
	game.combat._arrows.append({"target":enemy, "map":1, "side":0, "remaining":0, "damage":80, "aim":link.entry})
	game.combat.tick_arrows(0.1)
	check(enemy.health == 10000, "An old field projectile cannot damage the city")
	ui._switch(1)
	game._update_exploration()
	game.center_camera(marker.position)
	ui._choose(party, false)
	ui._refresh_text()
	await process_frame
	var screen := game.camera().unproject_position(marker.position + Vector3.UP * 4)
	ui.hand.set_process(false)
	ui.hand.scan(screen, 0.0)
	check(ui.hand.target == marker and ui.hand.icon() == ui.hand.REACH, "An open hand over a city")
	check(game.minimap_entry_at(1, marker.position).get("to", -1) == city, "The minimap uses the same entrance")
	enemy.set_locked(true)
	_right_click(screen)
	ui.hand.show()
	check(ui.hand.icon() == ui.hand.GRIP and party.all(func(u): return (not u.orders.is_empty()
			and u.orders[0].kind == RtsOrder.Kind.MOVE and u.orders[0].target == null and u.orders[0].map_index == city)),
			"Right-click closes the hand and sends the entire party to the city")
	await _preview("field")
	ui.hand.hide()
	check(_until(func(): return party.all(func(u): return u.map_index == city), 300)
			and game.active_map == city and ui.selected_units == party, "The selected group enters even when the gate is locked")
	if soldier.map_index != city:
		ui._switch(0)
		ui._select_gate()
		return
	check(post.wall.is_exit(soldier.position) and post.wall.is_exterior(soldier.position)
			and soldier.position != archer.position, "Troops land on distinct tiles along the edge outside the wall")
	check(_until(func(): return party.all(func(u): return u.orders.is_empty()))
			and party.all(func(u): return post.wall.is_exterior(u.position))
			and enemy.health == 10000 and not enemy.is_open, "Entering advances inland without opening or attacking the gate")
	check(region.route(soldier.position, region.world_to_cell(post.inside)).is_empty(),
			"Troops cannot walk around a closed gate")
	await _preview("arrival")
	ui._switch(1)
	ui._click_select(screen, false)
	check(ui.selected_city == city and game.active_map == 1 and ui.prop_id != ui.GATE_ID,
			"Single click previews the city without selecting a gate")
	ui._click_select(screen, false, true)
	check(game.active_map == city, "Double click opens the city map")
	var retreat := game.exit_at(city, post.land_entry)
	check(not retreat.is_empty() and retreat.to == 1 and game.command(scout, RtsOrder.new(RtsOrder.Kind.MOVE, 1, link.entry))
			and _until(func(): return scout.map_index == 1), "A unit outside a locked wall can return to the field")
	ui._choose([soldier, archer] as Array[RtsUnit], false)
	game.command(soldier, RtsOrder.new(RtsOrder.Kind.MOVE, city, post.inside))
	game.command(archer, RtsOrder.new(RtsOrder.Kind.MOVE, city, post.approach + Vector3.RIGHT))
	check(_until(func(): return soldier.orders.is_empty() and archer.orders.is_empty())
			and soldier.position.distance_to(post.approach) < 2.0 and post.wall.is_exterior(soldier.position)
			and enemy.health == 10000, "A move behind the wall stops at the gate without attacking it")
	game._update_exploration()
	game.center_camera(enemy.global_position + Vector3.BACK * 3)
	screen = game.camera().unproject_position(enemy.global_position + Vector3.UP * 5)
	ui.hand.scan(screen, 0.2)
	check(ui.hand.target == enemy and ui.hand.icon() == ui.hand.SWORD and ui.hand.gate_caption().is_empty(),
		"A hostile gate shows the attack sword without a garrison hint")
	_right_click(screen)
	check([soldier, archer].all(func(u): return (not u.orders.is_empty() and u.orders[0].kind == RtsOrder.Kind.ATTACK
			and u.orders[0].target == enemy)), "Right-clicking the actual gate orders a siege")
	archer.clear_orders()
	check(_until(func(): return enemy.health < 10000) and post.wall.is_exterior(soldier.position),
			"A melee attacker reaches the outer door face")
	soldier.clear_orders()
	var before := enemy.health
	check(game.command(archer, _order(RtsOrder.Kind.ATTACK, enemy))
		and _until(func(): return enemy.health < before), "An arrow in the city hits the gate")
	archer.clear_orders()
	await _preview("siege")
	game.damage_gate(city, 20000)
	_right_click(screen)
	check(_until(func(): return enemy.is_passable()) and not region.route(soldier.position, region.world_to_cell(post.inside)).is_empty(),
			"Only a breach opens the path for attackers")
	check(_until(func(): return not post.wall.is_exterior(soldier.position) and not post.wall.is_exterior(archer.position)),
			"Right-click the breach to advance inside the wall")
	ui._switch(0)
	ui._select_gate()


func _capacity() -> void:
	var entry := game._choose_gate(game.units[0], 1, Vector3.ZERO)
	var defenders: Array[RtsUnit] = []
	for i in 23:
		var soldier := game.spawn_unit("spearman", 0, 0, entry.entry)
		defenders.append(soldier)
		game.command(soldier, _order(RtsOrder.Kind.GARRISON, gate))
	check(_until(func(): return gate.garrison.size() == 23), "All 23 defenders can enter")
	ui._refresh_text()
	await process_frame
	var panel: Control = ui.worker_hud.opening
	var area: Rect2 = panel._grid.get_rect()
	check(panel._hotspots.size() == 23 and panel._hotspots.all(func(box): return area.encloses(box))
		and panel._hotspots[0].position.y < panel._hotspots[22].position.y,
		"All 23 portrait hit boxes fit in the two-row selection area")
	check(not game.command(game.units[5], _order(RtsOrder.Kind.GARRISON, gate)),
		"The 24th defender is refused")
	var group := defenders.slice(0, 3)
	check(game.release_gate(0, group) and gate.garrison.size() == 20
		and _until(func(): return group.all(func(u): return u.orders.is_empty())),
		"Releasing a subset sends all selected defenders to the rally point")
	var positions := {}
	for unit in group:
		positions[game.maps[0].world_to_cell(unit.position)] = true
	check(positions.size() == group.size() and group.all(func(u): return u.position.distance_to(gate.rally) < 3),
		"Released defenders occupy distinct cells around their rally point")
	check(game.release_gate(0) and gate.garrison.is_empty()
		and defenders.all(func(u): return u.visible and not u.indoors and u.garrison_gate == null),
		"Release-all restores every remaining defender")
	game.toggle_city_gate(0)
	for unit in defenders:
		game.command(unit, RtsOrder.new(RtsOrder.Kind.MOVE, 1, entry.exit))
	check(_until(func(): return defenders.all(func(u): return u.intent == "等待开门")),
		"A full company can wait on the city side of the locked gate")
	positions.clear()
	for unit in defenders:
		positions[game.maps[0].world_to_cell(unit.position)] = true
	check(positions.size() == defenders.size(), "Waiting orders reserve separate cells")
	game.toggle_city_gate(0)
	check(_until(func(): return defenders.all(func(u): return u.map_index == 1)),
		"Unlocking lets the full queue through without another command")
