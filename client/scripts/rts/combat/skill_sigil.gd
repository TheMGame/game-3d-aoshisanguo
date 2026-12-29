extends Node3D
## A short, simulation-timed hit. Curves, dust and flecks share one surface
## per mark. Only their age changes on the CPU. No game random draws.
const STROKE := 0
const MIST := 1
const GLINT := 2
const LEAF := 3
const PLATE := 4
const CHIP := 5
const PAPER := 6
const FROST := 7
const SIPHON := 8
const SHIELD := 9
const STONE := 10
const INK := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;
uniform float age;
uniform vec3 towards;
uniform float offset;
varying float kind;
varying float opacity;
varying float time;
float hash(vec2 p) {
	vec3 a = fract(p.xyx * vec3(.1031,.11369,.13787));
	a += dot(a,a.yzx+19.19);
	return fract((a.x+a.y)*a.z);
}
float noise(vec2 p) {
	vec2 a=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash(a), hash(a+vec2(1,0)), f.x),
		mix(hash(a+vec2(0,1)), hash(a+vec2(1,1)),f.x),f.y);
}
// CUSTOM0/1 specify the bend and endpoint relative to the emitter.
// CUSTOM2 holds delay, lifetime, and an initial and final tilt.
void vertex() {
	kind=CUSTOM0.w;
	float t=clamp((age-CUSTOM2.x-offset)/CUSTOM2.y,0.,1.);
	time=t;
	opacity=smoothstep(0.,.115,t)*(1.-smoothstep(.48,1.,t))*COLOR.a;
	vec3 start=VERTEX;
	vec3 bend=CUSTOM0.xyz, end=CUSTOM1.xyz;
	bool line=kind<.5 || abs(kind-8.)<.5;
	float p=t;
	if (line) {
		// Each brush has a moving, pointed nib and a dissolving tail.
		if (kind>7.5) {
			bend+=towards*.5;
			end+=towards;
			p=clamp(t*1.42-(1.-UV.x)*.42,0.,1.);
		} else {
			p=mix(smoothstep(.45,1.,t),smoothstep(0.,.42,t),UV.x);
		}
	}
	vec3 point=start+2.*(1.-p)*p*bend+p*p*end;
	vec3 view=(MODELVIEW_MATRIX*vec4(point,1.)).xyz;
	if (line) {
		vec3 dir=(MODELVIEW_MATRIX*vec4(mix(bend,end-bend,p),0.)).xyz;
		vec2 normal=vec2(-dir.y,dir.x)/max(length(dir.xy),.001);
		view.xy+=normal*(UV.y*2.-1.)*CUSTOM1.w*sqrt(max(0.,sin(3.14159*UV.x)));
	} else {
		float a=mix(CUSTOM2.z,CUSTOM2.w,t);
		mat2 turn=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
		float growth=kind==1. ? .45+1.1*t : .65+.35*sin(t*3.14159);
		view.xy+=turn*((UV-.5)*UV2*growth);
	}
	VERTEX=view;
}
void fragment() {
	vec2 p=UV*2.-1.;
	vec3 dye=pow(COLOR.rgb,vec3(2.2));
	float a=1.;
	float paper=hash(floor(UV*64.));
	if (kind<.5 || abs(kind-8.)<.5) {
		float dry=noise(vec2(UV.x*6.-time*2.,UV.y*15.));
		float rim=abs(p.y)+dry*.33;
		a=(1.-smoothstep(.4,1.1,rim))*(.51+.49*dry);
		a*=smoothstep(.02,.24,UV.x)*smoothstep(.0,.1,1.-UV.x);
		dye=mix(dye*.59, dye*1.28+vec3(.23,.19,.1), 1.-smoothstep(.04,.6,rim));
	} else if (kind>9.5) {
		float mottling=noise(5.*p);
		float edge=max(abs(p.x)+.16*p.y,abs(p.y)+.27*abs(p.x))+.15*mottling;
		a=1.-smoothstep(.79,.96,edge);
		dye*=(.46+.4*mottling+.12*paper)*(.76+.4*step(p.x,-.17));
		dye+=vec3(.29,.22,.12)*smoothstep(.39,.78,p.y+.15*mottling);
	} else if (kind>8.5) {
		float r=length(p);
		float highlight=pow(max(0.,dot(p,vec2(-.6,.8))),4.);
		float rim=smoothstep(.62,.88,r)*(1.-smoothstep(.87,1.,r));
		float fleck=noise(6.*p-vec2(0.,time));
		a=.19*(1.-smoothstep(.45,.91,r))+rim*(.17+.41*fleck+highlight);
		dye*=.38+.37*fleck;
		dye+=vec3(.4,.74,.95)*(rim*.42+highlight);
	} else if (kind<1.5) {
		float f=noise(p*2.5+time*.72)+noise(p*6.-time*.35)*.36;
		a=(1.-smoothstep(.08,1.,length(p)+.26-.42*f))*(.44+.45*f);
		dye*=.65+.45*f;
	} else if (kind<2.5) {
		float r=length(p);
		float light=exp(-r*r*23.);
		a=light+.43*exp(-r*r*3.)+max(0.,1.-r)*exp(-abs(p.x*p.y)*72.)*.63;
		dye=mix(dye,vec3(1.,.96,.75), light*.92);
	} else if (kind<3.5) {
		float vein=abs(p.x+.23*sin(p.y*3.));
		float edge=vein+.91*p.y*p.y;
		a=1.-smoothstep(.65,.94,edge);
		dye*=.69+.44*step(0.,p.x)+.16*paper;
		dye+=vec3(.38,.34,.14)*(1.-smoothstep(.03,.23,vein));
	} else if (kind<4.5) {
		vec2 q=vec2(abs(p.x),p.y);
		float edge=max(max(q.x,q.y+.38*q.x),-q.y+.67*q.x);
		a=1.-smoothstep(.78,.95,edge);
		float rim=smoothstep(.67,.8,edge)*(1.-smoothstep(.8,.96,edge));
		dye*=.41+.38*step(0.,p.x)+.18*paper;
		dye+=vec3(.43,.27,.09)*(rim+.69*step(length(q-vec2(.39,.25)),.16));
	} else if (kind<5.5 || kind>6.5) {
		float edge=abs(p.x+p.y*.19)+.66*abs(p.y)+.27*p.y;
		a=1.-smoothstep(.68,.92,edge);
		dye*=.49+.51*step(0.,p.x)+.18*paper;
		if (kind>6.5) dye+=vec3(.57,.72,.74)*smoothstep(.55,.85,edge);
	} else {
		a=1.-smoothstep(.82,1.,max(abs(p.x),abs(p.y)));
		dye*=.75+.25*paper;
		if (abs(p.x)<.55 && abs(p.y)<.64 && (abs(p.x)<.13 || sin(17.*p.y+p.x*3.)>.34))
			dye*=vec3(.65,.08,.05);
	}
	ALBEDO=dye;
	ALPHA=clamp(a*opacity,0.,1.);
}
"""
static var _shader: Shader
static var _meshes := {}
var _paint := ShaderMaterial.new()
var _brush: SurfaceTool
var _vertices := 0
var _small := false
var _follow: WeakRef


static func duration(id: int) -> float:
	match id:
		3, 7, 9, 24, 26, 37: return 0.68
		2, 14, 15, 22, 33, 36, 41, 51: return 0.43
		_: return 0.55


func _init(id: int, _hostile: bool, small := false, departing := false) -> void:
	_small = small
	if _shader == null:
		_shader = Shader.new()
		_shader.code = INK
	_paint.shader = _shader
	var key := Vector3i(id, int(small), int(departing))
	if not _meshes.has(key):
		_brush = SurfaceTool.new()
		_brush.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 3:
			_brush.set_custom_format(i, SurfaceTool.CUSTOM_RGBA_FLOAT)
		_compose(id, departing)
		_meshes[key] = _brush.commit()
		_brush = null
	var mark := MeshInstance3D.new()
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.mesh = _meshes[key]
	mark.material_override = _paint
	mark.extra_cull_margin = 18.0 if id == 7 else 3.0
	add_child(mark)


func place(id: int, recipient: RtsUnit, caster: RtsUnit) -> void:
	# Body effects move with a running target. Dust, impacts and departures stay put.
	if id not in [7, 9, 24, 36, 40, 41]:
		_follow = weakref(recipient)
	if id == 7 and caster.visible:
		_paint.set_shader_parameter("towards", caster.position - recipient.position)
	if _small:
		var seed_angle := recipient.position.x * 2.61 + recipient.position.z * 3.17
		_paint.set_shader_parameter("offset", absf(sin(seed_angle)) * 0.08)
		if id != 7:
			rotation.y = seed_angle
	if id == 22:
		rotation.y = recipient.rotation.y


func advance(t: float) -> void:
	if _follow != null:
		var target := _follow.get_ref() as RtsUnit
		visible = is_instance_valid(target) and target.visible and target.get_parent() == get_parent()
		if visible:
			position = target.position + Vector3.UP * 0.13
	_paint.set_shader_parameter("age", t)


# Widths for brushstrokes are half widths. Flecks are camera-facing and
# travel on three-dimensional parabolas. A second hit uses a sparser mesh.
func _mark(kind: int, tint: Color, start: Vector3, bend: Vector3, end: Vector3, size: Vector2,
		wait := 0.0, life := 0.89, angle := 0.0, twist := 0.0) -> void:
	var line := kind == STROKE or kind == SIPHON
	if _small:
		tint.a *= 0.75
		size *= 0.83
	_brush.set_custom(0, Color(bend.x, bend.y, bend.z, float(kind)))
	_brush.set_custom(1, Color(end.x, end.y, end.z, size.x))
	_brush.set_custom(2, Color(wait, life, angle, angle + twist))
	_brush.set_color(tint)
	_brush.set_uv2(size)
	var count := 14 if line else 1
	var base := _vertices
	_vertices += (count + 1) * 2
	for i in count + 1:
		for j in 2:
			_brush.set_uv(Vector2(float(i) / count, j))
			_brush.add_vertex(start)
		if i > 0:
			var at := base + (i - 1) * 2
			for k in [0, 1, 2, 2, 1, 3]:
				_brush.add_index(at + k)


func _sweep(tint: Color, a: Vector3, b: Vector3, c: Vector3, width: float, wait := 0.0, life := 0.84) -> void:
	_mark(STROKE, tint, a, b - a, c - a, Vector2.ONE * width, wait, life)


static func _ray(i: int, angle := 0.0) -> Vector3:
	return Vector3.RIGHT.rotated(Vector3.UP, i * 2.4 + angle)


func _flecks(shape: int, tint: Color, count: int, y: float, rise: float, spread: float, size: Vector2) -> void:
	for i in (maxi(2, count / 3) if _small else count):
		var ray := _ray(i, y * 2.1)
		var origin := ray * (0.17 + 0.13 * (i % 3)) + Vector3.UP * (y + 0.11 * (i % 4))
		var end := ray * spread * (0.54 + 0.47 * absf(sin(3.7 * i))) + Vector3.UP * (rise - 0.11 * (i % 4))
		var arc := 0.53 if shape in [PLATE, CHIP] else 0.12
		var bend := end * 0.54 + Vector3.UP * arc + ray.rotated(Vector3.UP, PI / 2.0) * 0.31
		_mark(shape, tint, origin, bend, end, size * (0.67 + 0.19 * (i % 4)),
				fposmod(0.13 * i, 0.24), 0.7, 0.56 * sin(i * 4.4), 1.48 * cos(i * 3.5))


func _compose(id: int, departing: bool) -> void:
	const PALE := Color("fff2bf")
	const JADE := Color("6bdba2")
	const RED := Color("e94b21")
	const GOLD := Color("ffba4e")
	const STEEL := Color("a9d9ed")
	const INK_BLUE := Color("323544c4")
	const DUST := Color("c69a6aad")
	match id:
		1, 3: # Grain in an updraft, or the new leaves of a medicinal sprig.
			var green := id == 3
			var tint := JADE if green else GOLD
			_flecks(MIST, Color(tint, 0.38), 5, 0.0, 0.85, 0.11, Vector2(1.24, 1.56))
			for i in (1 if _small else 3):
				var ray := _ray(i, 0.2)
				_sweep(tint, Vector3.UP * 0.03 - ray * 0.41, ray * 1.45 + Vector3.UP * 0.55,
						ray * 0.23 + Vector3.UP * (1.86 - i * 0.19), 0.067 if green else 0.045, i * 0.07)
			_flecks(LEAF, Color("9ddf86") if green else PALE, 8, 0.04, 1.72, 0.48,
					Vector2(0.17, 0.37) if green else Vector2(0.085, 0.21))
			_flecks(GLINT, PALE, 8, 0.05, 1.53, 0.29, Vector2.ONE * 0.29)
		0, 38, 39: # Scale armour, a membrane, or a rooted stockade.
			var guard := id == 39
			if id == 38:
				_mark(SHIELD, STEEL, Vector3.UP * 0.77, Vector3.UP * 0.12,
						Vector3.UP * 0.23, Vector2(1.93, 2.28))
			for i in (3 if _small else (4 if id == 38 else 7)):
				var ray := _ray(i)
				var side := ray.cross(Vector3.UP)
				if id == 38:
					_sweep(STEEL, ray * 0.33, ray * 1.52 + Vector3.UP * 0.91,
							Vector3.UP * 1.88 - side * 0.31, 0.053, i * 0.043)
				else:
					var start := ray * (0.67 if guard else 0.48) + Vector3.UP * (0.0 if guard else 1.76)
					var shift := Vector3.UP * (0.32 if guard else -1.29)
					_mark(STONE if guard else PLATE, Color("927653") if guard else Color("a7c4cc"), start,
							shift * 0.68 + ray * 0.22, shift, Vector2(0.43, 0.51) * (0.7 + 0.38 * absf(sin(1.4 * i))),
							0.024 * i, 0.76, 0.18 * sin(i), sin(i * 3.7) * 0.4)
			_flecks(MIST if guard else GLINT, DUST if guard else PALE, 8, 0.06, 0.58, 0.53,
					Vector2.ONE * (0.86 if guard else 0.33))
		2, 15, 51: # Rising sabre, blood oath and a single bright diagonal cut.
			var stroke := PALE if id == 51 else (RED if id == 15 else GOLD)
			var start := Vector3(-0.83, 0.1, 0.3)
			var tip := Vector3(0.88, 1.83, 0.31)
			_sweep(stroke, start, Vector3(0.61, 0.5, 0.76), tip, 0.16)
			if id == 15:
				_sweep(RED, Vector3(0.84, 0.18, 0.44), Vector3(0.08, 1.2, 0.37),
						Vector3(-0.78, 1.62, 0.26), 0.13, 0.1)
			elif id == 51:
				_sweep(STEEL, start, Vector3(0.12, 0.67, 0.49), tip, 0.044, 0.13)
			_flecks(GLINT, stroke, 7, 0.38, 1.39, 0.79, Vector2(0.19, 0.53))
		7: # Stream down the actual line from victim to caster.
			for i in (1 if _small else 3):
				var ray := _ray(i)
				_mark(SIPHON, Color("bd2020") if i != 1 else Color("ff623a"), Vector3.UP * 1.04,
						ray * 0.89 + Vector3.UP * (1.0 - 0.66 * i), Vector3.ZERO,
						Vector2.ONE * 0.108, i * 0.09, 0.76)
			_flecks(MIST, Color("971a13a0"), 4, 0.76, 0.0, 0.29, Vector2.ONE * 0.77)
		8, 28, 29, 52: # Draining breath, weariness, blight, leaden limbs.
			var tint: Color = {8: Color("fad587"), 28: Color("af8656"), 29: Color("95739f"), 52: STEEL}[id]
			var rise := 1.06 if id == 8 else -1.12
			var base := 0.69 if id == 8 else 1.2
			_flecks(MIST, Color(tint.darkened(0.28), 0.55), 5, base, rise, 0.26, Vector2(0.77, 1.02))
			if id == 52:
				_flecks(PLATE, Color("656476"), 5, base, rise, 0.35, Vector2(0.14, 0.31))
			elif id == 29:
				_flecks(LEAF, tint, 6, base, rise, 0.54, Vector2(0.15, 0.36))
			else:
				_flecks(GLINT, tint, 6, base, rise, 0.31, Vector2(0.12, 0.4))
		9, 41:
			if id == 41 and _small:
				_flecks(MIST, DUST, 7, 0.19, 0.21, 0.68, Vector2(1.3, 0.64))
				_flecks(GLINT, PALE, 6, 0.69, 0.23, 0.61, Vector2.ONE * 0.31)
				return
			for i in (2 if _small else 9):
				var ray := _ray(i)
				var lift := Vector3.UP * (1.67 + 0.64 * sin(i * 5.7) if id == 9 else 0.07)
				_sweep(PALE if id == 9 else Color("f5d698b2"), Vector3.UP * 0.24, ray + lift * 0.28,
						ray * (1.45 if id == 9 else 2.1) + lift, 0.055, i * 0.015)
			_flecks(GLINT if id == 9 else MIST, GOLD if id == 9 else DUST, 8, 0.04,
					1.67 if id == 9 else 0.28, 1.18, Vector2.ONE * (0.35 if id == 9 else 1.14))
		14, 17, 31:
			# Overhead conflict, a seething red mane or a low snapping lash.
			for i in (2 if _small or id == 14 else 4):
				var ray := _ray(i, 1.14)
				var crest := Vector3.UP * (1.66 if id == 14 else 0.31)
				var end := crest - ray * 0.6 if id == 14 else Vector3.UP * (1.67 + 0.38 * sin(i)) + ray * 0.49
				if id == 31:
					crest = Vector3.UP * 1.14
					end = ray * 0.98 + Vector3.UP * 0.69
				_sweep(INK_BLUE if id == 14 and i == 1 else RED, crest + ray * 0.43,
						crest + Vector3.UP * 0.62 + ray.cross(Vector3.UP) * 0.51, end, 0.088, i * 0.044)
			if id != 14:
				_flecks(MIST, Color("b4271699"), 6, 0.34 if id == 17 else 0.93, 0.61, 0.18, Vector2(0.85, 1.19))
			_flecks(GLINT, GOLD, 6, 1.31, 0.44, 0.41, Vector2.ONE * 0.31)
		20, 34:
			var up := id == 20
			var rise := 1.65 if up else -1.45
			var base := 0.07 if up else 1.48
			_flecks(PAPER, Color("fac35f") if up else Color("915947"), 5, base, rise, 0.38, Vector2(0.18, 0.44))
			_flecks(GLINT if up else MIST, GOLD if up else INK_BLUE, 6, base, rise, 0.42,
					Vector2.ONE * (0.31 if up else 0.58))
		21, 22:
			for sign_x in [-1.0, 1.0]:
				for i in (1 if _small else 3):
					if id == 21:
						var y := 0.17 + i * 0.55
						_sweep(STEEL, Vector3(0.0, y, 0.0), Vector3(sign_x * 0.7, y + 0.25, 0.61),
								Vector3(sign_x * (1.08 + i * 0.22), y + 0.1, 0.0), 0.074, i * 0.053)
					else:
						_sweep(STEEL, Vector3(0, 0.13, 0.51), Vector3(sign_x * 0.64, 0.07, -0.31),
								Vector3(sign_x * (0.22 + i * 0.21), 0.11 + i * 0.12, -1.44 + 0.26 * i),
								0.061, i * 0.052)
			if id == 22:
				_flecks(MIST, DUST, 4, 0.02, 0.0, 0.62, Vector2(1.15, 0.46))
		24:
			for i in (2 if _small else 7):
				var ray := _ray(i)
				var low := ray * 0.71
				var high := Vector3.UP * 2.13 + ray * 0.11
				_sweep(Color("c0edf2"), low if departing else high,
						ray.cross(Vector3.UP) * 0.72 + Vector3.UP * 0.92, high if departing else low, 0.103, i * 0.02)
			_flecks(GLINT, PALE, 7, 0.05 if departing else 1.7, 1.67 if departing else -1.5, 0.34, Vector2.ONE * 0.39)
		26, 32:
			var bound := id == 26
			for i in (2 if _small else 4):
				var a := _ray(i)
				var b := a.cross(Vector3.UP)
				var h := Vector3.UP * (0.11 + i * (0.32 if bound else 0.09))
				_sweep(Color("edb950") if bound else Color("8c7460"),
						h + a * 0.85, h + b * 1.29 + Vector3.UP * 0.51, h - a * 0.81, 0.096, i * 0.05)
			if bound:
				_flecks(PAPER, GOLD, 4, 1.04, -0.74, 0.29, Vector2(0.23, 0.5))
			else:
				_flecks(MIST, DUST, 5, 0.0, 0.0, 0.34, Vector2(1.09, 0.44))
		33:
			_flecks(PLATE, Color("adb1af"), 8, 0.64, -0.6, 0.86, Vector2(0.18, 0.35))
			_flecks(GLINT, GOLD, 9, 0.65, -0.32, 1.12, Vector2(0.21, 0.38))
			_sweep(PALE, Vector3(-0.44, 1.67, 0.34), Vector3(0.13, 0.71, 0.38), Vector3(0.86, 0.09, 0.25), 0.13)
		36:
			_flecks(MIST, DUST, 11, 0.04, 0.17, 0.91, Vector2(1.31, 0.83))
			_flecks(CHIP, Color("8f5732"), 11, 0.01, 0.04, 0.98, Vector2(0.15, 0.23))
		37:
			_flecks(MIST, Color("424c3ccc"), 8, 0.25, 0.51, 0.51, Vector2(1.52, 1.39))
			_flecks(LEAF, Color("899247"), 9, 0.14, 0.73, 0.72, Vector2(0.13, 0.34))
		40:
			_flecks(MIST, Color("95ceeb94"), 11, 0.01, 0.24, 1.06, Vector2(1.37, 0.8))
			_flecks(FROST, STEEL, 13, 0.09, 0.54, 0.65, Vector2(0.32, 1.02))
			_flecks(GLINT, Color("ddfffe"), 9, 0.16, 0.95, 0.82, Vector2.ONE * 0.4)


static var _ice: ArrayMesh


static func crystal() -> Node3D:
	# Direction is local -Z. Broken facets pick up alternating cold and warm light.
	if _ice == null:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		surface.set_material(material)
		for j in 4:
			var ray := Vector3.RIGHT.rotated(Vector3.FORWARD, j * 2.4)
			var root := ray * (0.0 if j == 0 else 0.21) + Vector3.BACK * (0.12 * j)
			var tip := root + Vector3.FORWARD * (1.1 if j == 0 else 0.41)
			var base := root + Vector3.BACK * 0.51 + ray * 0.13
			for i in 5:
				var radius := 0.22 if j == 0 else 0.08
				var a := root + ray.rotated(Vector3.FORWARD, TAU * i / 5.0) * radius
				var b := root + ray.rotated(Vector3.FORWARD, TAU * (i + 1) / 5.0) * radius
				for point: Vector3 in [tip, a, b, a, b, base]:
					var shade := Color("efffff") if point == tip else Color("a9d9ed")
					if point == base or (point == a and i % 2 == 0):
						shade = Color("42729e")
					surface.set_color(shade)
					surface.add_vertex(point)
		_ice = surface.commit()
	var shard := MeshInstance3D.new()
	shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shard.mesh = _ice
	return shard
