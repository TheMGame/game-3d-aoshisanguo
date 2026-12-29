extends RefCounted
## Missions refer to source slots. Runtime maps always start with home, then the exterior.
const DATA := "res://data/skirmish/"
const SimMath := preload("res://scripts/sim/sim_math.gd")
const COLORS := ["#b72127", "#f4da17", "#38924e", "#347bcb", "#996ace", "#42b7b3", "#e27b37", "#e0d8c2"]
# MODEL-145 +0xB4. The combined M/J footprint also includes walkable stalls
# and roads. Only cells with byte 0x81 block ground movement (0x482BA9).
const VILLAGE_SOLID := [
	"..............", "..............", "..............", "....MMMMMMMM..",
	"...MMMMMMMMMM.", ".MMMMMM..MMMM.", ".MMMMMMMM.MMM.", "..MMMMMMM.....",
	"....MMMMM.....", "..............",
]
# +0x4BC, relative to point 0. Of points 1 and 3..9 only these are
# walkable. Prefer the right entrance next to point 1. Point 2 is the exit.
const VILLAGE_CONTACTS := [Vector2i(2, 1), Vector2i(1, 0), Vector2i.ZERO]


static func _read(stem: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(DATA + stem + ".json"))


static func missions() -> Array:
	return _read("missions")


static func supports_terrain_3d(index: int) -> bool:
	return index in [0, 2]


# 465DE0 draws from the full field, rejecting duplicates. 6283DE keeps
# the requested prefix. This stream stays separate from the city fixture.
static func city_slots(settings: Dictionary, capacity: int) -> Array:
	if not settings.get("cities") is int or settings.cities < 2 or settings.cities > capacity:
		return []
	if settings.has("city_seed") and (not settings.city_seed is int or settings.city_seed < 0 or settings.city_seed > SimMath.U32_MASK):
		return []
	var order := []
	if settings.has("city_slots"):
		if not settings.city_slots is Array or settings.city_slots.size() != settings.cities:
			return []
		for slot in settings.city_slots:
			if not slot is int or slot < 0 or slot >= capacity or slot in order:
				return []
			order.append(slot)
	elif settings.has("city_seed"):
		var state: int = settings.city_seed
		while order.size() < capacity:
			var draw := SimMath.rng_step(state)
			state = draw.seed_state
			var slot: int = draw.value % capacity
			if slot not in order:
				order.append(slot)
		order.resize(settings.cities)
	else:
		# Direct scripts and older saves have home at slot 1.
		order = range(settings.cities)
		order[0] = 1
		order[1] = 0
	return order


static func configure(config: Dictionary, settings: Dictionary) -> Array:
	var mission: Dictionary = missions()[settings.map]
	var relief := supports_terrain_3d(settings.map) and bool(settings.get("terrain_3d", false))
	var models: Dictionary = _read("models")
	var order := city_slots(settings, mission.cities.size())
	if order.is_empty():
		push_warning("Invalid city selection, using the legacy opening.")
		settings = settings.duplicate()
		settings.erase("city_slots")
		settings.erase("city_seed")
		settings.cities = clampi(settings.cities if settings.get("cities") is int else 2, 2, mission.cities.size())
		order = city_slots(settings, mission.cities.size())
	var slots := {}
	for i in order.size():
		slots[order[i]] = 0 if i == 0 else i + 1
	config.scenario_name = mission.title
	config.skirmish = settings.duplicate()
	if settings.has("city_seed") or settings.has("city_slots"):
		config.skirmish.city_slots = order
	config.maps = []
	config.cities = []
	config.setup = []
	var defaults: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/mvp/mission.json"))
	config.capture_seconds = defaults.capture_seconds
	config.opponent_scout_seconds = defaults.opponent_scout_seconds
	config.commander_stats = defaults.units.commander
	for kind in config.units:
		config.units[kind].merge(defaults.units[kind])
	# 5E65D2 / 5E8352. The original MVP uses a fixed spear attack and
	# omits the regulars' protection. Keep those defaults out of skirmishes.
	config.units.spearman.merge({"damage": 22.5, "min_damage": 20, "max_damage": 25}, true)
	var protection := {"spearman": 8, "swordsman": 5, "archer": 4}
	for kind in protection:
		config.units[kind].shield = protection[kind]
		config.units[kind].armour = protection[kind]
	var village: Dictionary = config.profiles["MODEL-145"]
	config.buildings.village = {"label": "村庄", "model_id": "MODEL-145", "asset": "village",
			"class_index": village.class_index, "sight": 12,
			"scene": "res://assets/buildings/village/variants/village_multi03.glb", "yaw_degrees": 0,
			"footprint": [village.geometry.width, village.geometry.height], "rows": VILLAGE_SOLID,
			"contacts": VILLAGE_CONTACTS, "exit": Vector2i(4, 4),
			"cost": {}, "hp": village.hp, "seconds": 1}
	var layouts := []
	for index in range(settings.cities + 1):
		var field := index == 1
		var site: Dictionary = {} if field else mission.cities[slots.find_key(index)]
		var layout := _region(mission.field if field else site.scene, models, slots, settings.statues)
		layout.merge(site)
		if relief:
			layout.terrain_3d = true
		layouts.append(layout)
		var center: Array = [64, 64] if field else site.office.duplicate()
		if index == 0:
			center = [site.office[0] - 10, site.office[1] + 7.5]
		config.maps.append({"label": "城外战场" if field else site.label, "center": center,
				"camera_size": 14.0 if index == 0 else 25.0, "yaw": 0.0, "pitch": 30.0,
				"terrain_directory": ""})
		if field:
			for at: Array in layout.villages:
				config.setup.append({"kind": "village", "map": index, "side": -1, "at": at})
			continue
		var side := 0 if index == 0 else (index - 1 if index <= settings.ai + 1 else -1)
		for kind in ["office", "arch"]:
			var cell: Array = site[kind]
			config.setup.append({"kind": kind, "map": index, "side": side, "at": [cell[0] + 0.5, cell[1] + 0.5]})
	return layouts


static func _region(stem: String, models: Dictionary, slots: Dictionary, statues: bool) -> Dictionary:
	var layout: Dictionary = _read(stem)
	var records := []
	layout.cities = []
	layout.villages = []
	for row: Array in layout.objects:
		var id := int(row[1])
		if id == 145:
			# One live structure owns each village's mesh, picking, colors and tax state.
			layout.villages.append([row[2], row[3]])
			continue
		if not statues and id in [141, 142, 143, 144]:
			continue
		if id == 48:
			var slot := int(row[7])
			if not slots.has(slot):
				continue
			layout.cities.append([row[4], row[5], slots[slot]])
		var code := "MODEL-%03d" % id
		records.append({"source_index": row[0], "model_id": code, "class_index": models[code].class_index,
				"at": [row[2], row[3]], "origin": [row[4], row[5]], "capacity": row[6]})
	layout.erase("objects")
	layout.source_objects = {"objects": records, "models": models, "map_id": stem,
			"mine_capacity": {"by_random_mod_3": [8000, 9000, 10000]}}
	return layout
