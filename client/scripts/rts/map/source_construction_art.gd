extends RefCounted
## BUILD-R301 resolves placement and frame IDs; GLB selection is the 3D study's display convention.

const Placeholder := preload("res://scripts/rts/map/source_placeholder.gd")
const CONSTRUCTION := "res://assets/buildings/construction/"
const ACCESSORIES := {
	"spear_rack": "res://assets/buildings/barracks/props/spear_rack.glb",
	"archery_target": "res://assets/buildings/barracks/props/archery_target.glb",
}


static func frame_path(frame: int) -> String:
	if frame < 0 or frame >= 30:
		return ""
	@warning_ignore("integer_division")
	var group := 1 + frame / 3
	var stage := frame % 3
	if group == 4:
		return CONSTRUCTION + "construction_stage_%d.glb" % stage
	return CONSTRUCTION + "variants/variant_%02d/construction_variant_%02d_stage_%d.glb" % [group, group, stage]


static func make(frame: int) -> Node3D:
	var path := frame_path(frame)
	# The author already ground-aligned all pieces and registered all three phases to a shared pivot.
	return _load_visual(path, "施工部件 %02d（缺少模型）" % frame)


static func make_accessory(id: String) -> Node3D:
	var label: String = {"spear_rack": "枪架", "archery_target": "箭靶"}.get(id, "未知配件 " + id)
	return _load_visual(ACCESSORIES.get(id, ""), label + "（缺少模型）")


static func _load_visual(path: String, fallback_label: String) -> Node3D:
	if not path.is_empty() and ResourceLoader.exists(path, "PackedScene"):
		var scene := load(path) as PackedScene
		if scene != null and scene.can_instantiate():
			var visual := scene.instantiate()
			if visual is Node3D:
				return visual
			if visual != null:
				visual.free()
	return Placeholder.make(fallback_label)


static func initialize_slots(slots: Array, fixture_seed: int) -> Array[Dictionary]:
	var state := fixture_seed & 0xffffffff
	var selected: Array[Dictionary] = []
	for i in slots.size():
		var kind: Variant = slots[i].kind
		var base := 255
		var anchor_slot := 0
		if kind != null:
			anchor_slot = i
			match int(kind):
				0, 2:
					state = (state * 214013 + 2531011) & 0xffffffff
					var draw := (state >> 16) & 0x7fff
					base = 3 * (draw % 6) if int(kind) == 0 else 3 * (7 + draw % 2)
				1:
					base = 18
				3:
					base = 27
		selected.append({"base": base, "delta": slots[anchor_slot].delta})
	return selected


static func parts_for_stage(selected: Array[Dictionary], stage: int) -> Array[Dictionary]:
	var parts: Array[Dictionary] = []
	if stage < 0 or stage > 2:
		return parts
	var count := 0
	for slot: Dictionary in selected:
		if int(slot.base) != 255:
			count += 1
	# The original iterates the first count slots, including any hole within that prefix.
	for i in count:
		var frame := int(selected[i].base) + stage
		parts.append({"frame": frame if frame < 36 else 0, "delta": selected[i].delta})
	return parts
