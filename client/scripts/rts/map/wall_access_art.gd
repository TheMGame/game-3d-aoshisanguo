extends RefCounted
## Solid masonry access to the wall walk. The banners share meshes citywide.
const DARK := "59351e"
const IRON := "383537"
const GOLD := "e4ac53"
# The same cross section drives the paving, wheel ruts, walking paths,
# ground reservation and picking. Positive offsets point toward the wall.
const WIDTH := 2.04
const EDGE := WIDTH / 2.0
const CURB := 0.16
const LIP := 0.02
const OVERLAP := 0.08
const ROAD_START := -EDGE + CURB
const ROAD_WIDTH := WIDTH - CURB - LIP - OVERLAP
const TRACK := ROAD_START + LIP + ROAD_WIDTH * 0.5
const COPING := [Vector2(0, 0), Vector2(-LIP, 0), Vector2(-LIP, 0.076),
		Vector2(0, 0.096), Vector2(CURB, 0.096), Vector2(CURB + LIP, 0.076),
		Vector2(CURB + LIP, 0), Vector2(CURB, 0)]
static var _stone: ShaderMaterial
static var _box: Array
static var _wood: StandardMaterial3D
static var _mast: ArrayMesh
static var _cloth: ArrayMesh
static var _silk: Shader
static var _colors := {}


static func _start() -> SurfaceTool:
	if _wood == null:
		_box = BoxMesh.new().get_mesh_arrays()
		_wood = StandardMaterial3D.new()
		_wood.vertex_color_use_as_albedo = true
		_wood.roughness = 0.86
		var noise := FastNoiseLite.new()
		noise.frequency = 0.18
		var image := noise.get_image(64, 64)
		for y in 64:
			for x in 64:
				var c := 0.65 + image.get_pixel(x, y).r * 0.35
				image.set_pixel(x, y, Color(c, c, c))
		image.generate_mipmaps()
		_wood.albedo_texture = ImageTexture.create_from_image(image)
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(_wood)
	return s


static func _beam(s: SurfaceTool, start: Vector3, end: Vector3, width: float, height: float, color: String) -> void:
	var axis := start.direction_to(end)
	var across := Vector3.RIGHT if absf(axis.y) > 0.999 else Vector3.UP.cross(axis).normalized()
	var frame := Basis(across, axis.cross(across), axis)
	var size := Vector3(width, height, start.distance_to(end))
	var center := start.lerp(end, 0.5)
	s.set_color(Color(color).srgb_to_linear())
	for i in _box[Mesh.ARRAY_INDEX]:
		var vertex: Vector3 = _box[Mesh.ARRAY_VERTEX][i] * size
		s.set_uv(Vector2((vertex.x + vertex.y) * 2.5 + center.y, vertex.z * 0.34 + center.x))
		s.set_normal(frame * _box[Mesh.ARRAY_NORMAL][i])
		s.add_vertex(center + frame * vertex)


static func _put(parent: Node3D, mesh: Mesh, id: String, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = id
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	return node


static func stone_material() -> ShaderMaterial:
	if _stone == null:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.105
		var grain := noise.get_seamless_image(256, 256)
		grain.generate_mipmaps()
		_stone = ShaderMaterial.new()
		_stone.shader = Shader.new()
		_stone.shader.code = STONE_SHADER
		_stone.set_shader_parameter("weather", ImageTexture.create_from_image(grain))
		_stone.set_shader_parameter("road_center", TRACK - ROAD_START)
	return _stone


static func add_causeway(parent: Node3D, centers: PackedVector3Array, outward: PackedVector3Array) -> void:
	if centers.size() < 2 or centers.size() != outward.size():
		return
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(stone_material())
	var along := 0.0
	var base := minf(-0.55, centers[0].y - 0.45)
	# The low rail wraps around the end of the landing. Its last side
	# course and the return share one mitre, whichever way the bank faces.
	var back := Vector3.UP.cross(outward[-1]).normalized()
	if back.dot(centers[-2] - centers[-1]) < 0.0:
		back = -back
	for i in centers.size() - 1:
		var a := centers[i]
		var b := centers[i + 1]
		var run := (b - a).slide(Vector3.UP).length()
		if run < 0.001:
			continue
		# Subdivide the foot to taper the rail into the ground.
		var divisions := ceili(run / 0.45) if along < 1.75 else 1
		for j in divisions:
			var lo := float(j) / divisions
			var hi := float(j + 1) / divisions
			var from := a.lerp(b, lo)
			var to := a.lerp(b, hi)
			var left := outward[i].lerp(outward[i + 1], lo).normalized()
			var right := outward[i].lerp(outward[i + 1], hi).normalized()
			var span := Vector2(along + lo * run, along + hi * run)
			var end := i == centers.size() - 2 and j == divisions - 1
			var style := 3 if b.y - a.y > 0.01 else 1
			_strip(s, from, to, left, right, ROAD_START, EDGE, span, style)
			var lower_a := Vector3(from.x, base, from.z)
			var lower_b := Vector3(to.x, base, to.z)
			_strip(s, lower_a, lower_b, left, right, -EDGE, EDGE, span, 0, Vector3.DOWN)
			_side(s, lower_a + left * EDGE, lower_b + right * EDGE, from + left * EDGE, to + right * EDGE, left, span)
			_rail(s, from - left * EDGE, to - right * EDGE, left, right + back if end else right, span, base)
		along += run
	_foot(s, centers[0], outward[0], centers[0] - centers[1], base)
	var edge := outward[-1] * EDGE
	_rail(s, centers[-1] - edge, centers[-1] + edge, back + outward[-1], back, Vector2(along, along + WIDTH), base)
	s.index()
	_put(parent, s.commit(), "StoneCauseway", Vector3.ZERO)


static func _guard(at: Vector3, distance: float) -> Vector3:
	# Round the approach down into a low curb at the foot of the slope.
	return at + Vector3.UP * (0.055 + 0.40 * smoothstep(0.0, 1.75, distance))


static func _rail(s: SurfaceTool, a: Vector3, b: Vector3, x: Vector3, y: Vector3,
		span: Vector2, base: float) -> void:
	var p := _guard(a, span.x)
	var q := _guard(b, span.y)
	var outward := (x + y).normalized()
	var lo := Vector3(a.x, base, a.z)
	var hi := Vector3(b.x, base, b.z)
	# Continuous brickwork under the sloped coping. Mortar joints remain horizontal.
	_side(s, lo, hi, p, q, -outward, span)
	_side(s, a + x * CURB, b + y * CURB, p + x * CURB, q + y * CURB, outward, span)
	# A slightly projecting dressed stone course with a chamfer on either edge.
	for i in COPING.size() - 1:
		var u: Vector2 = COPING[i]
		var v: Vector2 = COPING[i + 1]
		var face := outward * (u.y - v.y) + Vector3.UP * (v.x - u.x)
		_quad(s, p + x * u.x + Vector3.UP * u.y, p + x * v.x + Vector3.UP * v.y,
				q + y * v.x + Vector3.UP * v.y, q + y * u.x + Vector3.UP * u.y, face,
				Vector2(i * 0.1, span.x), Vector2((i + 1) * 0.1, span.y), 2)


static func _foot(s: SurfaceTool, center: Vector3, outward: Vector3, normal: Vector3, base: float) -> void:
	var lower := Vector3(center.x, base, center.z)
	var top := _guard(center, 0.0)
	_side(s, lower - outward * EDGE, lower + outward * EDGE, center - outward * EDGE, center + outward * EDGE,
			normal, Vector2(0, WIDTH))
	_side(s, center - outward * EDGE, center + outward * ROAD_START, top - outward * EDGE, top + outward * ROAD_START,
			normal, Vector2(0, CURB))
	var outside := top - outward * (EDGE + LIP)
	var inside := top + outward * (ROAD_START + LIP)
	var up := Vector3.UP * 0.076
	_quad(s, outside, inside, inside + up, outside + up, normal, Vector2.ZERO, Vector2(CURB + 2 * LIP, up.y), 4)
	_quad(s, outside + up, inside + up, inside + up + (Vector3.UP - outward) * LIP,
			outside + up + (Vector3.UP + outward) * LIP, normal, Vector2.ZERO, Vector2(CURB, LIP), 4)


static func _side(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		facing: Vector3, span: Vector2) -> void:
	_quad(s, a, b, d, c, facing, Vector2(span.x, a.y), Vector2(span.y, d.y), 0)


static func _strip(s: SurfaceTool, a: Vector3, b: Vector3, x: Vector3, y: Vector3,
		u: float, v: float, span: Vector2, surface: int, facing := Vector3.UP) -> void:
	_quad(s, a + x * u, a + x * v, b + y * v, b + y * u, facing,
			Vector2(u - ROAD_START, span.x), Vector2(v - ROAD_START, span.y), surface)


static func _quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		facing: Vector3, uv_min: Vector2, uv_max: Vector2, style: int) -> void:
	# The walk can climb to the left or right of the same gateway.
	var normal := (d - b).cross(c - a).normalized()
	if normal.is_zero_approx():
		return
	var reverse := normal.dot(facing) < 0
	var corners := [a, b, c, d]
	var coords := [uv_min, Vector2(uv_max.x, uv_min.y), uv_max, Vector2(uv_min.x, uv_max.y)]
	s.set_normal(-normal if reverse else normal)
	s.set_uv2(Vector2(style, 0))
	for i in ([0, 2, 1, 0, 3, 2] if reverse else [0, 1, 2, 0, 2, 3]):
		var point: Vector3 = corners[i]
		var uv: Vector2 = coords[i]
		if style == 0:
			uv.y = point.y
		s.set_uv(uv)
		s.add_vertex(point)


const STONE_SHADER := """
shader_type spatial;
uniform sampler2D weather : filter_linear_mipmap, repeat_enable;
uniform float road_center;
varying float altitude;
void vertex() {
	altitude = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}
float hash_stone(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
void fragment() {
	// Linear-space colours sampled from the wall kit's warm grey granite.
	int style = int(UV2.x + 0.5);
	bool brick = style == 0;
	bool slope = style == 3;
	bool road = style == 1 || slope;
	vec2 size = brick ? vec2(0.418, 0.111) : vec2(0.62, 0.475);
	if (style == 2) size = vec2(4.0, 0.81);
	// Full-width grip stones on the incline, regular pavers on level ground.
	if (slope) size = vec2(road_center * 2.0, 0.68);
	if (style == 4) size = vec2(0.63, 4.0);
	float fleck = texture(weather, UV * vec2(0.55, 0.97)).r - 0.5;
	float pores = texture(weather, UV * 1.55).r - 0.5;
	float patina = texture(weather, UV * vec2(0.13,0.075)).r - 0.5;
	float grit = texture(weather, UV * vec2(0.93, 2.62)).r - 0.5;
	vec2 wear = vec2(grit + 0.25 * patina, pores + fleck * 0.35);
	vec2 grid = (UV + wear * (brick ? 0.041 : 0.026)) / size;
	if (brick) grid.x += 0.5 * mod(floor(grid.y), 2.0);
	vec2 id = floor(grid);
	vec2 edge = abs(fract(grid) - 0.5);
	vec2 seam = (0.5 - edge) * size;
	float closest = brick ? min(seam.x * 1.35, seam.y) : min(seam.x, seam.y);
	if (style == 2) closest = seam.y;
	if (style == 4) closest = 0.20;
	float bevel = brick ? 0.014 : 0.019;
	float aa = min(0.046, max(fwidth(UV.x),fwidth(UV.y))) * 0.46;
	float solid = smoothstep(0.0, bevel + aa, closest);
	float rim = smoothstep(0.0, bevel + aa, closest) * (1.0 - smoothstep(bevel, bevel * 1.9 + aa, closest));
	vec3 tint = brick ? vec3(0.216,0.185,0.163) : vec3(0.204,0.179,0.157);
	if (style == 2 || style == 4) tint *= vec3(1.24,1.23,1.19);
	float weathering = patina * 0.32 + fleck * 0.53 + pores * 0.72 + grit * 0.54;
	tint *= 0.86 + 0.28 * hash_stone(id) + weathering * (brick ? 1.05 : 0.58);
	tint *= mix(brick ? 0.58 : 0.40, 1.0, solid) + 0.21 * rim;
	float grip = 0.0;
	if (slope) {
		float band = abs(fract(grid.y) * size.y - 0.12);
		grip = 1.0 - smoothstep(0.029, 0.062 + aa, band);
		tint *= 1.0 + grip * 0.16;
	}
	if (road) {
		float rut = abs(abs(UV.x - road_center) - 0.47);
		tint *= 1.0 - 0.085 * (1.0 - smoothstep(0.01, 0.12, rut));
		tint *= mix(0.65, 1.0, smoothstep(0.0, 0.19, UV.x));
	}
	float damp = 1.0 - smoothstep(0.0, 0.77, altitude + patina * 0.27);
	ALBEDO = tint * mix(vec3(1.0), vec3(0.59,0.67,0.57), damp);
	ROUGHNESS = 0.91;
	// Perturb the face normal using the relief gradient in view space.
	float relief = solid * 0.009 + grip * 0.018 + fleck * 0.018 + pores * 0.013 + grit * 0.011;
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 a = cross(dy, NORMAL);
	vec3 b = cross(NORMAL, dx);
	float det = dot(dx, a);
	vec3 grad = (a * dFdx(relief) + b * dFdy(relief)) / max(abs(det), 0.0000001);
	NORMAL = normalize(NORMAL - sign(det) * grad * 0.88);
}
"""


static func add_banner(parent: Node3D, at: Vector3, color: Color) -> MeshInstance3D:
	if _mast == null:
		var s := _start()
		_beam(s, Vector3.DOWN * 0.28, Vector3.UP * 2.83, 0.078, 0.078, DARK)
		_beam(s, Vector3.DOWN * 0.08, Vector3.UP * 0.26, 0.215, 0.215, IRON)
		for y in [0.24, 1.18, 1.34, 2.42, 2.61, 2.76]:
			_beam(s, Vector3.UP * y, Vector3.UP * (y + 0.063), 0.111, 0.111, GOLD)
		var finial := Vector3.UP * 2.941
		for signum: int in [-1, 1]:
			var tip := finial + Vector3.UP * (signum * 0.194)
			_beam(s, finial + Vector3(-0.10, signum * -0.024, 0), tip, 0.057, 0.075, GOLD)
			_beam(s, finial + Vector3(0.10, signum * -0.024, 0), tip, 0.057, 0.075, GOLD)
		_beam(s, Vector3.UP * 3.097, Vector3.UP * 3.175, 0.062, 0.062, GOLD)
		s.index()
		_mast = s.commit()
		_cloth = _make_cloth()
		_silk = Shader.new()
		_silk.code = FLAG_SHADER
	var mast := _put(parent, _mast, "BannerPole", at)
	var flag := _put(mast, _cloth, "Banner", Vector3(0.036, 2.55, 0))
	flag.extra_cull_margin = 0.4
	set_banner_color(flag, color)
	return flag


static func set_banner_color(flag: MeshInstance3D, color: Color) -> void:
	if not _colors.has(color):
		var material := ShaderMaterial.new()
		material.shader = _silk
		material.set_shader_parameter("team", color)
		_colors[color] = material
	flag.material_override = _colors[color]


static func _make_cloth() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in 13:
		for x in 25:
			var uv := Vector2(x / 24.0, y / 12.0)
			# Split swallowtail, bound into the cloth instead of a cutout.
			var fork := (1.0 - absf(uv.y * 2.0 - 1.0)) * pow(uv.x, 5.0)
			surface.set_uv(uv)
			surface.set_normal(Vector3.BACK)
			surface.add_vertex(Vector3(1.77 * uv.x - 0.292 * fork, -1.275 * uv.y, 0))
			if y < 12 and x < 24:
				var i := y * 25 + x
				for index in [i, i + 1, i + 25, i + 25, i + 1, i + 26]:
					surface.add_index(index)
	return surface.commit()


const FLAG_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 team : source_color;
void vertex() {
	float u = UV.x;
	float phase = TIME * 3.8 - u * 7.6 + UV.y * 0.86 + MODEL_MATRIX[3].x * 0.47;
	VERTEX.z += u * (0.245 * sin(phase) + 0.055 * sin(phase * 2.1));
	VERTEX.y += u * (0.074 * cos(phase) - 0.08);
	VERTEX.x -= u * 0.054 * (1.0 - cos(phase));
	NORMAL = normalize(vec3(u * cos(phase), 0.10 * sin(phase), 1.0));
}
void fragment() {
	vec2 p = abs((UV - vec2(0.43, 0.5)) * vec2(1.39, 1.0));
	float d = p.x + p.y;
	float edge = min(min(UV.y, 1.0 - UV.y), min(UV.x, 1.0 - UV.x) * 1.39);
	float hem = 1.0 - step(0.044, edge) + step(0.073, edge) - step(0.087, edge);
	float crest = step(0.246, d) - step(0.31, d);
	crest += (1.0 - step(0.174, d)) * step(0.067, d);
	crest += (1.0 - step(0.038, min(p.x,p.y))) * step(0.119,d) * (1.0 - step(0.349,d));
	vec3 gold = vec3(1.0, 0.61, 0.12);
	vec3 silk = mix(team.rgb, gold, clamp(hem + crest, 0.0, 1.0));
	ALBEDO = silk;
	EMISSION = silk * 0.19;
	ROUGHNESS = 0.85;
}
"""
