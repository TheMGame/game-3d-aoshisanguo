extends "res://test/temple_test.gd"
## Godot --headless --path client --script res://test/temple_progress_test.gd


func _play() -> void:
	check(_place("house", Vector2i(78, 23)) != null, "House")
	check(_place("inn", Vector2i(51, 30)) != null, "Inn")
	site = _place("temple", Vector2i(74, 35))
	if not check(site != null, "Temple"):
		return
	var t := game.temples
	var veteran: RtsUnit = game.units.filter(func(u): return u.kind == "general" and u.side == 0)[0]
	var id: int = veteran.get_meta("person_id")
	var base_price := t.revive_price(id)
	veteran.restore_combat(4, 27)
	var skill := veteran.unlocked_skills[0]
	check(veteran.magic.improve(veteran, skill), "Invest a skill point before the general dies")
	var stats := veteran.data.duplicate()
	var price := floori(Temple.Inn.fee(stats, 100) / 5.0)
	game.combat._hit(veteran, 100000)
	check(t.candidates() == [id] and t.revive_price(id) == price and price > base_price,
			"Charge for the fallen general's level and attributes")
	check(game.config.generals[id].level == 1, "Keep the shared template unchanged")
	var data := Snapshot.new().capture(ui)
	var progress: Dictionary = data.temple.revival_progress
	progress[id] = Vector2i(4, RtsUnit.Progress.limit(true, 4))
	check(Snapshot.valid(data), "Allow a pending promotion")
	for invalid in [Vector2i(0, 0), Vector2i(10, 0), Vector2i(4, -1), Vector2i(4, 61), Vector2i(9, 0)]:
		progress[id] = invalid
		check(not Snapshot.valid(data), "Reject invalid progress %s" % invalid)
	progress.erase(id)
	progress[-1] = Vector2i(1, 0)
	check(not Snapshot.valid(data), "Reject progress without a fallen or reserved general")
	data.temple.erase("revival_progress")
	check(not Snapshot.valid(data), "Reject fallen skill ranks without a corresponding level")
	data.temple.erase("revival_ranks")
	check(Snapshot.valid(data), "Accept a legacy temple save")
	if not await _resume():
		return
	t = game.temples
	var preview := t.revival_stats(id)
	for field in ["level", "experience", "intelligence", "strength", "leadership"]:
		check(preview[field] == stats[field], "Restore revival preview " + field)
	ui._choose([] as Array[RtsUnit], false)
	ui.selected_building = site
	ui._refresh_text()
	await process_frame
	var panel: Control = ui.worker_hud.opening.temple
	_click(panel.commands[2])
	await process_frame
	_click(panel.roster, Vector2(24, 9))
	game.treasury = price - 1
	panel.sync(site)
	check(panel.person == id and panel.confirm.disabled, "Disable revival below the veteran's price")
	game.treasury = FUNDS
	panel.sync(site)
	_click(panel.confirm)
	if not check(t.jobs.has(site) and game.treasury == FUNDS - price, "Pay for revival from the panel"):
		return
	t.tick(1)
	if not await _resume():
		return
	t = game.temples
	check(t.cancel(site) and game.treasury == FUNDS and site.incense == 90, "Refund the restored price")
	check(t.candidates() == [id] and t.revival_stats(id) == preview, "Cancellation retains progress")
	if not check(t.start(site, Temple.REVIVE, id), "Restart revival"):
		return
	for step in range(1, 2002):
		t.tick(step)
	var living := game.units.filter(func(u): return u.alive and u.get_meta("person_id", -1) == id)
	if not check(living.size() == 1 and t.revival_progress.is_empty(), "Consume the record on revival"):
		return
	veteran = living[0]
	check(veteran.combat_level == 4 and veteran.combat_xp == 27, "Restore level and XP")
	check(veteran.magic.ranks.get(skill) == 1 and veteran.magic.points(4) == 5 and t.revival_ranks.is_empty(),
			"Restore invested points once after death, save, cancel, save, restart")
	check(veteran.health == stats.hp and veteran.data.hp == stats.hp, "Full HP at the restored level")
	veteran.restore_combat(9, 120)
	game.combat._hit(veteran, 100000)
	check(t.revival_stats(id).experience == 120 and Snapshot.valid(Snapshot.new().capture(ui)),
			"Remember a second death at the level cap")
	game.inns.pool[id] = 0
	t.tick(Temple.Inn.PERIOD)
	check(t.revival_progress.is_empty() and t.revival_ranks.is_empty() and t.candidates().is_empty(), "Release expired records")
