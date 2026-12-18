extends RefCounted
## Visual replacements for the recorded Multi03 map objects.

const Trees := preload("res://scripts/rts/map/tree_library.gd")
const BUDDHA := preload("res://assets/environment/landmarks/buddha_headless.glb")
const BUDDHA_HEAD := preload("res://assets/environment/landmarks/buddha_head.glb")
const VILLAGE := preload("res://assets/buildings/village/variants/village_multi03.glb")
const RAILING := preload("res://assets/environment/props/stone_railing.glb")
const ROCK := preload("res://assets/environment/rocks/standing_rock.glb")
const RUIN := preload("res://assets/environment/props/building_ruin.glb")
const CART := preload("res://assets/environment/props/cart_wreck.glb")
const PLATFORM := preload("res://assets/environment/landmarks/red_pattern_platform.glb")
const EAGLE := preload("res://assets/characters/eagle/eagle.glb")
const SPLASH := preload("res://assets/environment/effects/water_splash_ring.glb")

const MAP_SCALES := {
	RAILING: 0.66, PLATFORM: 0.43, SPLASH: 0.67,
}


static func make(record: Dictionary, label: String) -> Node3D:
	var id := String(record.model_id).trim_prefix("MODEL-").to_int()
	if int(record.class_index) in [30, 31]:
		return Trees.make(id, int(record.source_index))
	if int(record.class_index) == 45 or id == 252:
		return preload("res://scripts/rts/map/skirmish_props.gd").make(id)
	var scene := _scene_for(id, int(record.class_index), label)
	if scene == null:
		return null
	# Keep offsets on the model so gameplay retains the exact record anchor.
	var visual := Node3D.new()
	var model := scene.instantiate() as Node3D
	var factor: float = MAP_SCALES.get(scene, 1.0)
	if scene == BUDDHA:
		model.rotation_degrees.y = [32.0, 0.0, -32.0][id - 141]
	elif scene == RAILING:
		model.rotation_degrees.y = -26.565 if id in [158, 159, 163, 167] else 26.565
	elif scene == EAGLE:
		model.position.y = 4.0
		model.rotation_degrees.y = 28.0
	elif scene == SPLASH:
		model.position.y = 0.025
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.scale = Vector3.ONE * factor
	visual.add_child(model)
	return visual


static func add_detached_head(statue: Node3D) -> void:
	var head := BUDDHA_HEAD.instantiate() as Node3D
	head.name = "DetachedHead"
	head.position = Vector3(1.55, 0.185, 0.52)
	head.rotation_degrees = Vector3(-30.0, 18.0, -65.0)
	head.scale = Vector3.ONE * 0.85
	statue.add_child(head)


static func _scene_for(id: int, model_class: int, label: String) -> PackedScene:
	match id:
		28: return EAGLE
		100: return ROCK
		97, 98, 105: return CART
		124: return SPLASH
		141, 142, 143: return BUDDHA
		144: return BUDDHA_HEAD
		145: return VILLAGE
		261, 262, 263: return PLATFORM
	if model_class == 46:
		if label.begins_with("栏杆"):
			return RAILING
		if label.begins_with("残迹"):
			return RUIN
	return null
