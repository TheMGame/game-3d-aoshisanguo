extends RefCounted
## A person keeps the same portrait across hiring, promotion and revival.
## STORYMAN +0x100 groups, renumbered locally. Several people share each
## of the less common portraits, sometimes even across different classes.
const INDEX := "res://data/mvp/officer_portraits.json"
const ART := "res://ui/assets/officers/p%03d.png"
static var _groups: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
static var _textures := {}


static func index(person_id: int) -> int:
	return int(_groups.get(str(person_id), -1))


static func texture(person_id: int, model: String) -> Texture2D:
	var group := index(person_id)
	if group >= 0:
		if not _textures.has(group):
			var path := ART % group
			_textures[group] = load(path) if ResourceLoader.exists(path, "Texture2D") else null
		if _textures[group] != null:
			return _textures[group]
	# Unnamed generals and installations missing a painting use class art.
	var fallback := "res://ui/assets/inn/%s.png" % model
	if not _textures.has(model):
		_textures[model] = load(fallback) if ResourceLoader.exists(fallback, "Texture2D") else null
	return _textures[model]


static func for_unit(unit: RtsUnit) -> Texture2D:
	return texture(unit.get_meta("person_id", -1), unit.data.model) if unit.kind == "general" else null
