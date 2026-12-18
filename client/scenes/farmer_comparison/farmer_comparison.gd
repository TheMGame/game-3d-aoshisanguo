extends Control

const ORIGINAL := "res://assets/characters/farmer_skt60"
const WORK_RIG := "res://assets/characters/farmer_work_rig"
const SHOWCASE := "res://scenes/farmer_showcase/farmer_showcase.tscn"
const BONE_COLORS := [Color("#f2c383"), Color("#92e7d7")]
enum HatPlacement { ACTION, HEAD, BACK, OFF }

@onready var farmers: Array[CharacterModel] = [%Original, %WorkRig]
@onready var facings: Array[Node3D] = [%OriginalFacing, %WorkRigFacing]
@onready var chopping_targets: Array[Node3D] = [%OriginalChoppingTarget, %ChoppingTarget]
@onready var timeline: HSlider = %Timeline

var motions: Array
var loop_motion := true
var lengths: Array[float] = [0.0, 0.0]
var bone_meshes: Array[ImmediateMesh] = []
var phase := 0.0
var playback_rate := 1.0
var playing := true
var show_bones := false
var hat_placement := HatPlacement.ACTION
var heading := -25.0


func _ready() -> void:
	if not %Original.setup(ORIGINAL) or not %WorkRig.setup(WORK_RIG):
		set_process(false)
		return
	%OriginalLabel.text = "现有民夫 · %d 骨" % farmers[0].skeleton.get_bone_count()
	%WorkRigLabel.text = "新版民夫 · %d 骨" % farmers[1].skeleton.get_bone_count()
	for i in farmers.size():
		var mesh := ImmediateMesh.new()
		var overlay := MeshInstance3D.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.no_depth_test = true
		material.albedo_color = BONE_COLORS[i]
		overlay.material_override = material
		overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		overlay.mesh = mesh
		farmers[i].skeleton.add_child(overlay)
		bone_meshes.append(mesh)
	motions = farmers[0].meta["actions"].duplicate()
	for motion in farmers[1].meta["actions"]:
		if not farmers[0].anim.has_animation(motion["name"]):
			motions.append(motion)
	for motion in motions:
		%Motion.add_item(motion["label"])
	%Motion.item_selected.connect(_select_motion)
	for label in ["0.25×", "0.5×", "1×"]:
		%Rate.add_item(label)
	%Rate.select(2)
	%Rate.item_selected.connect(func(index: int) -> void: playback_rate = [0.25, 0.5, 1.0][index])
	%Play.pressed.connect(_toggle_play)
	%Restart.pressed.connect(_restart)
	%Previous.pressed.connect(_step.bind(-1))
	%Next.pressed.connect(_step.bind(1))
	%TurnLeft.pressed.connect(_turn.bind(-45.0))
	%TurnRight.pressed.connect(_turn.bind(45.0))
	%Bones.toggled.connect(_toggle_bones)
	for label in ["斗笠：随动作", "斗笠：戴头上", "斗笠：挂背上", "斗笠：不戴"]:
		%HatPosition.add_item(label)
	%HatPosition.item_selected.connect(_set_hat_placement)
	%Back.pressed.connect(func() -> void: get_tree().change_scene_to_file(SHOWCASE))
	timeline.value_changed.connect(_scrub)
	_turn(0.0)
	_select_motion(0)


func _process(delta: float) -> void:
	if playing:
		var next := phase + delta * playback_rate / maxf(lengths[0], lengths[1])
		if not loop_motion and next >= 1.0:
			_scrub(1.0)
		else:
			_seek(fposmod(next, 1.0))


func _select_motion(index: int) -> void:
	var action: String = motions[index]["name"]
	loop_motion = motions[index]["loop"]
	for i in farmers.size():
		# Keep the resting body on its display platform in both fall directions.
		var offset := 0.0
		if action.begins_with("fall_"):
			offset = 0.55 if action.begins_with("fall_back") else -0.55
		farmers[i].position.z = offset
		var player := farmers[i].anim
		var has_action := player.has_animation(action)
		player.stop()
		farmers[i].play(action if has_action else "idle")
		player.advance(0.0)
		player.pause()
		lengths[i] = player.current_animation_length if has_action else 0.0
		chopping_targets[i].visible = farmers[i].props["Axe"].visible
	_update_hat()
	_restart()


func _set_hat_placement(index: int) -> void:
	hat_placement = index as HatPlacement
	_update_hat()


func _update_hat() -> void:
	var carrying_basket: bool = farmers[0].props["CarryBasket"].visible
	var placement := hat_placement
	if carrying_basket and placement == HatPlacement.BACK:
		placement = HatPlacement.HEAD
	for farmer in farmers:
		var props := farmer.props
		var authored := farmer.action_props(farmer.current_action)
		for prop in ["Hat", "HatHead", "HatBack", "FallHat"]:
			if props.has(prop):
				props[prop].visible = placement == HatPlacement.ACTION and prop in authored
		if placement == HatPlacement.HEAD:
			props["HatHead" if props.has("HatHead") else "Hat"].visible = true
		elif placement == HatPlacement.BACK:
			props["HatBack"].visible = true
	%HatPosition.set_item_disabled(HatPlacement.BACK, carrying_basket)
	%HatPosition.select(placement)
	%HatPosition.tooltip_text = "背篓占用背部挂位" if carrying_basket else "同时切换两侧民夫的斗笠"


func _restart() -> void:
	playing = true
	%Play.text = "暂停"
	_seek(0.0)


func _toggle_play() -> void:
	if not playing and phase >= 1.0:
		_restart()
		return
	playing = not playing
	%Play.text = "暂停" if playing else "播放"


func _scrub(value: float) -> void:
	playing = false
	%Play.text = "播放"
	_seek(value)


func _step(direction: int) -> void:
	_scrub(clampf(phase + direction / (30.0 * lengths[1]), 0.0, 1.0))


func _seek(value: float) -> void:
	phase = value
	timeline.set_value_no_signal(value)
	for i in farmers.size():
		if lengths[i] > 0.0:
			farmers[i].anim.seek(value * lengths[i], true)
	var original_time := "现有 %.2f / %.2f 秒" % [value * lengths[0], lengths[0]]
	if lengths[0] == 0.0:
		original_time = "现有版本缺少对应动作"
	%Times.text = "%s     新版 %.2f / %.2f 秒" % [original_time, value * lengths[1], lengths[1]]
	if show_bones:
		_draw_bones()


func _turn(degrees: float) -> void:
	heading = wrapf(heading + degrees, -180.0, 180.0)
	for facing in facings:
		facing.rotation_degrees.y = heading


func _toggle_bones(enabled: bool) -> void:
	show_bones = enabled
	if enabled:
		_draw_bones()
	else:
		for mesh in bone_meshes:
			mesh.clear_surfaces()


func _draw_bones() -> void:
	for i in farmers.size():
		var skeleton := farmers[i].skeleton
		var mesh := bone_meshes[i]
		mesh.clear_surfaces()
		mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for bone in skeleton.get_bone_count():
			var parent := skeleton.get_bone_parent(bone)
			if parent >= 0:
				mesh.surface_add_vertex(skeleton.get_bone_global_pose(parent).origin)
				mesh.surface_add_vertex(skeleton.get_bone_global_pose(bone).origin)
		mesh.surface_end()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_toggle_play()
		get_viewport().set_input_as_handled()
