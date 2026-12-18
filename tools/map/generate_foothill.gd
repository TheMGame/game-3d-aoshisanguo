extends SceneTree
## Generate the editable base terrain once before hand painting.
## godot --headless --path client --script <absolute path to this file>

const DATA_DIR := "res://scenes/maps/foothill/terrain"
const REGION_SIZE := 256
const TEXTURE_SIZE := 256


func _initialize() -> void:
	call_deferred("_generate")


func _generate() -> void:
	var directory := ProjectSettings.globalize_path(DATA_DIR)
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		quit(1)
		return

	var terrain := Terrain3D.new()
	terrain.region_size = Terrain3D.SIZE_256
	terrain.free_editor_textures = false
	root.add_child(terrain)
	var normal_map := Image.create_empty(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	normal_map.fill(Color(0.5, 0.5, 1.0, 0.87))
	normal_map.generate_mipmaps()
	var normal := _save_texture(normal_map, "ground_normal")
	var grass := _texture("草地", "grass", Color("#596b3a"), Color("#839454"), 36, normal)
	var dirt := _texture("泥路", "dirt", Color("#8a6a49"), Color("#b3976d"), 72, normal)
	var earth := _texture("夯土地面", "packed_earth", Color("#9b896e"), Color("#b8a083"), 113, normal)
	if normal == null or grass == null or dirt == null or earth == null:
		quit(1)
		return
	var assets := Terrain3DAssets.new()
	assets.set_texture_asset(0, grass)
	assets.set_texture_asset(1, dirt)
	assets.set_texture_asset(2, earth)

	var material := Terrain3DMaterial.new()
	material.world_background = Terrain3DMaterial.NONE
	material.auto_shader_enabled = false
	terrain.material = material
	terrain.assets = assets

	if not _bake_region(terrain, DATA_DIR, 0):
		quit(1)
		return
	for index in range(1, 3):
		var region_name := "battlefield" if index == 1 else "enemy_city"
		var map_dir := DATA_DIR.get_base_dir().get_base_dir().path_join(region_name).path_join("terrain")
		var extra := Terrain3D.new()
		extra.region_size = Terrain3D.SIZE_256
		extra.free_editor_textures = false
		root.add_child(extra)
		var saved := _bake_region(extra, map_dir, index)
		extra.free()
		if not saved:
			quit(1)
			return
	var error := ResourceSaver.save(assets, DATA_DIR.path_join("surfaces.res"), ResourceSaver.FLAG_COMPRESS)
	if error == OK:
		error = ResourceSaver.save(material, DATA_DIR.path_join("material.tres"))
	quit(int(error != OK))


func _bake_region(terrain: Terrain3D, path: String, variant: int) -> bool:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path)) != OK:
		return false
	var heights := Image.create_empty(REGION_SIZE, REGION_SIZE, false, Image.FORMAT_RF)
	var controls := PackedByteArray()
	controls.resize(REGION_SIZE * REGION_SIZE * 4)
	var noise := FastNoiseLite.new()
	noise.seed = 131 + variant * 64
	noise.frequency = 0.031
	for z in REGION_SIZE:
		for x in REGION_SIZE:
			var position := Vector2(x, z)
			var height := _height_at(position, noise)
			heights.set_pixel(x, z, Color(height, 0, 0))
			var surface := _texture_at(position, noise, variant)
			controls.encode_u32(4 * (z * REGION_SIZE + x), Terrain3DUtil.enc_base(surface))

	var control_image := Image.create_from_data(REGION_SIZE, REGION_SIZE, false, Image.FORMAT_RF, controls)
	terrain.data.import_images([heights, control_image, null], Vector3.ZERO)
	if not terrain.data.has_region(Vector2i.ZERO):
		push_error("Terrain region import failed")
		return false
	terrain.data.save_directory(path)
	return true


func _height_at(position: Vector2, noise: FastNoiseLite) -> float:
	var along_x := smoothstep(23.0, 93.0, absf(position.x - 129.0))
	var along_z := smoothstep(26.0, 94.0, absf(position.y - 124.0))
	var outer := maxf(along_x, along_z)
	var hills := 7.0 + 12.0 * noise.get_noise_2dv(position)
	var valley := 0.35 * noise.get_noise_2dv(position * 0.5)
	return lerpf(valley, hills, outer)


func _texture_at(position: Vector2, noise: FastNoiseLite, variant: int) -> int:
	var edge := noise.get_noise_2dv(position * 2.1) * 2.2
	var courtyard_center := Vector2(134, 120) if variant == 0 else Vector2(135, 124)
	var courtyard := (position - courtyard_center).abs()
	if variant != 1 and courtyard.x + edge < 15.0 and courtyard.y + edge < 18.0:
		return 2
	if variant == 1 and position.distance_to(Vector2(127, 119)) + edge < 7.0:
		return 1
	var road_z := 130.0 + 5.5 * sin((position.x - 134.0) * 0.045)
	if absf(position.y - road_z) + edge < 3.7:
		return 1
	return 0


func _texture(label: String, filename: String, dark: Color, light: Color,
		noise_seed: int, normal: ImageTexture) -> Terrain3DTextureAsset:
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = 0.12
	var ramp := Gradient.new()
	ramp.set_color(0, dark)
	ramp.set_color(1, light)
	var image := noise.get_seamless_image(TEXTURE_SIZE, TEXTURE_SIZE)
	image.convert(Image.FORMAT_RGBA8)
	for y in TEXTURE_SIZE:
		for x in TEXTURE_SIZE:
			var height := image.get_pixel(x, y).r
			var color := ramp.sample(height)
			color.a = height
			image.set_pixel(x, y, color)
	image.generate_mipmaps()
	var albedo := _save_texture(image, filename)
	if albedo == null:
		return null
	var asset := Terrain3DTextureAsset.new()
	asset.name = label
	asset.albedo_texture = albedo
	asset.normal_texture = normal
	asset.uv_scale = 0.23
	return asset


func _save_texture(image: Image, filename: String) -> ImageTexture:
	var texture := ImageTexture.create_from_image(image)
	var path := DATA_DIR.path_join(filename + ".res")
	if ResourceSaver.save(texture, path, ResourceSaver.FLAG_COMPRESS) != OK:
		push_error("Could not save terrain texture: " + path)
		return null
	texture.take_over_path(path)
	return texture
