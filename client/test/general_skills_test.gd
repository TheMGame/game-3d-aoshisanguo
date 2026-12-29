extends SceneTree
## Godot --headless --path client --script res://test/general_skills_test.gd
const Skills := preload("res://scripts/rts/units/general_skills.gd")
const Troops := preload("res://scripts/rts/map/opening_troops.gd")
const TOTALS := [321, 648, 978, 1310, 1649, 1971, 2292, 2616, 2941]
const EXPECTED := {
	"张昭 L1": "医疗",
	"张昭 L3": "医疗、失蹄、破甲",
	"张昭 L4": "医疗、失蹄、破甲、烈斩、开天",
	"张昭 L5": "医疗、失蹄、破甲、烈斩、反目、开天",
	"诸葛亮 L5": "医疗、失蹄、破甲、烈斩、反目、神武、战歌",
	"郭嘉 L9": "医疗、失蹄、破甲、烈斩、反目、埋伏、激怒、陷阱、飓风、神行",
	"赵云 L5": "勇武、激励、分影、急行、化身、精骑",
	"关羽 L5": "天甲、缓行、避谷、动摇、困龙、神武",
	"司马懿 L6": "柔弱、兵偶、疲劳、气箭、毒雾、结界、神佑",
	"汉献帝 L8": "医疗、失蹄、破甲、烈斩、反目、埋伏、激怒、陷阱、战歌、神佑、永生、仙韵",
}
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1


func _initialize() -> void:
	var roster: Array = JSON.parse_string(FileAccess.get_file_as_string(Troops.POOL_PATH))
	var totals := [0, 0, 0, 0, 0, 0, 0, 0, 0]
	var seen := {}
	var cases := 0
	var missing := EXPECTED.duplicate()
	var dump := "--dump" in OS.get_cmdline_user_args()
	for row: Array in roster:
		var person := int(row[0])
		var model := "MODEL-%03d" % Troops.GENERAL_MODELS[int(row[2])]
		var previous: Array[int] = []
		for level in range(1, 10):
			var ids := Skills.unlocked(person, model, level)
			var names := PackedStringArray()
			for id in ids:
				var title := Skills.label(id)
				check(not title.is_empty() and ids.count(id) == 1, "Unknown or duplicate skill %d" % id)
				names.append(title)
				seen[id] = true
			check(ids.size() > previous.size() and ids.size() <= 14 and previous.all(ids.has),
					"%s L%d should add skills without dropping older ones" % [row[1], level])
			var context := "%s L%d" % [row[1], level]
			if EXPECTED.has(context):
				check("、".join(names) == EXPECTED[context], "%s got %s" % [context, names])
				missing.erase(context)
			if dump:
				print(JSON.stringify([person, level, ids, names]))
			previous = ids
			totals[level - 1] += ids.size()
			cases += 1
	check(missing.is_empty(), "Missing named cases %s" % [missing.keys()])
	check(cases == 2889 and totals == TOTALS and seen.size() == 49, "Full skirmish roster and level totals")
	check(Skills.unlocked(173, "MODEL-023", 0).is_empty() and Skills.unlocked(173, "MODEL-020", 5).is_empty(),
			"No unlocks for level zero or a soldier model")
	var first := Skills.unlocked(173, "MODEL-023", 4)
	first.clear()
	check(Skills.unlocked(173, "MODEL-023", 4).size() == 5, "Callers do not share mutable unlock lists")
	print("General skills: %d cases, %d skills, %d failures" % [cases, seen.size(), failures])
	quit(1 if failures else 0)
