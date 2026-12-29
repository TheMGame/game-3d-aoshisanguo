extends Node3D
## Simulation-clock-driven geometry. Static meshes are shared by projectiles
## and secondary rocks. Facing, travel, trap visibility and impacts live in
## spell_fields.gd.
const Atmosphere := preload("res://scripts/rts/combat/spell_atmosphere.gd")
const CORNERS := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]
const PIT := """
void fragment() {
	vec2 p = UV*2.-1.;
	float grit = noise2(p*22.);
	float r = length(p)+.12*(rolling(p*7.)-.5);
	float bark = noise2(vec2(p.x*53.,p.y*2.));
	float gap = smoothstep(.18,.22,abs(fract(p.x*3.8)-.5));
	float boards = step(.09,abs(p.y+sin(p.x*5.)*.06))*gap;
	vec3 wood = mix(vec3(.054,.022,.009),vec3(.27,.13,.036),bark);
	vec3 soil = mix(vec3(.06,.028,.012),vec3(.21,.125,.055),grit);
	vec3 cover = mix(vec3(.013,.008,.004),wood,boards*.65);
	ALBEDO = mix(cover,soil,smoothstep(.62,.75,r));
	ALPHA = 1.-smoothstep(.74,.98,r);
}
"""
const METAL := """
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""
const BOULDER := """
varying vec3 stone;
void vertex() {
	vec3 p = VERTEX;
	float variation = noise2((p.xy+p.z)*6.);
	stone = p*(.81+.5*variation)*vec3(1.07,1.,.96);
	VERTEX = stone;
}
void fragment() {
	vec3 facet = normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	float light = .19+.77*max(0.,dot(facet,normalize(vec3(-.53,.79,.32))));
	vec2 p = stone.xy + vec2(.56,.31)*stone.z;
	float grain = noise2(p*39.);
	float strata = rolling(p*vec2(5.,12.)+grain*.58);
	vec3 rock = mix(vec3(.063,.034,.025),vec3(.32,.236,.158),strata);
	ALBEDO = rock*(.48+.51*grain+.68*strata)*light;
}
"""
const SWEEP := """
uniform int kind;
void fragment() {
	float across = UV.x;
	float along = UV.y;
	if (kind == 19) {
		float edge = sin(along*3.14159);
		float nick = noise2(vec2(across*6.+tick*.31,along*27.));
		float heat = 1.-smoothstep(.012,.081,abs(across-.136));
		float streak = pow(max(0.,sin(34.*across+along*5.+nick)),5.);
		vec3 amber = mix(vec3(.65,.086,.007),vec3(1.,.66,.163),1.-smoothstep(.15,.32,across));
		ALBEDO = mix(amber,vec3(1.,.97,.71),heat);
		ALPHA = smoothstep(0.,.13,across)*smoothstep(0.,.37,edge)
				*(1.-smoothstep(.145,.83,across+.32*nick))
				*min(1.,.42+heat+.42*streak+.35*nick);
	} else {
		float s = across*2.-1.;
		float cloud = rolling(vec2(s*2.8, along*6.-tick*.084));
		if (kind == 18) {
			float air = abs(s+.16*along*sin(along*12.-tick*.31)+.66*along*(cloud-.5));
			float core = 1.-smoothstep(.02,.21,air);
			ALBEDO = mix(vec3(.18,.48,.45),vec3(.95,.94,.63),core);
			ALPHA = (1.-smoothstep(.0,.76,air))*(1.-along)*smoothstep(.0,.21,along)*(.24+cloud+.6*core);
		} else {
			ALBEDO = mix(vec3(.06,.037,.017),vec3(.5,.38,.23),cloud);
			ALPHA = smoothstep(.31,.78,cloud)*(1.-smoothstep(.05,.92,abs(s)))*
					(1.-smoothstep(.0,.96,along))*.76;
		}
	}
}
"""
const SHADE := """
void fragment() {
	ALBEDO = vec3(.025,.015,.008);
	ALPHA = (1.-smoothstep(.0,.92,length(UV*2.-1.)))*.68;
}
"""
static var _meshes := {}
var _air: Atmosphere
var _item: MeshInstance3D
var _trail: ShaderMaterial
var _shadow: MeshInstance3D


func _part(mesh: Mesh, code: String) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = Atmosphere._shader(code)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part


static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	st.set_color(tint.srgb_to_linear())
	for corner in [a, b, c]:
		st.add_vertex(corner)


static func _teeth() -> ArrayMesh:
	# Sharpened timber pegs with two-tone iron heads spring from the pit.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in 9:
		var a := n * 2.4
		var out := Vector3(sin(a), 0., cos(a))
		var tangent := out.cross(Vector3.UP)
		var p := out * (.41 * sqrt(float(n)/8.))
		var root := p - Vector3.UP * .37
		var blade := p + Vector3.UP * (.17 + .061 * sin(n*4.))
		var tip := blade + Vector3.UP * .28 - out * .081
		for i in 4:
			var side := tangent.rotated(Vector3.UP,i*PI*.5)*.085
			var next := side.rotated(Vector3.UP, PI*.5)
			var shaft := Color("955c33") if i%2 else Color("53311d")
			_triangle(st, root+side, root+next, blade+next, shaft)
			_triangle(st, root+side, blade+next, blade+side, shaft)
			_triangle(st, blade+side, blade+next, tip, Color("ddcfa3") if i%2 else Color("837865"))
	return st.commit()


static func _arrow() -> ArrayMesh:
	# The barb points along local +Z, following the trajectory's yaw.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var edge := Vector3.UP.rotated(Vector3.BACK,i*PI*.5)
		var next := edge.rotated(Vector3.BACK,PI*.5)
		var front := edge*.028 + Vector3.BACK*.28
		var back := edge*.028 + Vector3.FORWARD*.83
		var broad := edge*(.192 if i%2==0 else .068)
		var ridge := next*(.068 if i%2==0 else .192)
		_triangle(st, Vector3.BACK*.82, broad, ridge, Color("fff4b7") if i%2 else Color("98caba"))
		_triangle(st, Vector3.BACK*.14, broad, ridge, Color("756038"))
		_triangle(st, front, back, next*.028 + Vector3.FORWARD*.83, Color("efd58f"))
		_triangle(st, front, next*.028 + Vector3.FORWARD*.83, next*.028 + Vector3.BACK*.28, Color("895723"))
		_triangle(st, back, edge*.128+Vector3.FORWARD*.89, edge*.028+Vector3.FORWARD*.47, Color("d8cca1"))
	return st.commit()


static func _sweep(id: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for plane in (2 if id == 18 else 1):
		for i in 20:
			for uv: Vector2 in CORNERS:
				var t := (float(i)+uv.y)/20.
				var arc := sin(PI*t)
				var p: Vector3
				if id == 19:
					var length := (.17+arc)*uv.x
					p = Vector3(.67*(t-.5),t*2.32-.095,1.57*arc-.91-length)
				elif id == 18:
					p = Vector3(0.,(uv.x-.5)*(.57+.43*t),.49-2.7*t).rotated(Vector3.BACK,plane*PI*.5)
				else:
					p = Vector3((uv.x-.5)*(1.58+.46*t)+.74*t,2.86*t,-.57*t)
				st.set_uv(Vector2(uv.x,t))
				st.add_vertex(p)
	st.index()
	return st.commit()


func build(id: int, radius: float, wall: Array[Vector3]) -> void:
	if id in [5, 23, 25, 27, 30]:
		_air = Atmosphere.new()
		add_child(_air)
		_air.build(id, radius, wall)
		return
	if not _meshes.has(id):
		match id:
			6:
				var dirt := PlaneMesh.new()
				dirt.size = Vector2.ONE * 1.54
				_meshes[id] = [dirt, _teeth()]
			18: _meshes[id] = [_sweep(id), _arrow()]
			19: _meshes[id] = [_sweep(id)]
			42:
				var rock := SphereMesh.new()
				rock.radius = .61
				rock.height = 1.14
				rock.radial_segments = 8
				rock.rings = 4
				_meshes[id] = [_sweep(id), rock, PlaneMesh.new()]
	var meshes: Array = _meshes[id]
	if id == 6:
		_part(meshes[0], PIT).position.y = -.035
		_item = _part(meshes[1], METAL)
		return
	var stream := _part(meshes[0], SWEEP)
	_trail = stream.material_override
	_trail.set_shader_parameter("kind", id)
	match id:
		18: _item = _part(meshes[1], METAL)
		19: _item = stream
		42:
			_item = _part(meshes[1], BOULDER)
			_shadow = _part(meshes[2], SHADE)


func animate(id: int, age: int, delay: int) -> void:
	if _air != null:
		_air.animate(id, age)
		return
	if _trail != null:
		_trail.set_shader_parameter("tick", float(age))
	match id:
		6:
			var lift := smoothstep(11., 17., float(delay))
			_item.position.y = -.35 + .56*lift
		18: _item.rotation.z = age*.16
		19:
			_item.rotation.z = .54*sin((age-4)*PI/5.)
			_item.scale.y = .85+.15*cos((age-4)*TAU/5.)
		42:
			_item.rotation = Vector3(age*.16,age*.13,age*.21)
			var region := get_parent() as RtsRegion
			if region != null:
				var ground := region.ground_position(Vector3(position.x,0.,position.z))
				var height := position.y-ground.y
				_shadow.position.y = .047-height
				_shadow.scale = Vector3.ONE * clampf(1.1-height*.065, .27, 1.1)
