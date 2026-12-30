extends SceneTree
## Godot --headless --path client --script res://test/stable_test.gd

const Stable := preload("res://scripts/rts/economy/stable.gd")
const Opening := preload("res://scripts/rts/map/multi03_opening.gd")
const Lobby := preload("res://ui/rts/skirmish_lobby.gd")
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
	print("Stable: %d/%d checks passed" % [checks - failures, checks])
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
	store.directory = "user://stable_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var saved := store.write(ui, "马棚")
	if not check(not saved.is_empty(), "Save stable jobs " + store.error):
		return false
	var loaded := await store.load_game(ui, saved.id)
	store.remove(saved.id)
	DirAccess.remove_absolute(store.directory)
	if not check(loaded, "Load stable jobs " + store.error):
		return false
	ui = current_scene
	game = ui.get_node("Match")
	_freeze()
	site = game.first_building("stable", 0, 0)
	return check(site != null, "Restore the same stable")


func _preview(key: String) -> void:
	if "--preview" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../temp/stable_" + key + ".png")


func _play() -> void:
	check(_place("farm", Vector2i(78, 23)) != null, "Farm")
	site = _place("stable", Vector2i(74, 35))
	if not check(site != null, "Stable"):
		return
	var stock := game.stocks[0]
	stock.amounts.wood = 10000
	stock.amounts.grain = 10000
	game.treasury = FUNDS
	ui._choose([] as Array[RtsUnit], false)
	ui.selected_building = site
	ui._refresh_text()
	await process_frame
	var panel: Control = ui.worker_hud.opening
	check(not Stable.enqueue(game, site, true), "Warhorse locked")
	_click(panel._orders.get_child(0))
	if not check(site.queue.size() == 1, "Breed button"):
		return
	Stable.advance(game, site)
	check(game.treasury == FUNDS, "No charge without a hand")
	var worker := game.spawn_unit("worker", 0, 0, game._spawn_point(site))
	game.center_camera(site.position)
	ui._choose([worker] as Array[RtsUnit], false)
	await process_frame
	ui._context(game.camera().unproject_position(site.position), site.position, 0, false)
	if not check(worker.assigned == site and ui.selected_building == site, "Right click to assign"):
		return
	for i in 400:
		game._advance_step(game.STEP_SECONDS)
		if site.queue[0].paid:
			break
	if not check(worker.indoors and game.treasury == FUNDS - 40, "Worker arrives, payment"):
		return
	game.paused = true
	Stable.advance(game, site)
	check(site.queue[0].work == 0 and not Stable.cancel(game, site, 0), "Paused")
	game.paused = false
	for i in 9:
		check(Stable.enqueue(game, site, false), "Queue")
	for i in 300:
		Stable.advance(game, site)
	check(not Stable.enqueue(game, site, false), "Full")
	ui._refresh_text()
	await process_frame
	await _preview("queue")
	_click(panel._queue[4])
	check(site.queue.size() == 9 and game.treasury == FUNDS - 40, "Cancel unpaid")
	check(Stable.cancel(game, site, 0) and game.treasury == FUNDS, "Refund")
	site.queue.clear()
	for item in game.research._projects:
		if item.family == 10 and item.slot == 1:
			game.research._complete(item)
	if not check(Stable.enqueue(game, site, true), "Manual unlocks warhorse"):
		return
	game.treasury = 0
	Stable.advance(game, site)
	check(not site.queue[0].paid and stock.amounts.wood == 10000 and stock.amounts.grain == 10000, "Wait for funds")
	game.treasury = FUNDS
	Stable.advance(game, site)
	Stable.advance(game, site)
	check(game.treasury == FUNDS - 60 and stock.amounts.grain == 9963 and stock.amounts.wood == 9985, "War costs")
	var done: int = site.queue[0].work
	check(done == 10 + worker.labor_level, "Labor contribution")
	for item in game.research._projects:
		if item.family == 7 and item.slot == 1:
			game.research._complete(item)
	Stable.advance(game, site)
	check(site.queue[0].work == done * 2 + 2, "Research applies to current job")
	done = site.queue[0].work
	if not await _resume():
		return
	check(site.queue[0].work == done and site.queue[0].paid, "Paid progress persists")
	for i in 1000:
		Stable.advance(game, site)
		if site.queue.is_empty():
			break
	var horse := game.units.back() as RtsUnit
	if not check(horse.kind == "horse" and horse.warhorse and horse.health == 130 and horse.alive, "Delivery"):
		return
	ui._choose([horse] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	horse.play("walk")
	check(horse._model.current_action == "walk", "Horse walks")
	var rider := game.spawn_unit("swordsman", 0, 0, horse.position)
	var base := rider.travel_speed()
	game.center_camera(horse.position)
	ui._choose([rider] as Array[RtsUnit], false)
	await process_frame
	ui._context(game.camera().unproject_position(horse.position + Vector3.UP), horse.position, 0, false)
	check(not rider.orders.is_empty() and rider.orders[0].kind == RtsOrder.Kind.MOUNT, "Right click to approach")
	for i in 180:
		game._advance_step(game.STEP_SECONDS)
		if rider.mount != null:
			break
	if not check(rider.mount == horse and not horse.alive and rider.travel_speed() > base, "Ride"):
		return
	rider.play("walk")
	check(rider._model.current_action == "mounted_walk", "Ride clip")
	rider.strike()
	check(rider._model.current_action == "mounted_attack", "Melee clip")
	game.combat._hit(rider, 17)
	check(horse.health == 122 and rider.health == rider.data.hp - 9, "Split hit")
	game.combat._hit(rider, 20, false, 1, Vector3.INF, "swordsman")
	check(horse.health == 102 and rider.health == rider.data.hp - 10, "Sword vs saddle")
	check(RtsCombat._horse_damage(20, "spearman") == 10 and RtsCombat._horse_damage(80, "spearman") == 2
			and RtsCombat._horse_damage(80, "gold_spearman") == 2 and RtsCombat._horse_damage(80, "axeman") == 2,
			"Both spear grades and elite axe share by forty, with the small hit fallback")
	game.combat._hit(rider, 20, false, 1, Vector3.INF, "archer")
	check(horse.health == 100 and rider.health == rider.data.hp - 28, "Bow vs saddle")
	game.center_camera(rider.position)
	ui._choose([rider] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	await _preview("mounted")
	if not await _resume():
		return
	rider = game.units.back()
	horse = rider.mount
	if not check(horse != null and horse.health == 100 and not horse.alive, "Save saddle"):
		return
	game.temples._apply(0, 9)
	check(horse.health == 130, "Rite heals mount")
	ui._choose([rider] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	_click(ui.worker_hud.opening._orders.get_child(1))
	check(horse.alive and rider.travel_speed() == base, "Dismount button")
	worker = site.reserved_jobs.keys()[0]
	check(game.abandon_work(worker) and worker.visible, "Leave stable")
	var capacity := worker.carry_capacity()
	check(game.command(worker, RtsOrder.new(RtsOrder.Kind.MOUNT, 0, horse.position, horse)), "Lead horse")
	for i in 250:
		game._advance_step(game.STEP_SECONDS)
		if worker.mount != null:
			break
	check(worker.mount == horse and worker.carry_capacity() > capacity, "Pack capacity")
	ui._choose([worker] as Array[RtsUnit], false)
	ui._refresh_text()
	await process_frame
	_click(ui.worker_hud.commands.get_node("unhitch"))
	check(horse.alive and worker.carry_capacity() == capacity, "Unhitch button")
	for kind in ["archer", "crossbowman"]:
		var shooter := game.spawn_unit(kind, 0, 0, horse.position)
		shooter.position = horse.position
		game.command(shooter, RtsOrder.new(RtsOrder.Kind.MOUNT, 0, horse.position, horse))
		game._advance_step(game.STEP_SECONDS)
		var aim := shooter.position + Vector3(6, 1, 0)
		check(shooter.mount == horse and shooter.ready_bow(worker, aim), "Ready " + kind)
		check(shooter.draw_bow(aim, 2.0).is_finite(), "Release " + kind)
		check(Stable.release(game, shooter), "Release mount " + kind)
	horse.health = 25
	game.temples._apply(0, 9)
	check(horse.health == 130, "Rite heals loose horse")
	check(Stable.enqueue(game, site, false), "Restart")
	game.command(worker, RtsOrder.new(RtsOrder.Kind.WORKSHOP, 0, site.position, site))
	for i in 300:
		game._advance_step(game.STEP_SECONDS)
		if worker.indoors:
			break
	site.repeat_recruit = true
	site.rally = game.maps[0].cell_center(game.maps[0].world_to_cell(horse.position))
	Stable.advance(game, site)
	site.queue[0].work = 9999
	Stable.advance(game, site)
	var normal := game.units.back() as RtsUnit
	check(normal.kind == "horse" and not normal.warhorse and normal.health == 90 and not normal.orders.is_empty(), "Rally")
	check(site.queue.size() == 1 and not site.queue[0].paid, "Repeat returns to tail")
	rider.position = horse.position
	game.command(rider, RtsOrder.new(RtsOrder.Kind.MOUNT, 0, horse.position, horse))
	game._advance_step(game.STEP_SECONDS)
	rider.health = 1
	game.combat._hit(rider, 2)
	check(not rider.alive and horse.alive and horse.health == 129, "Horse survives rider")
	var guard := game.spawn_unit("spearman", 0, 0, horse.position)
	guard.position = horse.position
	game.command(guard, RtsOrder.new(RtsOrder.Kind.MOUNT, 0, horse.position, horse))
	game._advance_step(game.STEP_SECONDS)
	game.combat._hit(guard, 130, false, 1, Vector3.INF, "swordsman")
	check(guard.alive and guard.mount == null and not horse.alive and not guard._model.horse.visible, "Horse dies first")
