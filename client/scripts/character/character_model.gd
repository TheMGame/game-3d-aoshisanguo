class_name CharacterModel
extends Node3D
## 加载 tools/character 产出的角色（<名称>.json + 模型 glb），负责播放动作和切换配件。
## 游戏里的单位和模型验证场景都用它。
##
## 配件（斗笠、背篓、农具）可以内嵌在模型里，也可以是单独的 glb：
## json 的 props 可把独立模型挂到动画节点（file / anchor）或骨骼（file / bone / rest）。

const BLEND_TIME := 0.15

var meta: Dictionary = {}
var anim: AnimationPlayer
var skeleton: Skeleton3D
var props: Dictionary = {}  # 配件名 -> Node3D
var current_action := ""
var horse: Node3D
var _horse_anim: AnimationPlayer
var _horse_path := ""
var _prop_mounts: Dictionary = {}  # 配件名 -> [挂载父节点, 局部变换]，掉落后恢复用
var _drop_serial := 0


## dir 例如 "res://assets/characters/farmer"
func setup(dir: String) -> bool:
	var id := dir.get_file()
	var meta_text := FileAccess.get_file_as_string(dir.path_join(id + ".json"))
	var parsed = JSON.parse_string(meta_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("角色元数据读取失败: %s" % dir)
		return false
	meta = parsed
	if meta.has("mount"):
		_horse_path = dir.path_join(meta.mount).simplify_path()
	var scene := load(dir.path_join(meta.get("model", id + ".glb"))) as PackedScene
	if scene == null:
		push_error("角色模型加载失败: %s" % dir)
		return false
	var inst := scene.instantiate()
	add_child(inst)
	if id == "defender":
		# 导入的刀光网格带有顶点颜色，需显式启用顶点透明度才能显示渐隐。
		var arc := inst.find_child("BladeArc", true, false) as MeshInstance3D
		if arc:
			arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var light := arc.get_active_material(0) as StandardMaterial3D
			light.vertex_color_use_as_albedo = true
			light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			light.emission_enabled = false
	anim = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	skeleton = inst.find_child("Skeleton3D", true, false) as Skeleton3D
	var extra_paths: Array = meta.get("extra_animation_libraries", [])
	if meta.has("extra_animation_library"):
		extra_paths = [meta["extra_animation_library"]] + extra_paths
	if not extra_paths.is_empty():
		var combined := anim.get_animation_library(&"").duplicate(false) as AnimationLibrary
		for path: String in extra_paths:
			var extra := load(dir.path_join(path)) as AnimationLibrary
			if extra == null:
				return false
			for key in extra.get_animation_list():
				if combined.has_animation(key) or combined.add_animation(key, extra.get_animation(key)) != OK:
					push_error("重复的角色动作：%s" % key)
					return false
			meta["actions"].append_array(extra.get_meta("actions"))
		anim.remove_animation_library(&"")
		anim.add_animation_library(&"", combined)
	for a in meta.get("actions", []):
		var res := anim.get_animation(a["name"])
		if res:
			res.loop_mode = Animation.LOOP_LINEAR if a["loop"] else Animation.LOOP_NONE
	var prop_meta: Dictionary = meta.get("props", {})
	for p in prop_meta.keys():
		var info = prop_meta[p]
		var node: Node3D = null
		if info is Dictionary and info.has("anchor"):
			var anchor := inst.find_child(info["anchor"], true, false) as Node3D
			var asset := load(dir.path_join(info["file"]).simplify_path()) as PackedScene
			if anchor and asset:
				node = asset.instantiate() as Node3D
				node.name = p
				anchor.add_child(node)
			else:
				push_error("动画配件加载失败: %s（%s）" % [info["file"], info["anchor"]])
		elif info is Dictionary and info.has("file"):
			node = _mount_prop(dir, p, info, inst)
		else:
			node = inst.find_child(p, true, false) as Node3D
		if node:
			props[p] = node
			_prop_mounts[p] = [node.get_parent(), node.transform]
	play("idle")
	return true


## 单独 glb 的配件：挂到骨骼上，位置取 json 里静止姿势下的模型空间变换。
func _mount_prop(dir: String, prop_name: String, info: Dictionary, inst: Node) -> Node3D:
	var ps := load(dir.path_join(info["file"]).simplify_path()) as PackedScene  # 可引用其他角色目录的配件（../farmer/hat.glb）
	if ps == null or skeleton == null:
		push_error("配件加载失败: %s" % info["file"])
		return null
	var bone := skeleton.find_bone(info["bone"])
	if bone < 0:
		push_error("骨骼不存在: %s" % info["bone"])
		return null
	var att := BoneAttachment3D.new()
	att.name = prop_name + "_mount"
	att.bone_name = info["bone"]
	skeleton.add_child(att)
	var node := ps.instantiate() as Node3D
	node.name = prop_name
	att.add_child(node)
	# 模型空间 → 骨架空间 → 骨骼局部
	var model_to_skel := Transform3D.IDENTITY
	var n: Node = skeleton
	while n != inst and n is Node3D:
		model_to_skel = (n as Node3D).transform * model_to_skel
		n = n.get_parent()
	var r: Dictionary = info["rest"]
	var b: Array = r["basis"]
	var o: Array = r["origin"]
	var rest := Transform3D(
		Basis(Vector3(b[0][0], b[0][1], b[0][2]), Vector3(b[1][0], b[1][1], b[1][2]), Vector3(b[2][0], b[2][1], b[2][2])),
		Vector3(o[0], o[1], o[2]))
	node.transform = skeleton.get_bone_global_rest(bone).affine_inverse() * model_to_skel.affine_inverse() * rest
	return node


func action_names() -> PackedStringArray:
	var out := PackedStringArray()
	for a in meta.get("actions", []):
		out.append(a["name"])
	return out


func action_info(action: String) -> Dictionary:
	for a in meta.get("actions", []):
		if a["name"] == action:
			return a
	return {}


func play(action: String, speed := 1.0, offset := 0.0, variant := "") -> void:
	# The RTS still treats a fast march as "walk" for orders and combat.
	var clip := action if variant.is_empty() else variant
	if anim == null or not anim.has_animation(clip):
		return
	var change_mount := current_action.begins_with("mounted_") != clip.begins_with("mounted_")
	current_action = action
	if not _horse_path.is_empty() and (change_mount or clip.begins_with("mounted_")):
		_set_mount(clip)
	anim.play(clip, 0.0 if change_mount else BLEND_TIME, speed)
	if offset > 0.0:
		anim.seek(offset, true)
	var info := action_info(clip)
	var shown: Array = info.get("props", [])
	if info.get("prop"):
		shown = [info["prop"]]
	_restore_dropped()
	for k in props:
		props[k].visible = k in shown
	var drops: Dictionary = info.get("drop_props", {})
	for k in drops:
		if props.has(k):
			_drop_later(k, float(drops[k]) / maxf(speed, 0.01))


func _set_mount(clip: String) -> void:
	if not clip.begins_with("mounted_"):
		if horse != null:
			horse.hide()
		return
	# Ordinary RTS foot troops never instantiate the extra meshes or skeleton.
	if horse == null:
		var packed := load(_horse_path) as PackedScene
		if packed == null:
			return
		horse = packed.instantiate() as Node3D
		horse.name = "Warhorse"
		add_child(horse)
		_horse_anim = horse.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_horse_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		anim.mixer_applied.connect(_sync_mount)
	horse.show()
	_horse_anim.play("march" if clip == "mounted_walk" else "stand", 0.0)
	_horse_anim.seek(0.0, true)


func _sync_mount() -> void:
	# The rider's clock drives both rigs, including pause, replay and scrubbing.
	if horse.visible and not anim.assigned_animation.is_empty():
		_horse_anim.seek(fmod(anim.current_animation_position, _horse_anim.current_animation_length), true)


func action_props(action: String) -> Array:
	var info := action_info(action)
	if info.get("prop"):
		return [info["prop"]]
	return info.get("props", [])


## 配件脱手掉到地上（例如死亡时斗笠掉落）：从骨骼上取下，翻滚着落到身后地面。
func _drop_later(prop_name: String, delay: float) -> void:
	var serial := _drop_serial
	await get_tree().create_timer(delay).timeout
	if serial != _drop_serial or not is_instance_valid(props.get(prop_name)):
		return
	var node: Node3D = props[prop_name]
	var g := node.global_transform
	node.get_parent().remove_child(node)
	add_child(node)
	node.global_transform = g
	var start := node.transform
	var end_pos := start.origin + Vector3(0.75, 0.0, -0.35)
	end_pos.y = 0.02
	var end_basis := Basis(Vector3(1, 0, 0.3).normalized(), deg_to_rad(-25.0)) * Basis(Vector3.UP, deg_to_rad(70.0))
	var tw := create_tween().set_parallel(true)
	tw.tween_property(node, "position", end_pos, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "basis", end_basis, 0.55)


func _restore_dropped() -> void:
	_drop_serial += 1
	for k in _prop_mounts:
		var node: Node3D = props.get(k)
		var mount: Node = _prop_mounts[k][0]
		if node and node.get_parent() != mount:
			node.get_parent().remove_child(node)
			mount.add_child(node)
			node.transform = _prop_mounts[k][1]


func set_speed(speed: float) -> void:
	if anim:
		anim.speed_scale = speed


## 从实际导入的资源统计面数、骨骼、贴图尺寸，用来核对导入结果是否和元数据一致。
func measured_stats() -> Dictionary:
	var body_tris := 0
	var prop_tris := 0
	var textures := {}
	for mi in find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		var tris := 0
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var idx = arrays[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null else arrays[Mesh.ARRAY_VERTEX].size()) / 3
			var mat := mesh.surface_get_material(s) as BaseMaterial3D
			if mat and mat.albedo_texture:
				textures[mat.albedo_texture.resource_name] = mat.albedo_texture.get_size()
		var is_prop := false
		for p in props.values():
			if p == mi or p.is_ancestor_of(mi):
				is_prop = true
		if is_prop:
			prop_tris += tris
		else:
			body_tris += tris
	return {
		"tris": body_tris,
		"prop_tris": prop_tris,
		"bones": skeleton.get_bone_count() if skeleton else 0,
		"textures": textures,
	}
