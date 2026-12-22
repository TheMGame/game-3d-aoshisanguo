extends RefCounted
## Verified decision rules. See docs/rts-reference/skirmish-ai.md for scope.

const SLOTS := ["worker", "house", "warehouse", "farm", "workshop", "barracks",
	"market", "stable", "arsenal", "academy", "temple", "inn", "shipyard", "elite_barracks"]
const LABOR := {"wood": 3, "iron": 2, "grain": 3, "meat": 2, "food": 3}
const PERIOD := 26 * 12
const MAX_PRIORITY := 0x7f000000


static func opening_stock(amount: int, difficulty: int) -> int:
	return mini(65535, amount + [1000, 2000, 5000][difficulty])


static func delivery(amount: int, key: String, difficulty: int) -> int:
	var gain: int = [amount + (amount >> 1), amount * 2, amount * 3][difficulty]
	return gain + ((amount >> 2) if key == "iron" else 0)


static func wealth(gold: int, stores: Array) -> int:
	var score := 5 if gold < 200 else (10 if gold < 1000 else (20 if gold < 2000 else (30 if gold < 3000 else 39)))
	for amount: int in stores:
		score += 2 + 2 * mini(4, amount / 100)
	return score / 20


static func training_due(points: int, difficulty: int) -> bool:
	return points > [8000, 4000, 1000][difficulty]


static func add_request(requests: Dictionary, kind: String, amount: int) -> void:
	requests[kind] = mini(MAX_PRIORITY, requests.get(kind, 0) + amount)


static func choose(requests: Dictionary, active: Dictionary) -> String:
	# Worker recruitment is processed separately. Strict > preserves the first tie.
	var highest := 0
	var result := ""
	for slot in range(1, SLOTS.size()):
		var kind: String = SLOTS[slot]
		var points: int = requests.get(kind, 0)
		if points > highest and not active.has(kind):
			result = kind
			highest = points
	return result


static func village_points(distance: int) -> int:
	if distance < 0 or distance > 30:
		return 2
	if distance > 10:
		return 5
	if distance > 6:
		return 10
	return 15 if distance > 3 else 20


static func target(scores: Array, assigned: Array) -> int:
	var ranking: Array[int] = []
	for i in scores.size():
		if scores[i] < 100:
			continue
		var rank := 0
		while rank < ranking.size() and scores[ranking[rank]] >= scores[i]:
			rank += 1
		if rank < 10:
			ranking.insert(rank, i)
			if ranking.size() > 10:
				ranking.pop_back()
	for i in ranking:
		if scores[i] > 500 * assigned[i]:
			return i
	return -1
