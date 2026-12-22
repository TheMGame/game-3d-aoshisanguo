extends CharacterModel

static func coat(body: Node3D, dark: bool) -> void:
	var mesh := body.find_child("Horse", true, false) as MeshInstance3D
	if mesh == null:
		return
	var original := mesh.mesh.surface_get_material(0) as StandardMaterial3D
	if not dark or original == null:
		mesh.set_surface_override_material(0, null)
		return
	var material := original.duplicate() as StandardMaterial3D
	material.albedo_color *= Color(0.43, 0.5, 0.55)
	mesh.set_surface_override_material(0, material)


func setup(_dir: String) -> bool:
	var body := preload("res://assets/characters/warhorse/warhorse.glb").instantiate()
	add_child(body)
	anim = body.find_child("AnimationPlayer", true, false)
	# Give the free horse standard RTS clip names without modifying the rider's library.
	var library := AnimationLibrary.new()
	library.add_animation("idle", anim.get_animation("stand"))
	library.add_animation("walk", anim.get_animation("march"))
	anim.remove_animation_library("")
	anim.add_animation_library("", library)
	play("idle")
	return true
