extends Node3D
## Clocked by the spell simulation. All offsets, fragments and forks are
## reconstructible from age and local geometry, without gameplay RNG draws.
const Ward := preload("res://scripts/rts/combat/spell_ward_mesh.gd")
const COMMON := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform float tick;
float hash(vec2 xy) {
	vec3 p = fract(xy.xyx * vec3(.1031,.11369,.13787));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x+p.y)*p.z);
}
float noise2(vec2 p) {
	vec2 cell = floor(p), f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash(cell), hash(cell+vec2(1.,0.)),f.x),
			mix(hash(cell+vec2(0.,1.)), hash(cell+vec2(1.)),f.x),f.y);
}
float rolling(vec2 p) {
	vec2 q = mat2(vec2(1.68,1.22),vec2(-1.22,1.68))*p;
	return .53*noise2(p)+.31*noise2(q)+.16*noise2(2.21*q+3.);
}
"""
const POOL := """
uniform int kind;
void fragment() {
	vec2 p = UV*2.-1.;
	float r = length(p);
	float grit = rolling(p*11.);
	float ash = rolling(p*6.1+vec2(tick*.014,0.));
	float ridge = (grit-.5)*.19;
	if (kind == 5) {
		float mask = abs(p.x)+abs(p.y)+ridge;
		float hot = smoothstep(.45,.79,ash*.65+noise2(p*33.-tick*.032)*.35);
		ALBEDO = mix(vec3(.019,.007,.003), vec3(.67,.071,.002), hot*hot);
		ALPHA = .89*(1.-smoothstep(.53,.94,mask));
	} else if (kind == 25) {
		float crack = abs(r-.67+ridge*.4);
		ALBEDO = vec3(.033,.021,.007);
		ALPHA = (.45+.46*grit)*(1.-smoothstep(.074,.32,crack));
	} else if (kind == 30) {
		ALBEDO = mix(vec3(.062,.026,.009),vec3(.5,.26,.078),grit);
		ALPHA = .73*(1.-smoothstep(.03,.94,r+ridge));
	} else if (kind == 27) {
		ALBEDO = mix(vec3(.015,.023,.002),vec3(.093,.19,.034),ash);
		ALPHA = .56*(1.-smoothstep(.34,.95,r+ridge));
	} else {
		float now = mod(tick,10.);
		float flash = exp(-now*.42)+.34*exp(-pow(abs(now-4.),2.));
		float pulse = exp(-r*(12.+4.*ash));
		float ground = 1.-smoothstep(.0,.23,r+ridge*.35);
		ALBEDO = mix(vec3(.033,.025,.022),vec3(.62,.76,.92), pulse*(2.+flash));
		ALPHA = min(.97,.49*ground+flash*(.83*pulse+.16*(1.-smoothstep(.03,.83,r+ridge))));
	}
}
"""
const SHALE := """
varying vec3 local;
float stroke(vec2 p, vec2 a, vec2 b) {
	vec2 v = b-a;
	return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.,1.));
}
float seal_ink(vec2 p) {
	// A sun, three strokes of a trigram and descending vermilion brushwork.
	float sun = abs(length(p-vec2(0.,.73))-.126);
	float bar = min(stroke(p,vec2(-.16,.49),vec2(.16,.49)),
			min(stroke(vec2(abs(p.x),p.y), vec2(.067,.385),vec2(.16,.385)),
				stroke(p,vec2(-.16,.28),vec2(.16,.28))));
	float tail = min(stroke(p,vec2(0.,.28),vec2(-.012,-.44)),
			min(stroke(p,vec2(-.18,.06),vec2(.155,.13)),
				stroke(p,vec2(.155,.13),vec2(-.12,-.22))));
	tail = min(tail,min(stroke(p,vec2(-.12,-.22),vec2(.174,-.14)),
			stroke(p,vec2(.174,-.14),vec2(-.13,-.56))));
	float mark = abs(max(abs(p.x),abs(p.y+.74))-.092);
	return 1.-smoothstep(.014,.052,min(min(sun,mark),min(bar,tail)));
}
void vertex() {
	local = VERTEX;
	VERTEX.y -= max(0.,1.-tick*.18)*max(0.,VERTEX.y+.13);
}
void fragment() {
	vec2 p = vec2(local.x+local.z*.58, local.y+local.z*.38);
	float coarse = .7*rolling(p*4.)+.3*rolling(local.xz*6.);
	float grain = noise2(vec2(local.x-local.y,local.z+local.y)*28.);
	float seam = rolling(vec2(p.x*3.8,p.y*21.-local.x*3.3)+coarse*2.);
	float fleck = smoothstep(.56,.69,seam+.12*grain);
	float foot = smoothstep(-.05,.61,local.y);
	vec3 rock = mix(vec3(.041,.038,.029),vec3(.15,.176,.156),foot);
	rock *= UV2.x*(.22+.82*coarse+.32*grain+.28*fleck);
	float vein = smoothstep(.66,.8,seam)*smoothstep(.4,.75,coarse);
	rock += vein*vec3(.09,.18,.135)*(.62+.31*sin(local.x*4.+tick*.087));
	if (UV2.y>.5) {
		vec2 uv = vec2((UV.x-.51)*4.28,(UV.y-.655)*2.67);
		float edge = max(abs(uv.x),abs(uv.y));
		float edge_wear = .91+.14*grain;
		float ink = seal_ink(vec2(uv.x*.32,uv.y));
		vec3 seal = mix(vec3(.72,.45,.123),vec3(.27,.026,.008),ink);
		rock *= .69+.31*smoothstep(1.,1.24,edge);
		rock = mix(rock,seal*(.63+.17*grain+.1*sin(tick*.08+local.x)),1.-smoothstep(edge_wear,edge_wear+.084,edge));
	}
	ALBEDO = rock;
}
"""
const FIRE := """
varying vec3 spark;
varying float life;
void vertex() {
	spark = INSTANCE_CUSTOM.xyz;
	float up = 1.-UV.y;
	float phase = spark.x * 6.283;
	float t = tick*(.096+spark.y*.062)+phase;
	life = fract(t*.18+spark.y);
	if (spark.z>.8) {
		VERTEX.y += life*1.95;
		VERTEX.x += .26*sin(4.3*life+phase)+life*.61;
	} else if (spark.z>.4) {
		VERTEX.x += up*(.22+.21*sin(t*.4+phase));
	} else {
		VERTEX.y = up*(.95+.16*sin(t)+.105*cos(1.81*t))-.5;
		VERTEX.x += up*up*(.15+.17*sin(t*1.37))-.034;
	}
}
void fragment() {
	float t = tick*(.059+.026*spark.y)+spark.x*8.;
	float y = 1.-UV.y;
	float x = UV.x*2.-1.;
	if (spark.z>.8) {
		ALBEDO = vec3(1.,.47,.07);
		ALPHA = (1.-smoothstep(.1,1.,length(vec2(x,y*2.-1.))))*(1.-life*life);
	} else if (spark.z>.4) {
		vec2 p = vec2(x-.37*y,2.*y-1.);
		float soot = rolling(p*2.65+vec2(spark.x*20.,-t*.44));
		float density = smoothstep(.28,.74,soot)*(1.-smoothstep(.07,1.,length(p)+.31*(.5-soot)));
		ALBEDO = mix(vec3(.051,.025,.017),vec3(.26,.22,.183),soot);
		ALPHA = .47*density;
	} else {
		vec2 at = vec2(x*2.4+spark.x*21.,y*2.6-t);
		float curl = rolling(at+vec2(.4*sin(9.*y-t),0.));
		float lick = rolling(at*2.25+curl*1.58);
		float sway = sin(6.6*y-t*3.2)*.19+sin(13.*y-t*4.3)*.11;
		float lateral = x+sway*y+(curl-.5)*.79;
		float body = .6-y*.89-abs(lateral)*.61+(curl-.5)*1.2+(lick-.5)*.72;
		float heat = smoothstep(.015,.58,body);
		vec3 flame = mix(vec3(.29,.017,.002),vec3(.98,.108,.003),smoothstep(.03,.35,heat));
		flame = mix(flame,vec3(1.,.44,.023),smoothstep(.31,.85,heat));
		ALBEDO = mix(flame,vec3(1.,.85,.23),smoothstep(.74,1.,heat));
		ALPHA = smoothstep(-.16,.096,body)*smoothstep(.0,.175,y+.096*(lick-.5))*(1.-smoothstep(.72,1.,y))
				*(1.-smoothstep(.71,.98,abs(x)))*.94;
	}
}
"""
const VORTEX := """
void vertex() {
	float h = UV.y;
	float sway = tick*.086+h*4.6;
	float wobble = .12*sin(3.*UV.x*6.283-sway)+.072*cos(UV.x*6.283+2.*sway);
	VERTEX.xz *= 1.+wobble;
	VERTEX.x += h*h*(.57+.3*sin(sway));
	VERTEX.z += h*h*.21*cos(sway*.9);
}
void fragment() {
	float h = UV.y;
	float a = UV.x*6.283185 - tick*.138;
	vec2 p = vec2(sin(a),cos(a));
	float dust = rolling(p*1.61+h*3.55+vec2(0.,tick*.015));
	float grit = noise2(p*6.2+h*17.);
	float phase = 2.*a-h*17.5+2.36*dust+.45*sin(7.*h-tick*.055);
	float band = sin(phase)+.41*sin(phase*3.+grit);
	float wake = smoothstep(.39,1.1,band);
	float filament = pow(max(0.,cos(phase*3.+2.1*dust)),8.);
	vec3 earth = mix(vec3(.089,.05,.023),vec3(.52,.31,.135),dust);
	vec3 air = mix(vec3(.12,.13,.13),vec3(.8,.8,.64),dust);
	ALBEDO = mix(earth,air,smoothstep(.07,.72,h))*(.53+.63*wake+.54*filament+.43*grit);
	ALPHA = (.046+.46*wake+.23*filament)*smoothstep(.21,.66,dust+.24*grit)
			*(1.-smoothstep(.61,.97,h+.17*(dust-.45)));
}
"""
const HAZE := """
uniform bool poison;
varying vec2 seed;
void vertex() {
	seed = INSTANCE_CUSTOM.xy;
	float t = tick*.047+6.283*seed.x;
	VERTEX.x += sin(t)*.094;
	VERTEX.y += cos(1.63*t)*.103;
}
void fragment() {
	vec2 p = UV*2.-1.;
	float t = tick*.014;
	float vapor = rolling(p*1.93+seed*53.+vec2(-t,t*.56));
	float soft = 1.-smoothstep(.12,.94,length(p)+.57*(vapor-.5));
	float density = smoothstep(.26,.75,vapor)*soft;
	vec3 light = poison ? vec3(.51,.52,.142) : vec3(.65,.46,.23);
	vec3 dark = poison ? vec3(.051,.119,.033) : vec3(.139,.071,.032);
	ALBEDO = mix(dark,light,vapor);
	ALPHA = density*(poison ? .53 : .42);
}
"""
const LIGHTNING := """
void fragment() {
	float p = abs(UV.x*2.-1.);
	float core = 1.-smoothstep(.008,.123,p);
	float flash = mod(tick,10.);
	float surge = .21+.77*exp(-flash*.55)+.52*exp(-pow(abs(flash-4.),2.));
	float strength = clamp(surge,0.,1.) * UV2.x;
	float front = flash > 8. ? (flash-8.)*.61 : 1.;
	ALBEDO = mix(vec3(.27,.45,.72),vec3(.97,1.,1.),core);
	ALPHA = min(1.,1.42*core+.58*pow(max(0.,1.-p),3.4))*strength*(1.-smoothstep(front,front+.08,UV.y));
}
"""
static var _shaders := {}
var _dust: ShaderMaterial
var _body := ShaderMaterial.new()
var _base := ShaderMaterial.new()
var _bolt: MeshInstance3D
var _contact: MeshInstance3D
var _plumes: MultiMesh
var _foot := Vector3.INF
var _last_strike := -1
var _radius := 1.0
var _site := 0
var _wall: Array[Vector3] = []


static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var shader := Shader.new()
		shader.code = COMMON + code
		_shaders[code] = shader
	return _shaders[code]


func _layer(mesh: Mesh, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


func _batch(mesh: Mesh, material: Material, count: int) -> MultiMesh:
	var detail := MultiMeshInstance3D.new()
	detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	detail.material_override = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.instance_count = count
	batch.mesh = mesh
	detail.multimesh = batch
	detail.extra_cull_margin = 2.0
	add_child(detail)
	return batch


func build(id: int, radius: float, wall: Array[Vector3]) -> void:
	_radius = radius
	_wall = wall
	_base.shader = _shader(POOL)
	_base.set_shader_parameter("kind", id)
	_base.render_priority = -2
	_contact = _layer(null, _base)


func _assemble(id: int, center: Vector3) -> void:
	# Avoid stamping identical fires into nearby cells. Moving dust uses a
	# fixed seed so restoring a drifting field cannot rearrange the plume.
	if id != 30:
		_site = floori(center.x) * 103 + floori(center.z) * 71
	match id:
		5: _fire()
		23:
			_body.shader = _shader(LIGHTNING)
			_bolt = _layer(null, _body)
		25:
			_body.shader = _shader(SHALE)
			if not _wall.is_empty():
				var rocks := _layer(Ward.build(_wall, _site), _body)
				rocks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				_wall = []
		27: _haze(true)
		30: _vortex()


# The caller positions the art after build(). Drape the footprint once
# at that location. A drifting whirlwind only resamples after half a tile.
func _drape(id: int, center: Vector3) -> void:
	var region := get_parent().get_parent() as RtsRegion
	var mesh := PlaneMesh.new()
	mesh.size = Vector2.ONE * _radius * (3. if id == 25 else 2.2)
	var divisions := ceili(mesh.size.x) - 1
	mesh.subdivide_width = divisions
	mesh.subdivide_depth = divisions
	var arrays := mesh.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if region != null:
		for i in points.size():
			var probe := center + points[i]
			probe.y = 0.
			points[i].y = region.ground_position(probe).y - center.y + .061
		if _plumes != null:
			for i in _plumes.instance_count:
				var offset := _plumes.get_instance_transform(i)
				var probe := center + offset.origin
				probe.y = 0.
				offset.origin.y += region.ground_position(probe).y - center.y + .09
				_plumes.set_instance_transform(i, offset)
	arrays[Mesh.ARRAY_VERTEX] = points
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_contact.mesh = surface
	_foot = center


func _fire() -> void:
	_body.shader = _shader(FIRE)
	var batch := _batch(QuadMesh.new(), _body, 66)
	_plumes = batch
	var rng := RandomNumberGenerator.new()
	rng.seed = 374 + _site
	# Low flame fronts follow the diamond footprint. The smoke and sparks
	# share the same batch, with separate lifetimes in the vertex shader.
	for i in batch.instance_count:
		var flame := i < 24
		var smoke := i >= 24 and i < 36
		var angle := i * 2.4 + rng.randf_range(-.3, .3)
		var reach := _radius / (absf(sin(angle)) + absf(cos(angle)))
		var distance := sqrt(float(i % 24) / 24.) * reach * (.81 if flame else .74)
		var h := rng.randf_range(.69, 1.86) * (1.28 - .43 * distance / reach)
		var size := Vector3(rng.randf_range(.86, 1.52), h, 1)
		if smoke:
			size = Vector3(2.1, 2.9, 1)
		elif not flame:
			size = Vector3(.043, .087, 1)
		var at := Vector3(cos(angle) * distance, size.y * .5 - .083, sin(angle) * distance)
		if smoke:
			at.y += rng.randf_range(-.21, .23)
		var basis := Basis(Vector3.UP, rng.randf_range(-.34, .34)).scaled_local(size)
		batch.set_instance_transform(i, Transform3D(basis, at))
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0. if flame else (.5 if smoke else 1.)))


func _haze(poison: bool) -> void:
	var material := _body if poison else ShaderMaterial.new()
	material.shader = _shader(HAZE)
	material.set_shader_parameter("poison", poison)
	if not poison:
		_dust = material
	var batch := _batch(QuadMesh.new(), material, 22 if poison else 13)
	if poison:
		_plumes = batch
	var rng := RandomNumberGenerator.new()
	rng.seed = 151 + _site
	for i in batch.instance_count:
		var a := 2.4 * i
		var distance := sqrt(float(i)/batch.instance_count) * _radius * (.73 if poison else .66)
		var width := _radius * rng.randf_range(.7, 1.17) if poison else rng.randf_range(.82, 1.47)
		var h := rng.randf_range(1.1, 1.97) if poison else rng.randf_range(.48, .91)
		var at := Vector3(distance * sin(a), h * .26, distance * cos(a))
		batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(width, h, 1.)), at))
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0.))


func _vortex() -> void:
	_body.shader = _shader(VORTEX)
	var sweep := SurfaceTool.new()
	sweep.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 16:
		for j in 24:
			for delta: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
				var uv := (Vector2(j, i) + delta) / Vector2(24, 16)
				var angle := TAU * uv.x
				var width := _radius * (.21 + .99 * pow(uv.y, 1.35) + .28 * exp(-uv.y*10.))
				sweep.set_uv(uv)
				sweep.add_vertex(Vector3(cos(angle) * width, uv.y * 3.93, sin(angle) * width))
	sweep.index()
	_layer(sweep.commit(), _body)
	_haze(false)

# Displace midpoints at successively finer scales. A continuous, tapered
# ribbon avoids bright seams at bends and keeps side forks thread-thin.
static func _arc(rng: RandomNumberGenerator, start: Vector3, end: Vector3, steps: int, rough: float) -> PackedVector3Array:
	var points := PackedVector3Array([start, end])
	for depth in steps:
		var path := PackedVector3Array([start])
		for j in range(1, points.size()):
			var mid := points[j-1].lerp(points[j], .5)
			mid += Vector3(rng.randf_range(-1., 1.), rng.randf_range(-.41, .41), rng.randf_range(-.67, .67)) * rough
			path.append(mid)
			path.append(points[j])
		points = path
		rough *= .56
	return points


static func _ribbon(st: SurfaceTool, path: PackedVector3Array, width: float, light: float, fade := .83) -> void:
	var last := path.size() - 1
	var prev := Vector3.ZERO
	for i in path.size():
		var tangent := path[mini(i+1, last)] - path[maxi(0, i-1)]
		var side := Vector3(tangent.y - .55*tangent.z, -tangent.x, 0.).normalized()
		var axis := side * width * (1. - i * fade / last)
		if i > 0:
			if axis.dot(prev) < 0.:
				axis = -axis
			for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
				var j := i if uv.y > 0. else i - 1
				var p := path[j]
				st.set_uv(Vector2(uv.x, 1. - maxf(p.y, 0.) / 9.))
				st.set_uv2(Vector2(light * (1. - .55*fade*j/last), 0.))
				st.add_vertex(p + (axis if uv.y > 0. else prev) * (uv.x * 2. - 1.))
		prev = axis


func _strike(index: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 527 + index * 2311 + _site
	var start := Vector3(rng.randf_range(-2.4, 2.4), 9., rng.randf_range(-1., 1.))
	var trunk := _arc(rng, start, Vector3.ZERO, 6, 1.32)
	_ribbon(st, trunk, .31, 1.27, .17)
	for fork in 6:
		var root := trunk[rng.randi_range(17, 58)]
		var reach := rng.randf_range(.58, minf(_radius*.64, 1. + root.y*.44))
		var target := root + Vector3(reach if fork % 2 == 0 else -reach, -reach*rng.randf_range(.46, 1.24), rng.randf_range(-1., 1.))
		target.y = maxf(.05, target.y)
		var branch := _arc(rng, root, target, 4, reach*.29)
		_ribbon(st, branch, .167, .87)
		var end := branch[8] + Vector3(rng.randf_range(-.62, .62), -.38, rng.randf_range(-.39, .39))
		end.y = maxf(.05, end.y)
		_ribbon(st, _arc(rng, branch[8], end, 3, .19), .075, .64)
	for branch in 5:
		var a := rng.randf_range(-PI, PI)
		var tip := Vector3(sin(a), 0., cos(a)) * _radius * rng.randf_range(.19, .74)
		var trail := _arc(rng, Vector3.ZERO, tip, 4, tip.length()*.21)
		var region := get_parent().get_parent() as RtsRegion
		for i in trail.size():
			trail[i].y = absf(trail[i].y) * .36
			if region != null:
				var probe := _foot + trail[i]
				probe.y = 0.
				trail[i].y += region.ground_position(probe).y - _foot.y + .09
		_ribbon(st, trail, .17, .74)
	var sky := start + Vector3(rng.randf_range(-3., 3.), 25., 0.)
	_ribbon(st, _arc(rng, sky, start, 6, 1.94), .31, 1.27, 0.)
	_bolt.mesh = st.commit()
	_last_strike = index


func animate(id: int, age: int) -> void:
	var center := (get_parent() as Node3D).position
	if _foot == Vector3.INF:
		_assemble(id, center)
	if _foot == Vector3.INF or (id == 30 and _foot.distance_squared_to(center) > .25):
		_drape(id, center)
	_body.set_shader_parameter("tick", float(age))
	_base.set_shader_parameter("tick", float(age))
	if _dust != null:
		_dust.set_shader_parameter("tick", float(age))
	if id == 23:
		var strike := floori((age + 2) / 10.0)
		if strike != _last_strike:
			_strike(strike)
