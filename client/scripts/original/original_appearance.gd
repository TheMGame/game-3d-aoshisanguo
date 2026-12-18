class_name OriginalAppearance
extends RefCounted
## Appearance slot registry and labeled placeholder cube factory.
## Gameplay never reads visual mesh bounds; footprint and collision come strictly from original data.

const REGISTRY_PATH := "res://data/original_appearance.json"

var _models: Dictionary = {}
var _class_rules: Dictionary = {}
var _prefix_rules: Array = []
var _scene_cache: Dictionary = {}
var _box_mesh_cache: Dictionary = {}
var _material_cache: Dictionary = {}


func _init(registry_path: String = REGISTRY_PATH) -> void:
	if not FileAccess.file_exists(registry_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(registry_path))
	if parsed is Dictionary:
		_models = parsed.get("models", {})
		_class_rules = parsed.get("class_rules", {})
		_prefix_rules = parsed.get("name_prefix_rules", [])


func resolve_slot(model_def: Dictionary) -> Dictionary:
	var model_id: String = str(model_def.get("id", ""))
	if _models.has(model_id):
		var slot: Dictionary = _models[model_id]
		if not str(slot.get("glb", "")).is_empty():
			return slot
	var cls := int(model_def.get("class_index", -1))
	var label: String = str(model_def.get("name", ""))
	for rule: Dictionary in _prefix_rules:
		if int(rule.get("class_index", -1)) == cls and label.begins_with(str(rule.get("prefix", ""))):
			return rule
	var cls_key := str(cls)
	if _class_rules.has(cls_key):
		var cslot: Dictionary = _class_rules[cls_key]
		if not str(cslot.get("glb", "")).is_empty():
			return cslot
	return {}


func has_asset(model_def: Dictionary) -> bool:
	var slot := resolve_slot(model_def)
	if slot.is_empty():
		return false
	return ResourceLoader.exists(str(slot.get("glb", "")))


func create_visual(model_def: Dictionary, record: Dictionary, force_placeholder: bool = false,
		show_labels: bool = true) -> Node3D:
	if not force_placeholder:
		var slot := resolve_slot(model_def)
		if not slot.is_empty():
			var node := _instantiate_glb(slot, model_def, record)
			if node != null:
				return node
	return create_placeholder(model_def, show_labels)


func _instantiate_glb(slot: Dictionary, model_def: Dictionary, record: Dictionary) -> Node3D:
	var path: String = str(slot.get("glb", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var scene: PackedScene = _scene_cache.get(path)
	if scene == null:
		scene = load(path) as PackedScene
		if scene == null:
			return null
		_scene_cache[path] = scene
	var root := Node3D.new()
	var inst := scene.instantiate() as Node3D
	if inst == null:
		return null
	var factor := float(slot.get("scale", 1.0))
	var yaw := float(slot.get("yaw", 0.0))
	var cls := int(model_def.get("class_index", -1))
	if cls == 30:
		var serial := int(record.get("i", 0))
		var variant := posmod(serial * 37, 17)
		factor *= lerpf(0.87, 1.12, variant / 16.0)
		yaw = rad_to_deg(TAU * variant / 17.0)
		for mesh: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
			mesh.lod_bias = 0.55
	inst.scale = Vector3.ONE * factor
	inst.rotation_degrees.y = yaw
	inst.position.y = float(slot.get("y_offset", 0.0))
	# Construction models use the same fitted local pivot as the playable city.
	if slot.has("offset"):
		var pivot: Array = slot.offset
		inst.position += Vector3(pivot[0], pivot[1], pivot[2])
	if bool(slot.get("align_mask_center", false)):
		var offset := mask_center_offset(model_def)
		inst.position.x += offset.x
		inst.position.z += offset.z
	root.add_child(inst)
	return root


func create_placeholder(model_def: Dictionary, show_label: bool = true) -> Node3D:
	var model_id: String = str(model_def.get("id", "MODEL-???"))
	var label_text: String = str(model_def.get("name", ""))
	var cls := int(model_def.get("class_index", 0))
	var ph: Dictionary = model_def.get("placeholder", {})
	var w := maxf(0.45, float(ph.get("width", 1)) * 0.92)
	var d := maxf(0.45, float(ph.get("depth", 1)) * 0.92)
	var h := maxf(0.35, float(ph.get("height", 1.0)))
	var center := mask_center_offset(model_def)

	var root := Node3D.new()
	root.name = "Placeholder"
	root.set_meta("is_placeholder", true)

	var mesh: BoxMesh = _box_mesh_cache.get(model_id)
	if mesh == null:
		mesh = BoxMesh.new()
		mesh.size = Vector3(w, h, d)
		_box_mesh_cache[model_id] = mesh

	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.material_override = _material_for_class(cls)
	body.position = Vector3(center.x, h * 0.5, center.z)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(body)

	if show_label:
		var tag := Label3D.new()
		tag.text = "%s\n%s" % [label_text, model_id] if not label_text.is_empty() else model_id
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = false
		tag.font_size = 28
		tag.outline_size = 6
		tag.pixel_size = 0.017
		tag.modulate = Color("#f6efe0")
		tag.outline_modulate = Color("#161411")
		tag.position = Vector3(center.x, h + 0.55, center.z)
		root.add_child(tag)
	return root


static func mask_center_offset(model_def: Dictionary) -> Vector3:
	var geom: Variant = model_def.get("geometry")
	if not (geom is Dictionary):
		return Vector3.ZERO
	var orig: Array = geom.get("origin_offset", [0, 0])
	var w := float(geom.get("width", 1))
	var h := float(geom.get("height", 1))
	return Vector3(float(orig[0]) + (w - 1.0) * 0.5, 0.0, float(orig[1]) + (h - 1.0) * 0.5)


func _material_for_class(cls: int) -> StandardMaterial3D:
	var bucket := _class_bucket(cls)
	var mat: StandardMaterial3D = _material_cache.get(bucket)
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = _bucket_color(bucket)
		mat.roughness = 0.85
		_material_cache[bucket] = mat
	return mat


static func _class_bucket(cls: int) -> String:
	if cls in [30, 31]:
		return "flora"
	if cls == 9:
		return "mine"
	if cls in [37, 38, 40, 43, 44, 45]:
		return "fort"
	if cls in [11, 12, 13, 8, 17, 36, 49, 50, 58]:
		return "military_building"
	if cls < 100:
		return "civil_building"
	if cls == 120:
		return "general"
	if cls < 200:
		return "unit"
	return "effect"


static func _bucket_color(bucket: String) -> Color:
	match bucket:
		"flora": return Color("#4b7f52")
		"mine": return Color("#6f7782")
		"fort": return Color("#8e877a")
		"military_building": return Color("#a65346")
		"civil_building": return Color("#b58c56")
		"general": return Color("#d4a437")
		"unit": return Color("#4c82b8")
		_: return Color("#8d6ba8")
