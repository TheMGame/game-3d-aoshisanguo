extends SceneTree
## Godot --headless --path client --script res://test/arsenal_production_test.gd

const Arsenal := preload("res://scripts/rts/economy/arsenal_production.gd")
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
	game.skirmish.merge({"map": 2, "cities": 4, "ai": 0, "fog": false,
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
	print("Arsenal production: %d/%d checks passed" % [checks - failures, checks])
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


func _balance(paid: int) -> bool:
	var price: Dictionary = game.config.units.ballista.cost
	return game.treasury == FUNDS - int(price.gold) * paid \
			and game.stocks[0].count("wood") == FUNDS - int(price.wood) * paid \
			and game.stocks[0].count("iron") == FUNDS - int(price.iron) * paid


func _button(label: String) -> Button:
	for button: Button in ui._command_row.get_children():
		if button.tooltip_text.begins_with(label):
			return button
	return null


func _click(card: Control) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = card.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = down
		root.push_input(event, true)


func _resume() -> bool:
	var store := Store.new()
	store.directory = "user://arsenal_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var saved := store.write(ui, "兵器厂制造")
	if not check(not saved.is_empty(), "Save production orders " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load production orders " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	site = game.first_building("arsenal", 0, 0)
	return check(site != null, "Restore the same arsenal")


func _validate_snapshot() -> void:
	var data := Snapshot.new().capture(ui)
	var row: Dictionary = data.structures[game.structures.find(site)]
	check(Snapshot.valid(data), "Accept a partly built vehicle and an untouched tail")
	row.queue[1].paid = true
	check(not Snapshot.valid(data), "Reject prepaid tail in a new queue")
	row.queue[1].erase("paid")
	check(Snapshot.valid(data), "Accept old prepaid ballista")
	row.queue[1].paid = false
	row.queue[1].remaining -= game.STEP_SECONDS
	check(not Snapshot.valid(data), "Only the head can have progressed")
	row.queue[1].remaining = row.queue[1].duration
	row.queue[0].remaining = 0.0
	check(Snapshot.valid(data), "A completed order can wait at a blocked exit")
	row.queue[0].unit = 0
	check(not Snapshot.valid(data), "A manufacturing order cannot borrow an existing soldier")
	row.queue[0].erase("unit")
	row.queue[0].cost.wood = -1
	check(not Snapshot.valid(data) and site.queue[0].cost.wood > 0, "Reject a bad price without mutating the live queue")
	row.queue.clear()
	check(Snapshot.valid(data), "Old saves with an idle arsenal still load")


func _play() -> void:
	if not check(game.config.units.has("ballista"), "Skirmish has the ballista definition"):
		return
	for entry in [["farm", Vector2i(75, 38)], ["workshop", Vector2i(78, 22)], ["academy", Vector2i(51, 35)]]:
		if not check(_place(entry[0], entry[1]) != null, "Place " + str(entry[0])):
			return
	site = _place("arsenal", Vector2i(96, 20), false)
	if not check(site != null and not Arsenal.enqueue(game, site), "Unfinished arsenals cannot take orders"):
		return
	game.economy.work_hp[site] = site.data.hp
	game._tick_structures(game.STEP_SECONDS, true)
	game.economy.work_hp.clear()
	check(not Arsenal.enqueue(game, site, "ladder"), "No production without a worker")
	var worker := game.spawn_unit("worker", 0, 0, game._spawn_point(site))
	ui._choose([worker] as Array[RtsUnit], false)
	await process_frame
	ui._context(game.camera().unproject_position(site.position), site.position, 0, false)
	for i in 400:
		game._advance_step(game.STEP_SECONDS)
		if worker.indoors:
			break
	if not check(worker.indoors and ui.selected_building == site, "Assign worker by right click"):
		return
	check(not Arsenal.enqueue(game, site), "Ballista requires research")
	game.research._complete({"family": 26, "slot": 1})
	game.research.revision += 1
	ui._refresh_text()
	await process_frame
	var make := _button("制造三弓床弩")
	if not check(make != null and make.is_visible_in_tree() and make.icon != null, "Manufacturing command and icon"):
		return
	var stock := game.stocks[0]
	stock.amounts.wood = FUNDS
	stock.amounts.iron = FUNDS
	game.treasury = 0
	_click(make)
	check(site.queue.size() == 1 and not site.queue[0].paid and stock.count("wood") == FUNDS and stock.count("iron") == FUNDS,
			"Insufficient gold cannot debit any materials")
	Arsenal.cancel(game, site)
	game.treasury = FUNDS
	ui._refresh_text()
	await process_frame
	_click(_button("制造三弓床弩"))
	if not check(site.queue.size() == 1 and _balance(1), "The command prepays one ballista"):
		return
	for i in range(1, Arsenal.CAPACITY):
		check(Arsenal.enqueue(game, site), "Enqueue vehicle %d" % (i + 1))
	ui._refresh_text()
	var full := _button("制造三弓床弩")
	check(not Arsenal.enqueue(game, site) and _balance(1) and full != null and full.disabled,
			"A full queue blocks further payment")
	for i in Arsenal.CAPACITY - 2:
		game.cancel_job(site)
	ui._refresh_text()
	if not check(site.queue.size() == 2 and _balance(1), "Cancelling unpaid orders never credits resources"):
		return
	var duration: float = game.config.units.ballista.seconds
	game.advance(duration * 0.25)
	ui._refresh_text()
	await process_frame
	var card: TextureRect = ui.worker_hud.opening._queue[0]
	check(card.is_visible_in_tree() and is_equal_approx(card.material.get_shader_parameter("progress"), 0.25)
			and site.queue[1].remaining == duration, "The production card shows progress for the first vehicle only")
	_click(card)
	if not check(site.queue.size() == 1 and _balance(0) and site.queue[0].remaining == duration,
			"Cancelling a partly built head returns its price and preserves the next job"):
		return
	check(Arsenal.enqueue(game, site), "Requeue a second vehicle")
	game.paused = true
	game.advance(duration)
	check(not Arsenal.cancel(game, site) and not Arsenal.enqueue(game, site) and _balance(0)
			and site.queue[0].remaining == duration, "Pause freezes production and mutations")
	game.paused = false
	var rally := game.units[0].position
	ui._context(Vector2.ZERO, rally, 0, false)
	check(site.rally.is_equal_approx(rally), "Right click sets the vehicle muster point")
	game.advance(duration * 0.5)
	_validate_snapshot()
	var original_count := game.unit_count(0)
	if not await _resume():
		return
	if not check(ui.selected_building == site and site.queue.size() == 2 and _balance(1)
			and is_equal_approx(Arsenal.progress(site), 0.5) and site.rally.is_equal_approx(rally),
			"Restore selection, rally, prepaid balance and head progress"):
		return
	game.advance(duration * 0.5 - game.STEP_SECONDS)
	check(game.unit_count(0) == original_count, "No premature vehicle")
	game.advance(game.STEP_SECONDS)
	if not check(game.unit_count(0) == original_count + 1 and site.queue.size() == 1 and _balance(1),
			"One completed vehicle, second job not charged yet"):
		return
	var vehicle: RtsUnit = game.units.back()
	check(vehicle.kind == "ballista" and vehicle._model is RtsUnit.Ballista and vehicle.side == site.side
			and vehicle.map_index == site.map_index and not vehicle.orders.is_empty()
			and vehicle.orders[0].point.is_equal_approx(rally), "A working ballista leaves for the saved rally")
	game.advance(duration - game.STEP_SECONDS)
	if not check(site.queue.size() == 1 and is_equal_approx(site.queue[0].remaining, game.STEP_SECONDS),
			"The second order still needs its final production tick"):
		return
	# Exits follow the offset foundation runs, which extend beyond the model's fit box.
	var region := game.maps[site.map_index]
	var blocked := site.foundation_bounds().grow(1)
	region.occupy(blocked, 1)
	check(region.reachable_contact(site.occupied, game._spawn_point(site), [], site.areas) == Vector2i(-1, -1),
			"No foundation edge offers an exit while blocked")
	game.advance(game.STEP_SECONDS)
	check(site.queue.size() == 1 and site.queue[0].remaining == 0 and game.unit_count(0) == original_count + 1,
			"Complete on schedule even with no exit")
	game.advance(game.STEP_SECONDS * 2)
	region.occupy(blocked, -1)
	if not check(site.queue.size() == 1 and site.queue[0].remaining == 0 and _balance(2)
			and game.unit_count(0) == original_count + 1,
			"Keep completed work when every exit is blocked"):
		return
	if not await _resume():
		return
	check(_balance(2) and game.units.back().kind == "ballista" and site.queue.size() == 1
			and site.queue[0].remaining == 0,
			"Save and restore a deployed ballista alongside a waiting one")
	game.advance(game.STEP_SECONDS * 2)
	check(site.queue.is_empty() and _balance(2) and game.unit_count(0) == original_count + 2
			and game.units.filter(func(u): return u.kind == "ballista").size() == 2,
			"Opening the exit delivers exactly one waiting vehicle")
