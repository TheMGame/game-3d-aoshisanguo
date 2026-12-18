extends SceneTree
## Creates missing editable Terrain3D resources for the original Lanxi maps.

const Landscape := preload("res://scripts/rts/map/skirmish_landscape.gd")
const DIRECTORY := "res://scenes/maps/lanxi"
const SURFACES := DIRECTORY + "/surfaces.tres"


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	var definitions: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/lanxi.json"))
	var assets := Landscape.create_assets()
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK:
		quit(1)
		return
	if not ResourceLoader.exists(SURFACES) and ResourceSaver.save(assets, SURFACES) != OK:
		quit(1)
		return
	for index in definitions.size():
		var directory := DIRECTORY.path_join("region_%d" % index)
		if ResourceLoader.exists(directory.path_join("terrain3d_00_00.res")):
			continue
		if DirAccess.make_dir_recursive_absolute(directory) != OK:
			quit(1)
			return
		var terrain := Terrain3D.new()
		terrain.region_size = Terrain3D.SIZE_128
		terrain.free_editor_textures = false
		root.add_child(terrain)
		var landscape := Landscape.new(definitions[index])
		landscape.prepare(terrain)
		terrain.data.save_directory(directory)
		terrain.free()
	quit()
