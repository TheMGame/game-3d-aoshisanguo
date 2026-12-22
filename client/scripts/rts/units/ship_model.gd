extends CharacterModel
## Local +Z points toward the bow. Hull sections share a single vertex-coloured mesh.
const TIMBER := Color("#613621")
const DECK := Color("#c18c52")
const BRASS := Color("#d9ac59")
const TILE := Color("#34434b")
var _surface: SurfaceTool
var _oars: Array[Node3D] = []
var _phase := 0.0


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	_surface.set_color(tint.srgb_to_linear())
	_surface.set_normal((c - a).cross(b - a).normalized())
	for p: Vector3 in [a, b, c, a, c, d]:
		_surface.add_vertex(p)


func _box(p: Vector3, size: Vector3, tint: Color, angle := 0.0) -> void:
	var axes := Basis(Vector3.FORWARD, angle).scaled_local(size * 0.5)
	var x := axes.x
	var y := axes.y
	var z := axes.z
	for side: float in [-1.0, 1.0]:
		_quad(p + (x-y-z)*side, p + (x-y+z)*side, p + (x+y+z)*side, p + (x+y-z)*side, tint)
		_quad(p + (y-x-z)*side, p + (y+x-z)*side, p + (y+x+z)*side, p + (y-x+z)*side, tint)
		_quad(p + (z-x-y)*side, p + (z-x+y)*side, p + (z+x+y)*side, p + (z+x-y)*side, tint)


func _begin() -> void:
	_surface = SurfaceTool.new()
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)


func _finish() -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	part.material_override = mat
	part.mesh = _surface.commit()
	add_child(part)
	_surface = null
	return part


func pier(color: Color) -> void:
	_begin()
	for i in 14:
		_box(Vector3(0, 0.16, i * 0.19 - 0.4), Vector3(1.65, 0.13, 0.18), DECK.darkened((i % 3) * 0.07))
	for side: float in [-1.0, 1.0]:
		for i in 4:
			_box(Vector3(side * 0.72, 0.24, i * 0.74 - 0.33), Vector3(0.16, 0.84, 0.16), TIMBER)
		_box(Vector3(side * 0.72, 0.51, 0.75), Vector3(0.09, 0.09, 2.32), BRASS)
	_flag(color, 0.68, 1.95, -0.32)
	_finish()


func _flag(color: Color, x: float, height: float, z: float) -> void:
	_box(Vector3(x, height / 2, z), Vector3(0.06, height, 0.06), TIMBER)
	_box(Vector3(x+0.29, height-0.23, z), Vector3(0.58, 0.42, 0.045), color)
	_box(Vector3(x+0.29, height-0.23, z), Vector3(0.22, 0.22, 0.055), BRASS, PI/4)


func build(tower: bool, color: Color) -> void:
	_begin()
	var last: Array[Vector3] = []
	for i in 17:
		var t := (i - 8) / 8.0
		var w := 0.74 - 0.59 * pow(absf(t), 3)
		var h := 0.48 + 0.32 * pow(absf(t), 4)
		var z := 2.05 * t
		var row: Array[Vector3] = [Vector3(-w, h, z), Vector3(-w, h-0.08, z),
				Vector3(-w*0.72, -0.05, z), Vector3(w*0.72, -0.05, z), Vector3(w, h-0.08, z), Vector3(w, h, z)]
		if i == 0 or i == 16:
			_quad(row[0], row[2], row[3], row[5], TIMBER)
			_box(Vector3(0, h*0.5, z), Vector3(0.09, h+0.17, 0.085), BRASS)
		if i > 0:
			for j in 5:
				_quad(last[j], row[j], row[j+1], last[j+1], BRASS if j in [0, 4] else TIMBER)
			_quad(last[0], last[5], row[5], row[0], DECK.darkened((i%3)*0.065))
			for j in [1, 3]:
				var a := last[j].lerp(last[j+1], 0.56)
				var b := row[j].lerp(row[j+1], 0.56)
				var trim := Vector3.RIGHT * (0.012 if j == 3 else -0.012)
				_quad(a+trim, b+trim, b+trim+Vector3.UP*0.037, a+trim+Vector3.UP*0.037, color)
		last = row
		if i % 2 == 0:
			for side: float in [-1.0, 1.0]:
				_box(Vector3(side*w, h+0.12, z), Vector3(0.07, 0.32, 0.07), TIMBER)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side*0.70, 0.73, 0), Vector3(0.065, 0.07, 2.4), color)
		if not tower:
			for j in 17:
				_box(Vector3(side*0.53, 0.88, j*0.11-0.88), Vector3(0.18, 0.89, 0.105),
						Color("#d8b461").darkened(j%3*0.09), -side*0.24)
	# Foredeck planks, a raised prow, and a transverse mooring rail.
	for i in 6:
		var span := 0.95 - i*0.085
		_box(Vector3(0, 0.59+i*0.036, 1.32+i*0.13), Vector3(span, 0.075, 0.115), DECK.darkened(i%2*0.09))
	_box(Vector3(0, 0.92, 1.74), Vector3(0.74, 0.055, 0.07), TIMBER)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side*0.21, 0.85, 1.74), Vector3(0.064, 0.32, 0.08), TIMBER)
	_box(Vector3(0, 0.82, -0.2), Vector3(0.82, 0.65, 1.38), TIMBER)
	for level in (2 if tower else 1):
		var y := 1.12 + level * 0.67
		var width := 1.32 - level*0.24
		_box(Vector3(0, y, -0.2), Vector3(width, 0.10, 1.82-level*0.32), BRASS)
		var length := 1.98-level*0.34
		_box(Vector3(0, y+0.72, -0.2), Vector3(0.095,0.11,length+0.16), BRASS)
		for side: float in [-1.0, 1.0]:
			for slat in 16:
				var z := -0.2 + length * (slat/15.0-0.5)
				_box(Vector3(side*width*0.32, y+0.637, z), Vector3(width*0.72,0.032,0.044),
						TILE.lightened(0.18) if tower else BRASS, side*0.33)
			_box(Vector3(side*width*0.64, y+0.425, -0.2), Vector3(0.075,0.08,length+0.13), TIMBER)
			_box(Vector3(side*(width/2-0.14), y+0.17, -0.2), Vector3(0.07,0.11,1.29), color)
			for j in 4:
				_box(Vector3(side*(width/2-0.14), y+0.24, (j-1.5)*0.35-0.2), Vector3(0.075, 0.52, 0.08), Color("#a23922"))
			_box(Vector3(side*width*0.32, y+0.57, -0.2), Vector3(width*0.72, 0.12, 1.98-level*0.34),
					TILE if tower else DECK, side*0.33)
		for j in 7:
			_box(Vector3((j-3)*0.117, y+0.19, 0.38), Vector3(0.045,0.30,0.05), TIMBER)
		_box(Vector3(0, y+0.31, 0.38), Vector3(0.85,0.055,0.065), color)
	_flag(color, 0, 3.0 if tower else 2.23, -1.05)
	_finish()
	for side: float in [-1.0, 1.0]:
		_begin()
		for i in 5:
			_box(Vector3(side*0.44, -0.16, i*0.4-0.8), Vector3(1.04, 0.055, 0.08), TIMBER, side*0.36)
			_box(Vector3(side*0.89, -0.33, i*0.4-0.8), Vector3(0.35, 0.075, 0.16), DECK, side*0.36)
		var oar := _finish()
		oar.position = Vector3(side*0.65, 0.38, 0)
		_oars.append(oar)
	if tower:
		scale *= 1.18


func row(delta: float) -> void:
	_phase += delta * 5.0
	for oar in _oars:
		oar.rotation.y = sin(_phase) * signf(oar.position.x) * 0.56
		oar.position.y = 0.38 + cos(_phase) * 0.12
