extends RefCounted
## Generated skirmish initialization. Call after the worker phase.

const MISSING := Vector2i(-1, -1)
const OFFICE_JOINT := Vector2i(-9, 6)
const POOL_PATH := "res://data/mvp/opening_persons.json"
const GENERAL_MODELS := [184, 24, 25, 23]
const GENERAL_DEFENSE := [8, 10, 7, 9] # 5E68B0, same class order as GENERAL_MODELS.
const GENERAL_ATTACK := [Vector2i(35, 44), Vector2i(29, 37), Vector2i(27, 36), Vector2i(31, 40)]
const SOLDIERS := [
	["spearman", "枪兵", 22, 7],
	["swordsman", "刀兵", 20, 5],
	["archer", "弓兵", 21, 6],
]
const SOLDIER_SEQUENCE := [0, 2, 1, 2, 2, 2]


## Columns 4–7 store intelligence, strength, leadership and initial loyalty
## from STORYMAN.TBL +272/+274/+276/+266. Skirmishes start everyone at level 1.
static func general_definitions(pool: Array, config: Dictionary, color: Color) -> Dictionary:
	var people := {}
	for row: Array in pool:
		var model := "MODEL-%03d" % GENERAL_MODELS[int(row[2])]
		var profile: Dictionary = config.profiles[model]
		var defense: int = GENERAL_DEFENSE[int(row[2])]
		var stats := {"model_id": model, "label": str(row[1]).strip_edges(), "multi03_occlusion": true, "team_color": color,
				"shield": defense, "armour": defense,
				"model": profile.character_asset, "hp": profile.hp, "display_scale": profile.display_scale,
				"level": 1, "experience": 0, "intelligence": int(row[4]), "strength": int(row[5]),
				"leadership": int(row[6]), "loyalty": int(row[7])}
		stats.merge(config.get("commander_stats", {}))
		if config.has("commander_stats"):
			var attack: Vector2i = GENERAL_ATTACK[int(row[2])]
			stats.min_damage = attack.x
			stats.max_damage = attack.y
			stats.damage = floori((attack.x + attack.y) * 0.5)
		people[int(row[0])] = stats
	return people


## Each faction provides side, map, office, computer. Supply its designated city's
## first office anchor. An optional office_joint gives joint 8 relative to joint 0.
## search(map, center, mask) uses the original perimeter scan. create(entry) must
## update occupancy before returning. next_draw() supplies the shared CRT draw.
## The draw uses only the first four columns [person ID, name, class, exclusion group].
static func populate(factions: Array, search: Callable, create: Callable, next_draw: Callable,
		persons: Variant = null) -> Array[Dictionary]:
	var pool: Array = persons if persons != null else JSON.parse_string(FileAccess.get_file_as_string(POOL_PATH))
	var trace: Array[Dictionary] = []
	var used_groups := {}
	for faction: Dictionary in factions:
		var event := _at_office(faction, "general", 0, search)
		if event.status == "found":
			_pick(event, 3, pool, used_groups, next_draw)
			if event.status == "selected":
				event.status = "requested"
				create.call(event)
		trace.append(event)
	for faction: Dictionary in factions:
		var count := 6 if bool(faction.computer) else 3
		for attempt in count:
			var code: int = SOLDIER_SEQUENCE[attempt]
			var soldier: Array = SOLDIERS[code]
			var event := _at_office(faction, "soldier", attempt, search)
			event.merge({"subcode": code, "unit_kind": soldier[0], "label": soldier[1],
					"model_id": soldier[2], "person_id": soldier[3]})
			if event.status == "found":
				event.status = "requested"
				create.call(event)
			trace.append(event)
			if event.status == "missing_office":
				break
	# The engine also registers 22 neutral persons without map positions.
	for attempt in 22:
		var event := {"kind": "general", "cell": MISSING, "map": -1, "side": -1,
				"attempt": attempt, "unit_kind": "general"}
		_pick(event, int(next_draw.call()) % 4, pool, used_groups, next_draw)
		if event.status == "selected":
			event.status = "unplaced"
		trace.append(event)
	return trace


static func _at_office(faction: Dictionary, kind: String, attempt: int, search: Callable) -> Dictionary:
	var event := {"kind": kind, "side": int(faction.side), "map": int(faction.map),
			"attempt": attempt, "cell": MISSING, "status": "missing_office"}
	var office: Vector2i = faction.office
	if office != MISSING:
		var center: Vector2i = office + Vector2i(faction.get("office_joint", OFFICE_JOINT))
		event.center = center
		event.cell = search.call(event.map, center, 4)
		event.status = "found" if event.cell != MISSING else "no_cell"
	return event


static func _pick(event: Dictionary, person_class: int, pool: Array, used: Dictionary,
		next_draw: Callable) -> void:
	event.person_class = person_class
	var candidates: Array = []
	if not used.has(-1):
		for row: Array in pool:
			if int(row[2]) == person_class and not used.has(int(row[3])):
				candidates.append(row)
	if candidates.is_empty():
		used[-1] = true
		event.status = "no_candidate"
		return
	var row: Array = candidates[int(next_draw.call()) % candidates.size()]
	used[int(row[3])] = true
	event.merge({"unit_kind": "general", "label": str(row[1]), "person_id": int(row[0]),
			"subcode": int(row[0]), "model_id": GENERAL_MODELS[person_class], "level": 1})
	event.status = "selected"
