extends SceneTree
## Godot --headless --path client --script res://test/barracks_drills_test.gd

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var mission: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/mission.json"))
	for kind in ["barracks", "spear_barracks", "bow_barracks"]:
		var site := RtsStructure.new()
		root.add_child(site)
		var definition: Dictionary = mission.buildings[kind]
		site.configure(kind, 0, 0, definition, false)
		var fx := site.drills
		fx.advance(0.5, 1)
		check(not fx.running and fx._soldier == null, "No training while under construction")
		site.advance_work(definition.seconds)
		check(not fx._lamps.is_visible_in_tree() and fx._soldier == null, "No idle animated unit")
		fx.advance(0.0, 1)
		check(fx.running and fx._lamps.get_child_count() == (4 if kind == "barracks" else 2),
				"Training lights the gates")
		check(fx._soldier.anim.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL,
				"Training pose is controlled by game time")
		match kind:
			"barracks":
				fx.advance(0.60, 1)
				check(fx._slash.is_visible_in_tree() and fx._chips.visible and fx._post.rotation.x > 0.0,
						"The blade strikes the post")
				fx.advance(6 * fx.POSE, 1)
				check(fx._slash.visible, "Two consecutive strikes")
				fx.advance(6 * fx.POSE, 1)
				check(not fx._slash.visible and fx._soldier.current_action == "idle", "Rest between sets")
			"spear_barracks":
				var energy := fx._light.light_energy
				fx.advance(fx.POSE, 1)
				check(fx._fire.is_visible_in_tree() and fx._light.light_energy != energy, "Flickering brazier")
				fx.advance(10 * fx.POSE, 1)
				check(is_equal_approx(fx._light.light_energy, energy), "Eleven poses repeat")
			"bow_barracks":
				fx.advance(0.80, 1)
				check(fx._arrow.is_visible_in_tree() and not fx._chips.visible, "Arrow leaves the bow")
				fx.advance(0.24, 1)
				for target: Vector3 in fx.TARGETS:
					check(fx._chips.visible and fx._chips.position.is_equal_approx(target),
							"Three bullseyes in sequence")
					fx.advance(fx.PERIOD, 1)
		var pose := fx._soldier.anim.current_animation_position
		await process_frame
		check(fx._soldier.anim.current_animation_position == pose, "Paused simulation freezes the drill")
		fx.advance(0.0, 0)
		check(not fx.running and not fx._soldier.is_visible_in_tree() and not fx._lamps.is_visible_in_tree(),
				"An empty yard extinguishes the lamps")
		if kind == "barracks":
			check(fx._post.is_visible_in_tree() and is_zero_approx(fx._post.rotation.x), "The wooden man stays")
		site.hide()
		fx.advance(0.3, 1)
		check(not fx.running, "Hidden sites stay inactive")
		site.free()
	print("Barracks drills: %d/%d checks passed" % [checks - failures, checks])
	quit(int(failures > 0))
