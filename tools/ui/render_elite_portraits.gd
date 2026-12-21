extends SceneTree
## Run with the Forward+ renderer. From the repository root use
## godot --path client --script <absolute path to this script>

const OUTPUT := "res://ui/assets/opening/"
# Each shot sets the animation, time, yaw, pitch and camera center X/Y + height.
const SHOTS := {
	"axeman": [
		["idle", 0.0, -22, -2, Vector3(-0.021, 1.456, 0.556)],
		["idle_alt21", 0.0, -26, -4, Vector3(-0.125, 1.36, 1.066)],
	],
	"gold_spearman": [
		["idle", 0.0, 14, 0, Vector3(0.008, 1.446, 0.562)],
		["attack", 0.4, 23, -8, Vector3(0.108, 1.174, 1.12)],
	],
	"crossbowman": [
		["idle", 0.0, -15, 1, Vector3(-0.01, 1.442, 0.58)],
		["attack", 0.4, 40, -20, Vector3(0.146, 1.239, 1.0)],
	],
}

var view := SubViewport.new()
var camera := Camera3D.new()
var sky := ShaderMaterial.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Portrait generation requires a graphics device.")
		quit(1)
		return
	_stage()
	for kind: String in SHOTS:
		for i in 2:
			var model: Node3D
			if i:
				model = CharacterModel.new()
				view.add_child(model)
				if not model.setup("res://assets/characters/" + kind):
					quit(1)
					return
			else:
				model = load("res://assets/characters/%s/%s.glb" % [kind, kind]).instantiate()
				view.add_child(model)
			for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
				mesh.lod_bias = 99.0
				var surface := mesh.get_active_material(0) as StandardMaterial3D
				if surface:
					var mat := surface.duplicate() as StandardMaterial3D
					mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
					mat.roughness = 0.80
					mesh.set_surface_override_material(0, mat)
			var path := OUTPUT + kind + ("_card.png" if i else ".png")
			var pixels := Vector2i(144, 144) if i else Vector2i(210, 330)
			if not await _render(model, SHOTS[kind][i], path, pixels):
				quit(1)
				return
			model.free()
	quit()


func _render(model: Node3D, shot: Array, path: String, pixels: Vector2i) -> bool:
	view.size = pixels * 4
	sky.set_shader_parameter("day", pixels.x == pixels.y)
	model.rotation_degrees.y = shot[2]
	if model is CharacterModel:
		model.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		model.play(shot[0])
		model.anim.play(shot[0], 0.0)
		model.anim.advance(0.2)
		model.anim.seek(shot[1], true)
	var framing: Vector3 = shot[4]
	camera.rotation_degrees.x = shot[3]
	camera.position = Vector3(framing.x, framing.y, 0.0) + camera.basis.z * 3
	camera.size = framing.z
	for frame in 3:
		await RenderingServer.frame_post_draw
	var shot_image := view.get_texture().get_image()
	shot_image.convert(Image.FORMAT_RGB8)
	shot_image.resize(pixels.x, pixels.y, Image.INTERPOLATE_LANCZOS)
	if shot_image.save_png(path) != OK:
		push_error("Could not save the rendered portrait " + path)
		return false
	print(path, " ", pixels)
	return true


func _light(direction: Vector3, tint: Color, strength: float, shadows := false) -> void:
	var light := DirectionalLight3D.new()
	view.add_child(light)
	light.look_at(-direction)
	light.light_color = tint
	light.light_energy = strength
	light.shadow_enabled = shadows
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 5
	light.shadow_bias = 0.02
	light.shadow_normal_bias = 0.45
	light.shadow_blur = 2


func _stage() -> void:
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 8.0
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#e5efff")
	env.ambient_light_energy = 0.34
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.13
	env.adjustment_saturation = 1.12
	env.ssao_enabled = true
	env.ssao_radius = 0.05
	env.ssao_intensity = 1.15
	camera.environment = env
	_light(Vector3(-0.65, 0.72, 1.25), Color("#ffebcb"), 1.32, true)
	_light(Vector3(1.0, 0.16, 0.68), Color("#abc7ea"), 0.43)
	_light(Vector3(0.65, 1, -1.7), Color("#ffbe63"), 4.0, true)

	# Warm evening portraits and blue daytime roster cards, sized for the two
	# original HUD slots. Both backdrops are generated in screen coordinates.
	var backdrop := MeshInstance3D.new()
	var plane := QuadMesh.new()
	plane.size = Vector2(2, 2)
	sky.shader = Shader.new()
	sky.shader.code = """
	shader_type spatial;
	render_mode unshaded, fog_disabled;
	uniform bool day;
	float random2(vec2 p) {
		vec3 q = fract(p.xyx * .1031);
		q += dot(q, q.yzx + 33.33);
		return fract((q.x + q.y) * q.z);
	}
	float noise(vec2 p) {
		vec2 b = floor(p);
		vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
		return mix(mix(random2(b), random2(b+vec2(1,0)), f.x),
				   mix(random2(b+vec2(0,1)), random2(b+vec2(1,1)), f.x), f.y);
	}
	void fragment() {
		vec2 uv = SCREEN_UV;
		vec2 p = uv * vec2(3.1, 14.0);
		float mist = noise(p) * .56 + noise(p*2.23) * .29 + noise(p*5.11) * .15;
		vec3 dusk = mix(vec3(.14,.004,.002), vec3(.96,.29,.063), uv.y + mist*.15);
		vec3 blue = mix(vec3(.023,.064,.23), vec3(.59,.84,.98), uv.y);
		vec3 tint = day ? blue : dusk;
		vec2 edge = uv - vec2(.5, .43);
		ALBEDO = (tint + vec3(.30 * smoothstep(.50,.89,mist))) * (1.07 - .88 * dot(edge,edge));
	}
	"""
	plane.material = sky
	backdrop.mesh = plane
	backdrop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(backdrop)
	backdrop.position.z = -5.0
