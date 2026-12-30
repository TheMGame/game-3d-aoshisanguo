class_name RtsUnit
extends Node3D

signal target_location_changed

const Occlusion := preload("res://scripts/rts/map/structure_occlusion.gd")
const SimRules := preload("res://scripts/sim/sim_rules.gd")
const WorkerLoad := preload("res://scripts/rts/units/worker_load.gd")
const WorkshopTools := preload("res://scripts/rts/units/workshop_tools.gd")
const FacilityMotion := preload("res://scripts/rts/units/facility_motion.gd")
const Ballista := preload("res://scripts/rts/units/ballista_model.gd")
const Fallen := preload("res://scripts/rts/units/fallen_soldier.gd")
const Progress := preload("res://scripts/rts/units/combat_progress.gd")
const Skills := preload("res://scripts/rts/units/general_skills.gd")
const SkillState := preload("res://scripts/rts/units/skill_state.gd")
# Normalized contact frames of the tools in farmer_work_rig.
const Motion := preload("res://scripts/rts/units/worker_motion.gd")
const TOOL_IMPACT := {"chop_tree_2": Motion.CONTACT / float(Motion.AXE), "kneel_hammer": 15.0 / 27.0, "shovel_swing": 0.675}
const REGULARS := Progress.REGULARS
const ELITES := Progress.ELITES
const ARTILLERY := ["ballista", "catapult", "thunder_cart"]
const UTILITY := ["supply_cart", "ladder", "lantern_cart", "kite_cart"]
const ENGINES := ARTILLERY + UTILITY
const RANGED := ["archer", "crossbowman"] + ARTILLERY
const SOLDIERS := Progress.SOLDIERS
const MILITARY := SOLDIERS + ["general", "commander"] + ARTILLERY
# The last visual layer is drawn once as a translucent group on the ramp.
const RAMP_LAYER := 1 << 19
# Contact poses in the 30 fps melee clips. The axe's second swing ends the attack.
const CONTACT_FRAME := {"swordsman": 17, "spearman": 25, "axeman": 13, "gold_spearman": 12,
		"warrior": 8, "mystic": 8, "defender": 15, "strategist": 17}
# 607D9F / 5F1530 start group 49 on foot or 57 mounted. Only the
# mystic chooses among three gestures, spaced sixteen groups apart.
const CAST_CLIPS := {"warrior": ["spear_lift"], "defender": ["blade_raise"],
		"mystic": ["staff_invoke", "staff_sweep", "staff_salute"], "strategist": ["sword_raise"]}
# 4CCE50 releases on entering the last pose, not on finishing it.
const CAST_FRAME := {"warrior": 18, "defender": 12, "mystic": 30, "strategist": 12}

enum Walk { BLOCKED, MOVING, ARRIVED }

const HorseModel := preload("res://scripts/rts/units/horse_model.gd")
const ShipModel := preload("res://scripts/rts/units/ship_model.gd")
var deployed := false
var flight := 0.0
var flight_goal := Vector3.ZERO
var passengers: Array[RtsUnit] = []
var aboard: RtsUnit
var warhorse := false
var mount: RtsUnit
var pack_horses: Array[RtsUnit] = []
var pack_leader: RtsUnit
var pack_goods := ""
var _pack: CharacterModel
var kind: String
var side: int:
	set(value):
		side = value
		target_location_changed.emit()
var map_index: int:
	set(value):
		map_index = value
		target_location_changed.emit()
var data: Dictionary
var health: float
var _base_stats: Dictionary
var research: RefCounted:
	set(value):
		research = value
		refresh_research()
var alive := true
# Temporary soldiers keep a military body, never a second tavern identity.
var summon_id := -1
var ai_title_checked := false
var remains: Fallen
var in_training := false
var training := 100.0
var combat_level := 1
var combat_xp := 0
var unlocked_skills: Array[int] = []
var magic := SkillState.new()
var stamina := 100.0
# 5E6EEF and 5F4870. Keep the last ration check until the later condition tick.
var combat_condition := 50
var lacks_rations := false
# A title and a civil appointment occupy separate slots. A negative loyalty
# override retains the person's starting value, including on older saves.
var military_title := -1
var military_loyalty := -1:
	set(value):
		military_loyalty = value
		if kind == "general" and not data.is_empty():
			data.loyalty = value if value >= 0 else int(_base_stats.get("loyalty", 100))
var orders: Array[RtsOrder] = []
var labor_level := 1
var labor_xp := 0
var cargo_material := 0
var material_kind := "wood"
var indoors := false
var garrison_gate: Node3D
# The same physical position survives Stop and replacement orders. Negative
# offsets measure the remaining distance up the ramp to the wall walk.
var wall_lane := -1
var wall_offset := 0.0
var interior: RtsStructure
var plot_index := -1
var plot_retry := 0.0
var entered_facility := false
var processing_goods := false:
	set(value):
		if processing_goods and not value and _tools != null:
			_tools.stop()
		processing_goods = value
var _tools: WorkshopTools
var _station_lane: Array[Vector3] = []
var _station_index := 0
var _station_slot := -1
var resting := false
var farm_working := false
var cargo_food := 0
var cargo_wine := 0
var work_time := 0.0
var harvest_clock := 0.0
var swing_steps := 0
var felling := false
var cutting_tree: WoodSource
var return_delay := 0.0
var labor_progress := 0
var field_steps := 0
var field_stand := Vector2i(-1, -1)
var field_action := ""
var collecting_plot := false
var waiting_material := false
var delivery_target: RtsStructure
var unload_time := 0.0
var _lowering := -1.0
var _load_visual: WorkerLoad
var _chips: CPUParticles3D
var _shaft: WoodSource
var _shaft_progress := 0.0
var _shaft_platform := Vector3.ZERO
var _mining := false
var _before_impact := false
var cooldown := 0.0
var bow_target: Node3D
var _draw_time := 0.0
var _release_time := 0.0
var _shot_clip := "shoot"
var _nocked_arrow: Node3D
var hungry := false
var home_city := 0
var commander: RtsUnit
enum Stance { ATTACK, GUARD, MANUAL, REST }
var stance := Stance.ATTACK
var guard_map := -1
var guard_origin := Vector3.ZERO
var returning_to_post := false
var assigned: RtsStructure
var transient_target: Node3D
var intent := ""
var approach_area := Rect2i()
var approach_goal := Vector2i(-1, -1)
var work_retry_at := 0.0
var contact_target: RtsUnit
# Transient steering state. Only the accepted route and position belong in saves.
var move_slot := Vector2i(-1, -1)
var crowd_radius := 0.0
var crowd_comfort := 0.0
var crowd_motion := Vector2.ZERO
var crowd_side := 0.0
var crowd_turn := 0.0
var crowd_ticks := 0
var crowd_phase := -1
var crowd_stuck := 0
var crowd_last := Vector2.INF
var crowd_clock := -1
const StonePorter := preload("res://scripts/rts/units/stone_porter.gd")
var stone_pose: StonePorter
var _model: CharacterModel
var _capture_meshes: Array[Node] = []
var _shadows: Array[MeshInstance3D] = []
static var _shadow_shader: Shader
var _capture_layers := 0
var display_scale := 1.0
var _ring: MeshInstance3D
var _route: Array[Vector2i] = []
var _goal := Vector2i(-1, -1)
var clearing_site: RtsStructure
var _index := 0
var _retry := 0.0
var _subpixel := 0
var _previous_pace := 0


func set_warhorse(profile: Dictionary) -> void:
	warhorse = true
	data = _base_stats.duplicate()
	data.model_id = profile.model_id
	data.label = "战马"
	data.hp = profile.hp
	health = float(data.hp)
	HorseModel.coat(_model, true)


func set_mount(animal: RtsUnit) -> void:
	mount = animal
	if kind == "worker":
		if mount != null and _pack == null:
			_pack = HorseModel.new()
			_model.add_child(_pack)
			_pack.setup("")
			_pack.position = Vector3(0.74, 0, 0.58)
		if _pack != null:
			_pack.visible = mount != null
			if mount != null:
				HorseModel.coat(_pack, mount.warhorse)
	else:
		_shot_clip = "attack" if kind == "crossbowman" else "shoot"
		if mount != null:
			_shot_clip = "mounted_" + _shot_clip
		if kind in RANGED:
			var frames: Array = _model.action_info(_shot_clip).get("frame_times", [])
			if not frames.is_empty():
				_release_time = float(frames[mini(3, frames.size() - 1)] if kind == "crossbowman" else frames.back())
		cancel_bow()
		_model.play("mounted_idle" if mount != null else "idle")
		if mount != null and _model.horse != null:
			HorseModel.coat(_model.horse, mount.warhorse)
	if data.get("multi03_occlusion", false):
		_capture_meshes = _model.find_children("*", "MeshInstance3D", true, false)
		for mesh: MeshInstance3D in _capture_meshes:
			mesh.layers |= _capture_layers


func collision_radius() -> float:
	if kind == "horse" or mount != null:
		return 0.48
	if kind in ENGINES:
		return 0.70
	if _model != null and _model.horse != null and _model.horse.visible:
		return 0.48
	if kind == "worker":
		return 0.30
	if kind == "general" or kind == "commander":
		return 0.40
	return 0.38 if kind in ELITES else 0.35


func comfort_radius() -> float:
	match collision_radius():
		0.30: return 0.42
		0.35: return 0.46
		0.38: return 0.50
		0.40: return 0.55
		0.48: return 0.65
		_: return 0.90


func supply_limit() -> int:
	# 46A540 / 50B594 / 4E92D7. Food and wine each get this much space,
	# both on the road and after setting up camp.
	return 400 + (research.modifier(22) if research != null else 0)


func stamina_limit() -> int:
	return 130 + 20 * combat_level if kind == "general" else 100


func stamina_points() -> int:
	return roundi(stamina * stamina_limit() / 100.0)


func change_stamina(amount: int) -> void:
	# Saves and the barracks UI store percentages. Combat works in whole points.
	var cap := stamina_limit()
	stamina = 100.0 * clampi(stamina_points() + amount, 0, cap) / cap
	hungry = lacks_rations and stamina_points() < 20


func spend_stamina(amount: int) -> bool:
	if not alive or amount < 0 or stamina_points() < amount:
		return false
	change_stamina(-amount)
	return true


func is_ship() -> bool:
	return kind in ["reed_ship", "tower_ship"]


func _notification(what: int) -> void:
	if what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
		target_location_changed.emit()


func on_ground() -> bool:
	return not is_ship() and alive and not in_training and not indoors and garrison_gate == null and wall_lane < 0 and _shaft == null


func configure(unit_kind: String, team: int, region: int, stats: Dictionary) -> void:
	side = team
	map_index = region
	home_city = region
	change_role(unit_kind, stats)


func add_general_nameplate() -> void:
	if kind != "general" or _model.skeleton == null:
		return
	var nameplate := Label3D.new()
	nameplate.text = data.label
	nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	nameplate.font_size = 32
	nameplate.pixel_size = 0.019
	nameplate.position.y = 2.4 * display_scale
	add_child(nameplate)


func change_role(unit_kind: String, stats: Dictionary) -> void:
	set_mirrors(false)
	_tools = null
	_load_visual = null
	if kind != unit_kind:
		military_title = -1
		military_loyalty = -1
	# An elite upgrade re-equips the existing soldier. Recruitment starts a new career.
	if kind not in SOLDIERS or unit_kind not in SOLDIERS:
		combat_level = 1
		combat_xp = 0
		unlocked_skills.clear()
		magic = SkillState.new()
		stance = Stance.ATTACK
		guard_map = -1
		returning_to_post = false
	kind = unit_kind
	training = 0.0 if kind == "worker" else 100.0
	data = stats
	_base_stats = stats
	health = float(stats.hp)
	refresh_research()
	magic.mana = mana_limit()
	if _model != null:
		remove_child(_model)
		_model.queue_free()
	_pack = null
	match kind:
		"reed_ship", "tower_ship": _model = ShipModel.new()
		"horse": _model = HorseModel.new()
		"ballista": _model = Ballista.new()
		_: _model = preload("res://scripts/rts/units/siege_model.gd").new() if kind in ENGINES else CharacterModel.new()
	add_child(_model)
	display_scale = float(stats.get("display_scale", 1.0))
	_model.scale = Vector3.ONE * (1.30 if kind == "commander" else 1.16) * display_scale
	var asset := String(stats.model)
	var directory := "res://assets/characters/" + asset
	if is_ship():
		_model.build(kind == "tower_ship", stats.team_color)
	elif kind == "horse":
		_model.setup(directory)
	elif _model is Ballista:
		_model.scale = Vector3.ONE * display_scale
		_model.setup(directory)
	elif kind in ENGINES:
		_model.assemble(kind, stats.team_color)
	elif asset.is_empty() or not FileAccess.file_exists(directory.path_join(asset + ".json")) or not _model.setup(directory):
		_model.add_child(preload("res://scripts/rts/map/source_placeholder.gd").make(stats.label))
	if kind == "worker" and stats.get("worker_hud", false) and _model.anim != null:
		Motion.install(_model)
		# Bake once with the opening rig. Install tracks only when the tool nodes exist.
		if _model.props.has("SeedBasket"):
			FacilityMotion.prepare_library(_model)
		_model.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_model.anim.advance(0.0)
	_shot_clip = "attack" if kind == "crossbowman" else "shoot"
	_nocked_arrow = null
	if kind in RANGED:
		_nocked_arrow = _model.find_child("Bolt" if kind == "crossbowman" else "NockedArrow", true, false) as Node3D
	_release_time = 0.0
	if _nocked_arrow != null:
		var samples: Array = _model.action_info(_shot_clip).get("frame_times", [])
		if not samples.is_empty():
			# The crossbow hides its bolt at pose 3 (frame 15), before the recovery pose.
			_release_time = float(samples[3] if kind == "crossbowman" else samples.back())
	bow_target = null
	if stats.has("team_color"):
		_dress_team(stats.team_color)
	_capture_meshes.clear()
	if bool(stats.get("multi03_occlusion", false)):
		_capture_meshes = _model.find_children("*", "MeshInstance3D", true, false)
		for mesh: MeshInstance3D in _capture_meshes:
			mesh.layers |= _capture_layers
			if _capture_layers == RAMP_LAYER:
				mesh.set_layer_mask_value(1, false)
	else:
		Occlusion.reveal_character(_model)
	if _ring == null:
		_ring = _make_ring()
	_ring.scale = Vector3.ONE * display_scale * (1.65 if kind in ENGINES else 1.0)
	if stats.has("team_color"):
		_ring.material_override.albedo_color = stats.team_color


const CLOTHING := preload("res://scripts/rts/units/team_cloth.gdshader")
static var _rest_maps := {}


# Vertex-indexed rest positions follow the original skin and blend shapes.
# Only override the material on this instance. Equipment and the imported mesh stay intact.
func _dress_team(color: Color) -> void:
	if _model is Ballista:
		_model.set_livery(color)
		return
	for node: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or node.mesh.get_surface_count() != 1 or node.skin == null:
			continue
		var original := node.get_active_material(0) as StandardMaterial3D
		if original == null or original.albedo_texture == null:
			continue
		var fabric := original.resource_name
		if fabric not in ["farmer", "strategist"] and fabric not in SOLDIERS:
			continue
		var key := node.mesh.resource_path
		if key.is_empty():
			key = str(node.mesh.get_instance_id())
		if not _rest_maps.has(key):
			var vertices: PackedVector3Array = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var positions := Image.create_empty(256, ceili(vertices.size() / 256.0), false, Image.FORMAT_RGF)
			for i in vertices.size():
				positions.set_pixel(i % 256, i >> 8, Color(absf(vertices[i].x), vertices[i].y, 0))
			_rest_maps[key] = ImageTexture.create_from_image(positions)
		var cloth := ShaderMaterial.new()
		cloth.shader = CLOTHING
		cloth.set_shader_parameter("rest_map", _rest_maps[key])
		cloth.set_shader_parameter("base_map", original.albedo_texture)
		cloth.set_shader_parameter("team", color)
		cloth.set_shader_parameter("garment", 0 if fabric == "farmer" else (1 if fabric == "strategist" else 2))
		node.set_surface_override_material(0, cloth)


func set_team_color(color: Color) -> void:
	_ring.material_override.albedo_color = color
	if _model is Ballista:
		_model.set_livery(color)
		return
	for node: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or node.mesh.get_surface_count() == 0:
			continue
		var material := node.get_surface_override_material(0) as ShaderMaterial
		if material != null and material.shader == CLOTHING:
			material.set_shader_parameter("team", color)


func worker_modifier(family: int) -> int:
	if kind != "worker" or research == null:
		return 0
	return research.modifier(family)


func on_wall() -> bool:
	return wall_lane >= 0 and wall_offset >= 0.0


func sight_radius() -> int:
	# 443b80 / 5e8490. Workers also benefit from the archery sight bonus.
	if is_ship():
		return int(data.range)
	var base := int(data.get("sight", 10 if kind == "worker" else 12))
	if research != null and (kind == "worker" or kind in MILITARY or kind in UTILITY):
		base += research.modifier(20 if kind in ENGINES else 15)
	return base


func mana_limit() -> int:
	return SkillState.maximum(data.get("model_id", ""), combat_level) if kind == "general" else 0


func defense(ranged: bool) -> int:
	var value := research_defense(ranged) + int(data.get("shield" if ranged else "armour", 0))
	for effect: Dictionary in magic.ordered():
		value = maxi(0, value + int(effect.get("defense", 0)))
	return value


func research_defense(ranged: bool) -> int:
	# 5E8E40 / 4F0AC0 use shield for ranged attacks and armour for melee.
	if research == null or (kind not in MILITARY and kind not in UTILITY and not is_ship()):
		return 0
	if kind in ENGINES or is_ship():
		return research.modifier(18 if ranged else 19)
	return research.modifier(13 if ranged else 14)


func gain_combat_xp(amount: int) -> void:
	if not alive or summon_id >= 0 or amount <= 0 or (kind != "general" and kind not in SOLDIERS):
		return
	combat_xp = mini(combat_xp + amount, Progress.limit(kind == "general", combat_level))
	data.experience = combat_xp


func restore_combat(level: int, xp: int) -> void:
	var general := kind == "general"
	combat_level = clampi(level, 1, Progress.max_level(general))
	var limit := Progress.limit(general, combat_level)
	combat_xp = limit if combat_level == Progress.max_level(general) else clampi(xp, 0, limit)
	refresh_research()
	magic.mana = mana_limit()


func advance_combat_level() -> bool:
	var general := kind == "general"
	if not alive or summon_id >= 0 or (not general and kind not in SOLDIERS) or combat_level >= Progress.max_level(general):
		return false
	if combat_xp < Progress.limit(general, combat_level):
		return false
	restore_combat(combat_level + 1, 0)
	health = data.hp
	if general:
		stamina = 100.0
	return true


func refresh_research() -> void:
	if not alive or _base_stats.is_empty():
		return
	if is_ship():
		data = _base_stats.duplicate()
		if research != null:
			data.speed += research.modifier(16)
			data.range += research.modifier(20)
		return
	if kind in MILITARY or kind in UTILITY:
		# 5E9350 / 5E90D0 for troops, 4FD220 / 4F0A60 / 4FD260 for ballistas.
		# Both start from the shared, unmodified definition on each refresh.
		var old_hp := int(data.hp)
		data = _base_stats.duplicate()
		if kind == "supply_cart" and deployed:
			# 4E9D09 -> 42CE5D -> 42DC90. A deployed camp is class 36.
			var bonus: int = research.modifier(9) if research != null else 0
			if old_hp != int(data.camp_hp) + bonus:
				var scaled := SimRules.building_refresh_hp(old_hp, int(health), data.camp_hp, 36, bonus)
				health = maxi(1, scaled.current)
			data.hp = int(data.camp_hp) + bonus
		if research != null:
			var vehicle := kind in ENGINES
			var attack: int = research.modifier(17 if vehicle else 12)
			for key in ["damage", "min_damage", "max_damage"]:
				if data.has(key) and kind not in UTILITY:
					data[key] += attack
			if data.has("speed"):
				data.speed += research.modifier(16 if vehicle else 11)
			if kind in RANGED and data.has("range"):
				data.range += research.modifier(20 if vehicle else 15)
			if vehicle and data.has("period"):
				# 4F1B7B decrements the delay loaded from 4FD282 on each shot.
				data.period += research.modifier(21) * Motion.STEP
		if kind == "general" or kind in SOLDIERS:
			Progress.apply(data, kind == "general", combat_level)
			data.level = combat_level
			data.experience = combat_xp
		if summon_id == 35:
			for key in ["damage", "min_damage", "max_damage"]:
				data[key] = 0
		if kind == "general":
			if military_loyalty >= 0:
				data.loyalty = military_loyalty
			unlocked_skills = Skills.unlocked(get_meta("person_id", -1), data.get("model_id", ""), combat_level)
		return
	# 480820/444c30 refresh existing workers proportionally. The shared
	# role definition must keep the base HP for other factions and recruits.
	if kind != "worker" or _base_stats.hp <= 0:
		return
	var previous := int(data.hp)
	var maximum := int(_base_stats.hp) + worker_modifier(2)
	if maximum == previous:
		return
	data = data.duplicate()
	data.hp = maximum
	health = floorf(minf(health, maximum) * maximum / previous)


func carry_capacity(faction_carry_bonus := 0) -> int:
	return (2 if mount != null else 1) * SimRules.worker_carry_capacity(labor_level, faction_carry_bonus + worker_modifier(1))


## Share the live skin and skeleton. View-space offsets keep both silhouettes
## visible with the rotating camera, including when the rider changes direction.
func set_mirrors(enabled: bool) -> void:
	if not enabled:
		for copy in _shadows:
			if is_instance_valid(copy):
				_capture_meshes.erase(copy)
				copy.free()
		_shadows.clear()
		return
	if not _shadows.is_empty() or _model == null or _model.skeleton == null:
		return
	if _shadow_shader == null:
		_shadow_shader = Shader.new()
		_shadow_shader.code = """
shader_type spatial;
render_mode unshaded, shadows_disabled, skip_vertex_transform, depth_prepass_alpha;
uniform float shift;
uniform sampler2D surface_map : source_color, hint_default_white;
varying float height_phase;
void vertex() {
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	height_phase = (VERTEX.y - MODELVIEW_MATRIX[3].y) * 3.4;
	VERTEX.x += shift * (1.0 + 0.07 * sin(height_phase));
	NORMAL = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
}
void fragment() {
	vec4 surface = texture(surface_map, UV);
	float light = dot(surface.rgb, vec3(0.24, 0.62, 0.14));
	float edge = pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 3.0);
	ALBEDO = vec3(0.012, 0.033, 0.046) + light * vec3(0.36, 0.55, 0.62) + edge * vec3(0.14, 0.22, 0.19);
	ALPHA = surface.a * (0.42 + 0.06 * sin(height_phase) + edge * 0.08);
}
"""
	var sources := _model.find_children("*", "MeshInstance3D", true, false)
	for direction in [-1.0, 1.0]:
		for body: MeshInstance3D in sources:
			if body.skin == null or body.mesh == null or body.get_node_or_null(body.skeleton) != _model.skeleton:
				continue
			var tint := ShaderMaterial.new()
			tint.shader = _shadow_shader
			tint.set_shader_parameter("shift", direction * 0.54 * display_scale)
			var material := body.get_active_material(0)
			if material is StandardMaterial3D:
				tint.set_shader_parameter("surface_map", material.albedo_texture)
			elif material is ShaderMaterial and material.shader == CLOTHING:
				tint.set_shader_parameter("surface_map", material.get_shader_parameter("base_map"))
			var copy := MeshInstance3D.new()
			copy.name = "Mirror"
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			copy.material_override = tint
			copy.layers = body.layers
			copy.extra_cull_margin = 1.5 * display_scale
			copy.mesh = body.mesh
			copy.skin = body.skin
			body.add_child(copy)
			copy.skeleton = copy.get_path_to(_model.skeleton)
			_shadows.append(copy)
			_capture_meshes.append(copy)


func set_occlusion_capture_layers(bits: int) -> void:
	if bits == _capture_layers:
		return
	for mesh: MeshInstance3D in _capture_meshes:
		mesh.layers = (mesh.layers & ~_capture_layers) | bits
		if bits == RAMP_LAYER or _capture_layers == RAMP_LAYER:
			mesh.set_layer_mask_value(1, bits != RAMP_LAYER)
	_capture_layers = bits


func farm_status() -> String:
	if cargo_material > 0 and not collecting_plot:
		return "运送"
	if not entered_facility:
		return "进驻"
	if resting:
		return "待命" if assigned.reserved_jobs.get(self, "") == "" else "休工"
	if intent.begins_with("缺"):
		return intent
	if assigned.kind == "workshop":
		return intent if processing_goods else "赶路"
	if plot_index < 0:
		return "待开工"
	if not farm_working:
		return "赶路"
	return "养猪" if assigned.reserved_jobs[self] == "meat" else "种田"


func gain_labor(amount: int) -> void:
	var updated := SimRules.worker_gain_xp(labor_level, labor_xp, amount)
	labor_level = int(updated["level"])
	labor_xp = int(updated["experience"])


func can_patrol() -> bool:
	return (kind == "general" or kind in SOLDIERS) and summon_id < 0 and on_ground() and aboard == null \
			and not magic.controlled() and not magic.anchored() and not magic.locked()


func has_stances() -> bool:
	# 49CE84 and 49CF80 include classes 108, 109 and 111.
	return kind == "general" or kind in SOLDIERS or kind in ARTILLERY


func set_stance(value: Stance) -> void:
	if magic.controlled() or magic.anchored() or magic.locked():
		return
	if not has_stances():
		return
	stance = value
	guard_origin = position
	guard_map = map_index
	returning_to_post = false
	transient_target = null
	cancel_bow()
	if value == Stance.REST or value == Stance.GUARD:
		clear_orders()
		play("idle")


func clear_orders() -> void:
	magic.pending.clear()
	orders.clear()
	reset_task()


func discard_load() -> void:
	cargo_material = 0
	cargo_food = 0
	material_kind = ""
	return_delay = 0.0
	collecting_plot = false
	reset_path()
	# Refresh the back socket even if the next command won't run until next tick.
	play("idle")


func enter_facility(building: RtsStructure, slot: int, delta: float, seen: bool) -> bool:
	# The walk grid ends at the door. Continue the visible journey down the
	# aisle without reserving additional path cells inside the footprint.
	if building.data.asset not in ["farm", "workshop_yard"]:
		show_interior_visual(building, slot, seen)
		return true
	if interior != building:
		interior = building
		_station_lane.assign([position])
		if building.kind == "workshop":
			# Dismissal compacts the HUD, but the others can keep using
			# their own mortars. Take the first available place on return.
			var taken: Array[int] = []
			for other: RtsUnit in building.reserved_jobs:
				if other != self and other.interior == building:
					taken.append(other._station_slot)
			for i in RtsStructure.WORKSHOP_STATIONS.size():
				if slot not in taken:
					break
				slot = (slot + 1) % RtsStructure.WORKSHOP_STATIONS.size()
		_station_slot = slot
		_station_index = 0
		var model := building._model
		if building.kind == "farm":
			_station_lane.append(model.to_global(Vector3(-4.7, 0, 2.5)))
			_station_lane.append(model.to_global(Vector3(-3.45, 0, 2.5)))
		else:
			_station_lane.append(model.to_global(Vector3(-0.18, 0, -0.51)))
			# Pass beside the kiln, never through its central stack.
			if slot == 1:
				_station_lane.append(model.to_global(Vector3(-0.20, 0, -0.15)))
				_station_lane.append(model.to_global(Vector3(-0.13, 0, -0.01)))
			elif slot >= 3:
				_station_lane.append(model.to_global(Vector3(0.065, 0, -0.44)))
			_station_lane.append(building.workshop_spot(slot))
	if _station_index < _station_lane.size() - 1:
		visible = seen
		if _walk_inside(_station_lane[_station_index + 1], delta):
			_station_index += 1
		return false
	show_interior_visual(building, _station_slot, seen)
	return true


func pace() -> int:
	# 444420 adds the faction's movement research before the load penalty.
	var amount := int(data.get("speed", 3)) + worker_modifier(0)
	var stone := stone_pose != null and stone_pose.amount > 0 and not orders.is_empty() and orders[0].kind == RtsOrder.Kind.STATUE
	return maxi(1, amount - int(cargo_material > 0 or cargo_food > 0 or stone))


func travel_speed(diagonal := false) -> float:
	if not data.get("worker_hud", false):
		# 5E9350 gives both stable breeds the same mounted speed bonus.
		var bonus := 0.0
		if mount != null and kind != "worker":
			bonus = 2.0 if kind == "axeman" else 1.0
		for effect: Dictionary in magic.effects.values():
			bonus += float(effect.get("speed", 0))
		return maxf(1.0, float(data.get("speed", 3.0)) + bonus)
	# 444420 and 6131d0. One tile is 32 pixels of 256 subunits each.
	var stride := 90.0 * sqrt(2.0) if diagonal else 128.0
	return float(pace()) * stride / (8192.0 * Motion.STEP)


func walk_pixels(diagonal: bool, remaining: float) -> float:
	# Keep the fractional part in the 3D position during a stride. Rounding
	# every update to sprite pixels stalled a loaded diagonal on 30% of ticks.
	var current := pace()
	if current != _previous_pace:
		_previous_pace = current
		_subpixel = 0
	var budget := current * (90 if diagonal else 128) + _subpixel
	# At the next cell centre discard only whole excess pixels, as in 612aa0.
	_subpixel = maxi(0, budget - roundi(remaining * 256.0)) & 255
	return minf(remaining, budget / 256.0)


func _walk_inside(goal: Vector3, delta: float) -> bool:
	var here := _model.global_position
	var direction := goal - here
	if direction.length_squared() > 0.001:
		rotation.y = atan2(direction.x, direction.z)
	_model.global_position = here.move_toward(goal, travel_speed() * delta)
	play("carry_walk" if cargo_material > 0 else "walk")
	return _model.global_position.is_equal_approx(goal)


func exit_facility(delta: float) -> bool:
	processing_goods = false
	if _station_index <= 0:
		return true
	if interior.kind == "farm" or side == 0:
		show()
	if _walk_inside(_station_lane[_station_index - 1], delta):
		_station_index -= 1
	return _station_index == 0


func show_interior_visual(building: RtsStructure, slot: int, visible_to_player: bool) -> void:
	interior = building
	if building.kind == "farm":
		hide()
	elif building.kind == "workshop" and building.data.asset == "workshop_yard":
		# In the fitted courtyard, facing the cauldrons, clear of the chimney and roofs.
		var spot := building.workshop_spot(slot)
		var aim := building._model.to_global(Vector3(0.006, 0, -0.226))
		rotation.y = atan2(aim.x - spot.x, aim.z - spot.z)
		_model.position = to_local(spot)
		visible = visible_to_player and not resting
	else:
		var offset := Vector3((slot % 3 - 1) * 1.2, 0, (floori(float(slot) / 3.0) - 1) * 0.95)
		_model.position = to_local(building.global_position + offset)
		visible = visible_to_player
	if not processing_goods:
		play("idle")


func clear_interior_visual() -> void:
	if interior == null:
		return
	interior = null
	_station_index = 0
	_station_slot = -1
	_station_lane.clear()
	_model.position = Vector3.ZERO


func reset_task() -> void:
	if _shaft != null:
		_clear_mine()
	if is_instance_valid(assigned):
		assigned.reserved_jobs.erase(self)
		# 411f80 / 42bd20 only clear the switch on the last departure.
		if assigned.reserved_jobs.is_empty():
			assigned.facility_started = false
	assigned = null
	plot_index = -1
	plot_retry = 0.0
	entered_facility = false
	processing_goods = false
	resting = false
	farm_working = false
	if indoors and garrison_gate == null:
		clear_interior_visual()
		indoors = false
		visible = alive and not in_training
	swing_steps = 0
	felling = false
	reset_production()
	cancel_bow()
	transient_target = null
	reset_path()
	intent = ""
	# Return to idle immediately when the last order ends.
	if orders.is_empty() and alive and not in_training:
		play("idle")


func reset_production() -> void:
	return_delay = 0.0
	labor_progress = 0
	field_steps = 0
	field_stand = Vector2i(-1, -1)
	field_action = ""
	waiting_material = false
	work_time = 0.0
	harvest_clock = 0.0
	collecting_plot = false


func finish_order() -> void:
	if not orders.is_empty():
		orders.pop_front()
	reset_task()


func reset_path() -> void:
	if stone_pose != null:
		stone_pose.cancel_action()
		if stone_pose.amount == 0 and stone_pose.recover <= 0.0:
			stone_pose.release(self)
			stone_pose = null
	work_retry_at = 0.0
	contact_target = null
	move_slot = Vector2i(-1, -1)
	crowd_stuck = 0
	crowd_side = 0.0
	crowd_turn = 0.0
	crowd_ticks = 0
	if is_instance_valid(cutting_tree):
		cutting_tree.show_cutter(self, false)
		cutting_tree = null
	unload_time = 0.0
	_lowering = -1.0
	delivery_target = null
	approach_area = Rect2i()
	approach_goal = Vector2i(-1, -1)
	# A new order may replace the job, but must not strand us inside a foundation.
	if clearing_site != null:
		return
	_goal = Vector2i(-1, -1)
	_route.clear()
	_index = 0
	_retry = 0.0


func advance_worker_motion(delta: float) -> void:
	var player := _model.anim
	if player == null or player.callback_mode_process != AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL:
		return
	if stone_pose != null:
		stone_pose.before_advance(_model.skeleton)
	player.advance(delta)
	if stone_pose != null:
		stone_pose.animate(_model, delta)
		if stone_pose.amount == 0 and stone_pose.recover <= 0.0 and stone_pose.finished():
			stone_pose.release(self)
			stone_pose = null
	if _lowering >= 0.0 and _load_visual != null and _model.current_action.contains("dropoff"):
		_load_visual.lower(_model, _lowering)
	if _model.current_action in ["chop_tree_2", "shovel_swing"]:
		gather_impact(_model.current_action == "chop_tree_2")


func set_loop_visible(shown: bool) -> void:
	# Only suspend visual loops. Attacks, spell windups and manually sampled
	# poses must still work while a unit is outside the camera or on another map.
	var player := _model.anim
	if player == null:
		return
	var skip := not shown and alive and _model.current_action in ["idle", "walk", "mounted_idle", "mounted_walk"] \
			and player.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	var mode := Node.PROCESS_MODE_DISABLED if skip else Node.PROCESS_MODE_INHERIT
	if player.process_mode != mode:
		player.process_mode = mode


func play(action: String, period := 0.0, offset := 0.0) -> void:
	if action != "shoot":
		cancel_bow()
	if action == "walk" and stone_pose != null and stone_pose.amount > 0:
		action = "carry_walk"
	var name_to_play := action
	if _model.anim == null:
		return
	if mount != null:
		if kind == "worker":
			var gait := "walk" if action in ["walk", "carry_walk"] else "idle"
			if _pack.current_action != gait:
				_pack.play(gait)
		elif _model.anim.has_animation("mounted_" + action):
			name_to_play = "mounted_" + action
	if not _model.anim.has_animation(name_to_play):
		name_to_play = "idle"
	if name_to_play in ["idle", "mounted_idle"] and kind not in RANGED and _model.anim.is_playing() and cooldown > 0.0:
		# A defeated target leaves no next order. Let the acting unit finish its follow-through.
		if _model.current_action in ["attack", "mounted_attack"] \
				and _model.anim.current_animation_position >= CONTACT_FRAME.get(data.model, 0) / 30.0:
			return
		if kind == "general" and _model.current_action.trim_prefix("mounted_") in CAST_CLIPS.get(data.model, []):
			return
	if name_to_play == "walk" and period <= 0.0 and _model.anim.has_animation("run"):
		var velocity := travel_speed() / _model.scale.z
		var gait := "run" if velocity >= 2.1 else "walk"
		var stride := float(_model.action_info(gait).get("stride", 0.0))
		if stride > 0.0:
			var rate := velocity * _model.anim.get_animation(gait).length / stride
			if _model.anim.current_animation != gait or not is_equal_approx(_model.anim.get_playing_speed(), rate):
				_model.play("walk", rate, offset, gait)
			return
	if _model.current_action != name_to_play:
		_before_impact = false
		if name_to_play == "chop_tree_2":
			period = Motion.AXE * Motion.STEP
		elif name_to_play == "shovel_swing":
			period = 36 * Motion.STEP
		elif name_to_play == "carry_walk":
			period = Motion.CARRY * Motion.STEP
		elif name_to_play == "walk" and kind == "worker":
			period = Motion.WALK * Motion.STEP
		elif name_to_play == "kneel_hammer" and period <= 0.0:
			period = Motion.HAMMER * Motion.STEP
		var speed := _model.anim.get_animation(name_to_play).length / period if period > 0 else 1.0
		_model.play(name_to_play, speed, offset)
	if kind == "worker" and _model.props.has("CarryBasket"):
		var loaded := cargo_material > 0 and (name_to_play in ["carry_walk", "idle"] or name_to_play.contains("dropoff"))
		if loaded and _load_visual == null:
			_load_visual = WorkerLoad.new(_model)
			_capture_meshes.append(_load_visual)
			_load_visual.layers |= _capture_layers
		if _load_visual != null:
			_load_visual.display(_model, name_to_play, material_kind if loaded else "")


func _lower_load(distance_left: float) -> void:
	# Bend during the last stride rather than delaying the next job by
	# the duration of a presentation clip. Keep the bundle on this actor.
	var duration := 0.58
	_lowering = clampf(1.0 - distance_left / (travel_speed() * duration), 0.0, 1.0)
	var action := "dg-civilian-dropoff-dropoff-01"
	if material_kind == "wood":
		action = "dg-logger-shared-dropoff-inplace-01"
	elif material_kind == "iron":
		action = "dg-miner-shared-dropoff-inplace-01"
	play(action, duration * (1.85 if material_kind == "wood" else 1.0))


func unload(delta: float) -> bool:
	# 43de70 acknowledges arrival. 44c3e0 credits the next dispatch.
	if unload_time > 0.0:
		return true
	_lower_load(0.0)
	unload_time = delta
	return false


func process_goods(job: String) -> void:
	if processing_goods:
		return
	processing_goods = true
	if not _model.props.has("Hammer"):
		play("kneel_hammer" if job == "food" else "sow")
		return
	if _tools == null:
		_tools = WorkshopTools.new(_model)
	var action := "craft/pound" if job == "food" else "craft/stir"
	play(action, FacilityMotion.POUND_TIME if job == "food" else FacilityMotion.BREW_TIME)
	_tools.work(job)


func work_field(action: String) -> void:
	play(action, FacilityMotion.FIELD_TIME)


func feed_hogs(side_length: int) -> void:
	if not _model.props.has("SeedBasket"):
		play("sow")
		return
	if _tools == null:
		_tools = WorkshopTools.new(_model)
	play("craft/feed%d" % side_length, FacilityMotion.FEED_TIME)


# Keep the pathfinder's reserved J cell. The final step is a continuous
# walk along the gallery beyond the boundary of the traversable grid.
func enter_mine(source: WoodSource, delta: float) -> bool:
	if source.mine == null:
		return true
	if _shaft != source:
		_clear_mine()
		_shaft = source
		_mining = true
		source.mine.change_crew(1)
		_shaft_platform = position
		_shaft_progress = 0.0
	if _shaft_progress >= 1.0:
		return true
	var end := source.mine.work_position(position)
	var duration := position.distance_to(end) / travel_speed()
	_shaft_progress = minf(1.0, _shaft_progress + delta / maxf(duration, 0.01))
	face(end)
	_model.position = to_local(position.lerp(end, _shaft_progress))
	play("walk")
	return _shaft_progress >= 1.0


func leave_mine(delta: float) -> bool:
	if not is_instance_valid(_shaft):
		return true
	if _mining:
		_shaft.mine.change_crew(-1)
		_mining = false
	var end := _shaft.mine.work_position(_shaft_platform)
	var duration := _shaft_platform.distance_to(end) / travel_speed()
	var moving := not position.is_equal_approx(_shaft_platform)
	if moving:
		duration *= 1.6
	_shaft_progress = maxf(0.0, _shaft_progress - delta / maxf(duration, 0.01))
	var foot := _shaft_platform.lerp(end, _shaft_progress)
	if moving:
		# The route is already advancing. Keep the visual on the tunnel
		# centreline until it clears the lintel, then join the return path.
		foot = foot.lerp(position, 1.0 - smoothstep(0.0, 0.68, _shaft_progress))
	if not moving or _shaft_progress > 0.5:
		face(position + (_shaft_platform - end))
	_model.position = to_local(foot)
	play("carry_walk" if cargo_material > 0 else "walk")
	if _shaft_progress > 0.0:
		return false
	_clear_mine()
	return true


func _clear_mine() -> void:
	if _mining and is_instance_valid(_shaft):
		_shaft.mine.change_crew(-1)
	_mining = false
	_shaft = null
	_shaft_progress = 0.0
	_model.position = Vector3.ZERO


func mine_position() -> Vector3:
	return _model.global_position if _shaft != null else position


func inside_mine() -> bool:
	# The lintel masks the head as the worker crosses the last stretch of tunnel.
	return is_instance_valid(_shaft) and _shaft.mine.to_local(_model.global_position).z < -0.7


func gather_impact(wood: bool) -> void:
	var anim := _model.anim
	if anim == null or not anim.is_playing() or not TOOL_IMPACT.has(_model.current_action):
		return
	# Match the tool contact frame even when the sound effects are muted.
	if anim.current_animation_position + 0.00001 < anim.current_animation_length * TOOL_IMPACT[_model.current_action]:
		_before_impact = true
		return
	if not _before_impact:
		return
	_before_impact = false
	if _chips == null:
		_chips = CPUParticles3D.new()
		_chips.emitting = false
		_chips.one_shot = true
		_chips.amount = 9
		_chips.explosiveness = 0.9
		_chips.lifetime = 0.38
		_chips.spread = 63
		_chips.direction = Vector3.UP
		_chips.gravity = Vector3.DOWN * 8.5
		_chips.initial_velocity_min = 0.9
		_chips.initial_velocity_max = 2.3
		_chips.angular_velocity_max = 560
		_chips.angular_velocity_min = -420
		_chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var flake := BoxMesh.new()
		flake.size = Vector3(0.045, 0.032, 0.125)
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flake.material = mat
		_chips.mesh = flake
		add_child(_chips)
	_chips.position = to_local(Motion.tool_position(_model, wood))
	_chips.color = Color("#ecbf85") if wood else Color("#ffe9a4")
	_chips.restart()


func return_to_map(region: RtsRegion, index: int, point: Vector3) -> void:
	map_index = index
	if get_parent() != region:
		reparent(region, false)
	position = point
	alive = true
	show()
	play("idle")


func fall(region: RtsRegion, now: float, damage: float) -> void:
	var mounted := _model.horse != null and _model.horse.visible
	# 5ED43E. A surviving horse stays at the place where the rider fell.
	if mount != null:
		var survivor := mount
		set_mount(null)
		survivor.return_to_map(region, map_index, position)
	alive = false
	health = 0.0
	set_mirrors(false)
	clear_orders()
	commander = null
	clearing_site = null
	select(false)
	set_occlusion_capture_layers(0)
	for node in get_children():
		if node is Label3D:
			node.hide()
	if _load_visual != null:
		_load_visual.hide()
	if summon_id >= 0:
		# Temporary bodies cannot seed another Post Mortem cast.
		hide()
		return
	if _model.anim == null or (not _model.anim.has_animation("death") and not _model.anim.has_animation("fall_back_a")):
		hide()
		return
	# Align the fallen pose to the terrain. Keep the absolute elevation
	# of the wall walk, bridges and other raised surfaces.
	if wall_lane < 0 and absf(region.ground_position(position).y - position.y) < 0.08:
		var right := region.ground_position(position + basis.x * 0.55) - region.ground_position(position - basis.x * 0.55)
		var back := region.ground_position(position + basis.z * 0.55) - region.ground_position(position - basis.z * 0.55)
		var normal := back.cross(right).normalized()
		if normal.y > 0.86:
			basis = Basis(right.normalized(), normal, right.normalized().cross(normal))
	var style := Fallen.choose(damage, mounted) if kind in SOLDIERS else Fallen.NORMAL
	show_remains(now, style, now)


func show_remains(started: float, style: int, now: float) -> void:
	remains = Fallen.new()
	add_child(remains)
	remains.setup(_model, started, style)
	advance_remains(now)


func advance_remains(now: float) -> void:
	if remains != null and not remains.advance(now):
		hide()
		remains.queue_free()
		remains = null


func cast_pose(remaining: int, choice: int) -> void:
	var player := _model.anim
	var clips: Array = CAST_CLIPS.get(data.get("model", ""), [])
	if player == null or clips.is_empty():
		return
	var clip: String = clips[clampi(choice, 0, clips.size() - 1)]
	if mount != null:
		clip = "mounted_" + clip
	if not player.has_animation(clip):
		return
	if _model.current_action != clip:
		_model.play(clip)
	# Bind windup to the simulation. A slow or frozen caster must not
	# finish the gesture while the game still awaits the contact step.
	player.seek(maxi(0, CAST_FRAME[data.model] - remaining) / 30.0, true)
	if remaining > 0:
		player.pause()
	elif not player.is_playing():
		player.play()


func strike(lead := 0.0) -> void:
	var player := _model.anim
	if player == null or not player.has_animation("attack"):
		return
	var contact := float(CONTACT_FRAME.get(data.model, 0)) / 30.0
	if lead > contact:
		return
	# Wind up during the cooldown. A first strike after closing distance can
	# already be due. Damage, weapon contact and audio share that same step.
	var clip := "mounted_attack" if mount != null else "attack"
	if _model.current_action != clip or not player.is_playing() or player.current_animation_position > contact + 0.08:
		player.stop()
		_model.play(clip)
	player.seek(contact - lead, true)


func ready_bow(target: Node3D, aim: Vector3) -> bool:
	if _release_time <= 0.0 or _model.anim == null or not _model.anim.has_animation(_shot_clip):
		return false
	bow_target = target
	_draw_time = 0.0
	_model.anim.stop()
	_model.play(_shot_clip)
	_model.anim.advance(0.0)
	_model.anim.pause()
	_pose_bow(aim, 0.0)
	return true


func draw_bow(aim: Vector3, delta: float) -> Vector3:
	_draw_time += delta
	_pose_bow(aim, minf(_draw_time, _release_time - 0.001))
	if _draw_time < _release_time:
		return Vector3.INF
	var launch := _nocked_arrow.global_position
	_model.anim.seek(_release_time, true)
	if kind in ["crossbowman", "ballista"]:
		_model.anim.play()
	bow_target = null
	return launch


func cancel_bow() -> void:
	bow_target = null
	_model.rotation.y = 0.0
	if _model is Ballista:
		_model.level()


func _pose_bow(aim: Vector3, at: float) -> void:
	_model.anim.seek(at, true)
	if _model is Ballista:
		_model.aim_at(aim)
		return
	# In manual playback the left-hand attachment normally updates at the
	# end of the frame. Aim and launch need the pose we just sampled.
	var mount := _nocked_arrow.get_parent().get_parent() as BoneAttachment3D
	if mount != null:
		mount.on_skeleton_update()
	var shaft := -_nocked_arrow.global_basis.x
	var forward := Vector2(shaft.x, shaft.z).normalized()
	var nock := _nocked_arrow.global_position - global_position
	var across := Vector2(forward.y, -forward.x)
	var delta := aim - global_position
	var target := Vector2(delta.x, delta.z)
	if target.length_squared() < 0.001:
		return
	# Rotate the authored shooting pose so the nock-to-tip line intersects the target.
	var offset := across.dot(Vector2(nock.x, nock.z))
	var yaw := atan2(target.x, target.y) - asin(clampf(offset / target.length(), -1.0, 1.0))
	_model.rotation.y = wrapf(_model.rotation.y + yaw - atan2(forward.x, forward.y), -PI, PI)


func select(value: bool) -> void:
	if _ring != null:
		# The Multi03 worker HUD draws a screen-space orange oval.
		_ring.visible = value and alive and not in_training and not (kind == "worker" and data.get("worker_hud", false))


func face(point: Vector3) -> void:
	var horizontal := Vector2(point.x - position.x, point.z - position.z)
	if horizontal.length_squared() > 0.001:
		rotation.y = atan2(horizontal.x, horizontal.y)


func clearance_cell(region: RtsRegion) -> Vector2i:
	return _goal if clearing_site != null else region.world_to_cell(position)


func clear_site(region: RtsRegion, site: RtsStructure, path: Array[Vector2i]) -> void:
	if clearing_site == null:
		reset_path()
		_route = path
		_index = region.first_waypoint(position, path)
	else:
		# Another foundation was placed on the exit before we got there.
		_route.append_array(path.slice(1))
	_goal = _route.back()
	clearing_site = site
	intent = "让出工地"


func advance_clearance(region: RtsRegion, delta: float) -> void:
	# Only the prevalidated way out may cross the newly occupied cells.
	var cancelled := clearing_site.destroyed and region.is_open(region.world_to_cell(position))
	if cancelled or _follow_route(region, delta) == Walk.ARRIVED:
		clearing_site = null
		reset_path()
		intent = ""
		play("idle")
	if kind == "worker":
		advance_worker_motion(delta)


func walk(region: RtsRegion, goal: Vector2i, delta: float, preview_speed := -1.0) -> Walk:
	_retry -= delta
	if _goal != goal or (_index < _route.size() and not region.is_open(_route[_index])):
		_route = region.route(position, goal)
		_index = region.first_waypoint(position, _route)
		_goal = goal
		_retry = 0.35
	elif _route.is_empty() and _retry <= 0.0:
		_goal = Vector2i(-1, -1)
		return Walk.BLOCKED
	if _route.is_empty():
		play("idle")
		return Walk.MOVING
	return _follow_route(region, delta, preview_speed)


func _follow_route(region: RtsRegion, delta: float, preview_speed := -1.0) -> Walk:
	var time_left := delta
	while _index < _route.size():
		if clearing_site == null and crowd_stuck >= region.crowd.RETRY_TICKS:
			if region.crowd.at_formation(self, region):
				return Walk.ARRIVED
			region.crowd.detour(self, region)
		if clearing_site == null and crowd_side != 0.0 and _index + 1 < _route.size():
			region.crowd.pass_waypoint(self, region)
		# Steering uses XZ only. Sample terrain and building floors where we land.
		var point := RtsRegion.flat_center(_route[_index])
		var distance := Vector2(point.x - position.x, point.z - position.z).length()
		var discrete := bool(data.get("worker_hud", false))
		var speed := preview_speed if preview_speed >= 0.0 else travel_speed()
		var left := time_left * speed
		if discrete:
			# A diagonal can have only 4/8192 of a tile left on its last tick.
			var diagonal := not is_zero_approx(point.x - position.x) and not is_zero_approx(point.z - position.z)
			var pixels_per_unit := 32.0 / sqrt(2.0) if diagonal else 32.0
			speed = travel_speed(diagonal)
			left = walk_pixels(diagonal, distance * pixels_per_unit) / pixels_per_unit
		if clearing_site == null and distance > 0.0001:
			var at := Vector2(position.x, position.z)
			var requested := (Vector2(point.x, point.z) - at).limit_length(left)
			var step := region.crowd.motion(self, region, at, requested)
			if step != requested:
				if step.is_zero_approx():
					play("idle")
				else:
					var next := position + Vector3(step.x, 0, step.y)
					face(next)
					position = region.surface_position(next)
					play("carry_walk" if cargo_material > 0 or cargo_food > 0 else "walk")
				return Walk.MOVING
		face(point)
		if distance > left + 0.0001:
			position = region.surface_position(position.lerp(point, left / distance))
			if delivery_target != null and _goal == approach_goal and cargo_material > 0 \
					and _index >= _route.size() - 2:
				var remaining := position.distance_to(region.cell_center(_goal))
				if remaining <= 0.58 * speed:
					_lower_load(remaining)
					return Walk.MOVING
			play("carry_walk" if cargo_material > 0 or cargo_food > 0 else "walk")
			return Walk.MOVING
		position = region.surface_position(point)
		crowd_side = 0.0
		crowd_turn = 0.0
		crowd_ticks = 0
		crowd_stuck = 0
		time_left -= distance / maxf(0.001, speed)
		_index += 1
		if discrete and _index < _route.size():
			# Centre of the next tile. Only the fractional byte carries over.
			return Walk.MOVING
	return Walk.ARRIVED


func _make_ring() -> MeshInstance3D:
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.56
	mesh.outer_radius = 0.65
	mesh.rings = 20
	mesh.ring_segments = 6
	ring.mesh = mesh
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color("#49a4d0")
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = ink
	ring.position.y = 0.055
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.hide()
	add_child(ring)
	return ring
