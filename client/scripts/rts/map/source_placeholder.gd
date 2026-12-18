extends RefCounted
## Presentation only. The cube does not define a model's footprint or collision.

const CUBE := preload("res://scripts/rts/map/source_placeholder_cube.tres")


static func make(caption: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Placeholder"
	var body := MeshInstance3D.new()
	body.mesh = CUBE
	body.position.y = 0.5
	root.add_child(body)
	var label := Label3D.new()
	label.text = caption
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 32
	label.outline_size = 6
	label.pixel_size = 0.019
	label.position.y = 1.4
	root.add_child(label)
	return root
