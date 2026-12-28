extends SceneTree
## Godot --headless --path client --script res://test/temple_test.gd

const Temple := preload("res://scripts/rts/economy/temple.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
const Snapshot := preload("res://scripts/rts/save/match_state.gd")
const Store := preload("res://scripts/rts/save/save_store.gd")
const FUNDS := 3000

var ui: Control
var game: Opening
var site: RtsStructure
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _freeze() -> void:
	game.set_physics_process(false)
	ui.set_process(false)
	ui.hand.set_process(false)


func _run() -> void:
	root.size = Vector2i(1440, 810)
	ui = preload("res://scenes/mvp/multi03_opening.tscn").instantiate()
	game = ui.get_node("Match")
	game.skirmish = Lobby.DEFAULTS.duplicate()
	game.skirmish.merge({"map": 2, "tech": 1, "cities": 4, "ai": 0, "fog": false,
			"terrain_3d": "--terrain-3d" in OS.get_cmdline_user_args()}, true)
	game.opening_seed = 794
	game.auto_economy = false
	root.add_child(ui)
	current_scene = ui
	_freeze()
	await process_frame
	await _play()
	ui.queue_free()
	await process_frame
	await process_frame
	print("Temple: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))


func _place(kind: String, near: Vector2i, complete := true) -> RtsStructure:
	var region := game.maps[0]
	for radius in 36:
		for z in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				var cell := near + Vector2i(x, z)
				if maxi(absi(x), absi(z)) != radius or not region.playable_cells.has_point(cell):
					continue
				var point := region.cell_center(cell)
				var plan := game.placement_info(kind, 0, point)
				if plan.site_available and plan.exits.is_empty():
					return game.spawn_structure(kind, 0, 0, point, complete)
	return null


func _click(card: Control, offset := Vector2.INF) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = card.get_global_rect().get_center() if offset == Vector2.INF else card.get_global_transform() * offset
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, true)


func _resume() -> bool:
	var store := Store.new()
	store.directory = "user://temple_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var saved := store.write(ui, "寺庙")
	if not check(not saved.is_empty(), "Save temple jobs " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load temple jobs " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	site = game.first_building("temple", 0, 0)
	return check(site != null, "Restore the same temple")


func _preview(key: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/temple_" + key + ".png")


func _appoint_ritual_officer(hud: Control) -> bool:
	var roster: Control = hud.appointments
	for role in RtsMatch.OFFICE_NAMES.size():
		for target in [hud._office_icons[role], hud._office_labels[role]]:
			_click(target, Vector2(16, 10))
			if not check(roster.is_visible_in_tree() and roster.role == role and roster.tabs[role].button_pressed,
					"Open %s from %s" % [RtsMatch.OFFICE_NAMES[role], target.get_class()]):
				return false
			_click(roster.cancel)
	_click(hud.appoint_button)
	if not check(roster.is_visible_in_tree() and roster.buttons[0].is_visible_in_tree(), "Ruler command opens the roster"):
		return false
	_click(roster.tabs[RtsMatch.Office.SECURITY])
	_click(roster.buttons[0])
	check(game.appointed(RtsMatch.Office.SECURITY) == null and not roster.confirm.disabled, "Selection awaits confirmation")
	_click(roster.confirm)
	var holder := game.appointed(RtsMatch.Office.SECURITY)
	if not check(holder != null, "Appoint the security officer"):
		return false
	ui._refresh_text()
	var label: Label = hud._office_labels[RtsMatch.Office.SECURITY]
	_click(label, Vector2(16, 28))
	if not check(label.text.contains(holder.data.label) and roster.is_visible_in_tree() and roster.role == RtsMatch.Office.SECURITY,
			"Reopen an occupied office by clicking the holder's name"):
		return false
	_click(roster.tabs[RtsMatch.Office.ADMINISTRATION])
	_click(roster.buttons[0])
	_click(roster.cancel)
	if not check(not roster.visible and game.appointed(RtsMatch.Office.SECURITY) == holder
			and game.appointed(RtsMatch.Office.ADMINISTRATION) == null, "Cancelling a transfer keeps the original post"):
		return false
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_P
		event.physical_keycode = KEY_P
		event.pressed = down
		root.push_input(event, true)
	if not check(roster.is_visible_in_tree(), "P opens appointments"):
		return false
	_click(roster.tabs[RtsMatch.Office.ADMINISTRATION])
	_click(roster.buttons[0])
	_click(roster.confirm)
	if not check(game.appointed(RtsMatch.Office.ADMINISTRATION) == holder and game.appointed(RtsMatch.Office.SECURITY) == null,
			"Confirming a transfer vacates the previous post"):
		return false
	_click(hud._office_icons[RtsMatch.Office.RITUAL])
	_click(roster.buttons[0])
	_click(roster.confirm)
	return check(game.temples.has_officer() and game.temples.officer == holder and game.appointed(RtsMatch.Office.ADMINISTRATION) == null,
			"Appoint the ritual officer directly from the ruler screen")


func _play() -> void:
	var t := game.temples
	check(_place("house", Vector2i(78, 23)) != null, "House")
	check(_place("inn", Vector2i(51, 30)) != null, "Inn")
	site = _place("temple", Vector2i(74, 35))
	var other := _place("temple", Vector2i(42, 48))
	if not check(site != null and other != null, "Place two temples"):
		return
	var stock := game.stocks[0]
	for key in ["food", "wine", "meat"]:
		stock.amounts[key] = 10000
	game.treasury = FUNDS
	check(site.incense == 90 and not t.start(site, 6), "Officer gate")
	t.tick(156)
	check(site.incense == 92 and other.incense == 92, "Incense phase")
	ui._choose([] as Array[RtsUnit], false)
	ui._refresh_text()
	var hud: Control = ui.worker_hud
	if not _appoint_ritual_officer(hud):
		return
	var general := t.officer
	var id: int = general.get_meta("person_id")
	ui.selected_building = site
	ui._refresh_text()
	await process_frame
	var panel: Control = hud.opening.temple
	await _preview("main")
	if not check(panel.is_visible_in_tree() and panel.commands[2].disabled, "Temple HUD, empty revival list"):
		return
	_click(panel.commands[0])
	check(panel.selected == 0 and panel.cards[5].position == Vector2(0, 91), "Folk, five columns")
	_click(panel.cards[4])
	check(panel.selected == 4, "Select a rite")
	_click(panel.confirm)
	if not check(t.jobs.has(site) and site.incense == 62, "Confirm and pay"):
		return
	t.tick(468)
	await _preview("working")
	check(site._temple_lights.size() == 4 and site._temple_lights[0].visible, "First tier lighting")
	check(site.incense == 62 and other.incense == 94, "Only idle temple recharges")
	_click(panel.stop)
	check(not site._temple_lights[0].visible, "Cancellation clears lighting")
	check(site.incense == 92 and stock.count("food") == 10000 and stock.count("wine") == 10000
			and stock.count("meat") == 10000, "Full refund")
	_click(panel.commands[1])
	await _preview("state")
	check(panel.selected == 6 and panel.cards[11].visible and not panel.cards[0].visible, "State rites")
	_click(panel.back)
	check(panel.commands[0].visible, "Back")
	stock.amounts.wine = 0
	check(not t.start(site, 0) and site.incense == 92 and stock.count("food") == 10000, "Atomic cost")
	stock.amounts.wine = 10000
	var old_morale := game.morale
	game.morale = 75
	game.TempleDisasters.advance(game, 5 * game.TempleDisasters.WEEK, func(): return 0)
	check(t.disasters.get(0, {}).size() == 8, "Local disaster calendar")
	var afflicted := game.spawn_unit("worker", 0, 0, game._spawn_point(game.home))
	var y := game.maps[0].world_to_cell(afflicted.position).y - game.maps[0].playable_cells.position.y
	var draw_row := func(): return y
	game.TempleDisasters._daily_loss(game, game.home, 3, draw_row)
	game.TempleDisasters._daily_loss(game, game.home, 4, draw_row)
	check(afflicted.has_meta("plague_city") and afflicted.health == afflicted.data.hp - 4, "Infection by map row")
	var movement := RtsOrder.new(RtsOrder.Kind.MOVE, 0, afflicted.position)
	check(afflicted.has_meta("riot_city") and not game.command(afflicted, movement) and not game.is_idle(afflicted), "Riot blocks work")
	var grain := stock.count("grain")
	stock.amounts.grain = 0
	_click(hud.relief_button)
	_click(hud.disasters.rows[6])
	var aid := game.TempleDisasters.quote(game, 0, 6)
	_click(hud.disasters.confirm)
	check(aid[2] == 50 and game.treasury == FUNDS - aid[1], "Partial aid from gold")
	check(not game.TempleDisasters.contribute(game, 0, 6), "No second contribution")
	_click(hud.disasters.cancel)
	game.treasury = FUNDS
	stock.amounts.grain = grain
	check(game.TempleDisasters.contribute(game, 0, 7) and t.relief[0][7][2] == 100, "Full grain relief")
	check(game.TempleDisasters.yield_after_losses(100, true, t.disasters[0]) == 2, "Flood and locusts compound")
	game.morale = old_morale
	for i in Temple.RITES.size():
		site.incense = 100
		if i == 6:
			general.stamina = 2
		if i == 10:
			general.health = 1
		check(t.start(site, i) and not t.start(site, i), "Start exclusive rite %d" % i)
		for j in Temple.RITES[i][2]:
			t.tick(j + 1)
		check(t.jobs.has(site), "Threshold %d" % i)
		t.tick(1)
		check(not t.jobs.has(site), "Settle %d" % i)
		if i < 6:
			check(t.disasters[0].size() == 7 - i, "Remove matching disaster")
		if i == 6:
			check(general.stamina == 100, "Stamina")
		if i == 10:
			check(general.health == general.data.hp, "Heal")
	check(t.fortune == Temple.START_FORTUNE + 3 and t.multiplier(0, 7) == 2 and t.multiplier(0, 8) == 2
			and t.multiplier(1, 8) == 1, "Bonuses are local")
	site.incense = 100
	check(t.start(site, 0), "Start while official alive")
	check(not afflicted.has_meta("plague_city") and not afflicted.has_meta("riot_city") and game.command(afflicted, movement), "Rites clear ailments and restore orders")
	var snapshot := Snapshot.new().capture(ui)
	check(Snapshot.valid(snapshot), "Valid ongoing rite")
	snapshot.temple.relief[0][6][2] = 101
	check(not Snapshot.valid(snapshot), "Reject invalid relief")
	snapshot.temple.relief[0][6][2] = 50
	snapshot.structures[game.structures.find(site)].rite[2] = 9000
	check(not Snapshot.valid(snapshot), "Invalid elapsed time")
	t.cancel(site)
	game.combat._hit(general, 100000)
	check(not t.has_officer() and t.candidates() == [id], "Officer death")
	ui._refresh_text()
	_click(panel.commands[2])
	check(panel.roster.item_count == 1 and panel.confirm.disabled, "Revival list")
	await process_frame
	_click(panel.roster, Vector2(24, 9))
	check(panel.person == id, "Click the first fallen general")
	await _preview("revive")
	_click(panel.confirm)
	if not check(t.jobs.has(site) and not game.inns.pool.has(id), "Reserve fallen general"):
		return
	check(not t.start(other, Temple.REVIVE, id) and site.incense == 50, "No duplicates")
	check(t.cancel(site) and game.treasury == FUNDS and site.incense == 100 and game.inns.pool[id] == 8, "Revival refund")
	var price := t.revive_price(id)
	check(t.start(site, Temple.REVIVE, id) and game.treasury == FUNDS - price, "Revival payment")
	check(game.temples.start(other, 1), "Parallel folk rite")
	t.tick(1)
	var afflicted_id := game.units.find(afflicted)
	t.disasters[0][3] = 2
	t.disasters[0][4] = 2
	afflicted.clear_orders()
	afflicted.set_meta("plague_city", 0)
	afflicted.set_meta("riot_city", 0)
	if not await _resume():
		return
	t = game.temples
	if not check(t.jobs.has(site) and t.jobs[site].elapsed == 1 and site.incense == 50
			and game.treasury == FUNDS - price and t.fortune == Temple.START_FORTUNE + 3, "Restored job and nation"):
		return
	check(t.relief[0].size() == 2 and t.relief[0][6][2] == 50 and t.relief[0][7][2] == 100, "Restore relief, clear folk rites")
	afflicted = game.units[afflicted_id]
	check(afflicted.has_meta("plague_city") and afflicted.has_meta("riot_city"), "Restore infected and rioting workers")
	t._apply(0, 3)
	t._apply(0, 4)
	t.disasters[0] = {6: 1, 7: 1}
	var people := game.residents
	var security := game.public_order
	var morale := game.morale
	game.stocks[0].amounts.grain = 200
	game.TempleDisasters.advance(game, game.TempleDisasters.PERIOD, func(): return 0)
	check(game.stocks[0].count("grain") == 180 and game.residents == people - floori(people / 30.0), "Bandit and migration losses")
	check(game.morale == morale and game.public_order == security - floori(floori(security / 3.0) * 0.5), "Partial and full relief settlement")
	check(t.relief[0].is_empty() and t.disasters[0].is_empty(), "Clear finished events")
	game.TempleDisasters._city_day(game, game.first_building("office", 0, 0), 5 * game.TempleDisasters.WEEK, func(): return 0, {27: true})
	check(t.disasters[0].has(6) and not t.disasters[0].has(7), "Yugong prevents migration")
	check(site._temple_lights[0].visible, "Restore progress lighting")
	check(t.jobs.size() == 2 and t.bonuses[0][7] > 0, "Restore concurrent job and active bonus")
	for j in 2000:
		t.tick(j + 1)
	var living := game.units.filter(func(u): return u.alive and u.get_meta("person_id", -1) == id)
	var greeting: Control = ui.worker_hud.greeting
	check(greeting.line in greeting.REVIVAL_LINES, "Revival has a separate response bank")
	check(living.size() == 1 and not game.inns.pool.has(id) and not t.jobs.has(site), "One revived general")
	for j in 60:
		t.tick(156 + j * Temple.PERIOD)
	check(t.multiplier(0, 7) == 1 and site.incense == 100, "Timeout and incense cap")
