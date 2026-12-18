extends RefCounted
## Mortar and vat share their centres with the baked hand targets.
const Motion := preload("res://scripts/rts/units/facility_motion.gd")

var _model: CharacterModel
var _mortar: Node3D
var _pestle: Node3D
var _crock: Node3D
var _paddle: Node3D


func _init(model: CharacterModel) -> void:
	_model = model
	var root := model.anim.get_node(model.anim.root_node)
	_pestle = Node3D.new()
	_pestle.name = "Pestle"
	root.add_child(_pestle)
	_lathe(_pestle, 0.0, 0.69, 0.029, 0.036, Color("#895031"))
	_lathe(_pestle, 0.0, 0.14, 0.083, 0.054, Color("#b4824d"))
	_lathe(_pestle, 0.51, 0.536, 0.042, 0.042, Color("#522514"))
	_paddle = Node3D.new()
	_paddle.name = "Paddle"
	root.add_child(_paddle)
	_lathe(_paddle, 0.0, 1.0, 0.023, 0.025, Color("#b58450"))
	_lathe(_paddle, 0.0, 0.20, 0.1, 0.05, Color("#683e21")).scale.x = 0.23
	_paddle.hide()
	_pestle.hide()
	Motion.prepare(model)


func work(job: String) -> void:
	if job == "food":
		if _mortar == null:
			_mortar = Node3D.new()
			_model.add_child(_mortar)
			_mortar.position = Motion.MORTAR
			_lathe(_mortar, 0.0, 0.17, 0.20, 0.27, Color("#817666"))
			_lathe(_mortar, 0.17, 0.21, 0.28, 0.28, Color("#b0a38d"))
			_lathe(_mortar, 0.21, 0.22, 0.217, 0.204, Color("#e6bb65"))
		_model.props.Hammer.hide()
		_pestle.show()
		_mortar.show()
	else:
		if _crock == null:
			_crock = Node3D.new()
			_model.add_child(_crock)
			_crock.position = Motion.VAT
			_lathe(_crock, 0, 0.48, 0.21, 0.31, Color("#673929"))
			_lathe(_crock, 0.48, 0.64, 0.31, 0.235, Color("#914e30"))
			_lathe(_crock, 0.64, 0.69, 0.25, 0.25, Color("#b97c49"))
			_lathe(_crock, 0.69, 0.70, 0.215, 0.215, Color("#522414"))
			_lathe(_crock, 0.40, 0.46, 0.30, 0.312, Color("#bc291c"))
		_crock.show()
		_paddle.show()


func stop() -> void:
	if _mortar != null:
		_mortar.hide()
		_pestle.hide()
		_model.props.Hammer.visible = _model.current_action == "kneel_hammer"
	if _crock != null:
		_crock.hide()
		_paddle.hide()


func _lathe(parent: Node3D, bottom: float, top: float, base: float, rim: float, color: Color) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.bottom_radius = base
	shape.top_radius = rim
	shape.height = top - bottom
	shape.rings = 0
	shape.radial_segments = 12
	var surface := StandardMaterial3D.new()
	surface.albedo_color = color
	surface.roughness = 0.86
	shape.material = surface
	var item := MeshInstance3D.new()
	item.mesh = shape
	item.position.y = (bottom + top) * 0.5
	parent.add_child(item)
	return item
