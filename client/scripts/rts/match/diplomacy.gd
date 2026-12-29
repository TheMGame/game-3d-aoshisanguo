extends RefCounted
## Manual 7.7 specifies five actions and a monthly limit. Prices, AI decisions,
## explicit neutrality and coalition victory are rules of this local game.
const Transfer := preload("res://scripts/rts/match/diplomatic_transfer.gd")
const DAY := 26 * 12
const MONTH := DAY * 7 * 4
const ACTIONS := {"truce": "议和", "alliance": "结盟", "war": "宣战", "gift": "进贡",
		"tribute": "索贡", "aid": "求援", "annex": "兼并"}
const NAMES := {"enemy": "敌对", "neutral": "中立", "ally": "同盟"}
var allies: Array[int] = [] # Existing player-facing API and version-1 saves.
var last_month := -1
var pairs := {} # Canonical (lower, higher) side IDs. Player allies stay in allies.
var used := {}
var offers := {} # At most one incoming proposal per computer.
var revision := 0
var message := ""


func start(count: int) -> void:
	# 6284C0..6284E7 and 628539..628560. The lock flag at byte 0
	# is independent of the relationship word at +6 (47CC40 / 47CD30).
	restore({})
	for a in range(1, count):
		for b in range(a + 1, count + 1):
			pairs[Vector2i(a, b)] = "ally"


func relation(a: int, b: int) -> String:
	if a == b or (mini(a, b) == 0 and maxi(a, b) in allies):
		return "ally"
	return pairs.get(Vector2i(mini(a, b), maxi(a, b)), "enemy")


func hostile(a: int, b: int) -> bool:
	return relation(a, b) == "enemy"


func month(game) -> int:
	return floori(roundi(game.elapsed / game.STEP_SECONDS) / float(MONTH))


func name_for(game, side: int) -> String:
	return game.player_name if side == 0 else game.config.maps[side + 1].label


func active(game, side: int) -> bool:
	return side >= 0 and side <= game.config.get("skirmish", {}).get("ai", 0) and Transfer.capital(game, side) >= 0


func _blocked(game, sender: int, target: int, responding := false) -> String:
	if game.paused or game.finished:
		return "当前无法处理外交"
	if not game.config.get("skirmish", {}).get("diplomacy", false):
		return "本局外交关系固定"
	if sender == target or not active(game, sender) or not active(game, target):
		return "该势力已无城池"
	if not responding and (last_month if sender == 0 else used.get(sender, -1)) == month(game):
		return "本月已派出使者，请等下月"
	return ""


func blocked(game, side: int) -> String:
	return _blocked(game, 0, side)


func _announce(game, text: String) -> void:
	message = text
	game.notice.emit(text)


func _mark(game, side: int) -> void:
	if side == 0:
		last_month = month(game)
	else:
		used[side] = month(game)
	revision += 1


func _set_relation(game, a: int, b: int, status: String) -> void:
	var key := Vector2i(mini(a, b), maxi(a, b))
	pairs.erase(key)
	if key.x == 0:
		allies.erase(key.y)
		offers.erase(key.y)
	if status == "ally" and key.x == 0:
		allies.append(key.y)
	elif status != "enemy":
		pairs[key] = status
	if status != "enemy":
		Transfer.withdraw(game, a, b)
	revision += 1


# Low-level immediate signature for local scenarios. Interactive offers use propose().
func treaty(game, side: int, join: bool) -> bool:
	if not blocked(game, side).is_empty() or (side in allies) == join:
		return false
	_mark(game, 0)
	_set_relation(game, 0, side, "ally" if join else "enemy")
	_announce(game, "与%s%s。" % [name_for(game, side), "结盟" if join else "解除同盟"])
	return true


func transfer_gold(game, side: int, amount: int) -> bool:
	return propose(game, 0, side, "gift", amount)


func strength(game, side: int) -> int:
	var score := 0
	for site: RtsStructure in game.structures:
		if site.side == side and site.is_complete():
			if site.kind == "office":
				score += 10
			elif site.kind == "village":
				score += 2
	for unit: RtsUnit in game.units:
		if unit.side == side and unit.alive and unit.summon_id < 0 and unit.kind in RtsUnit.MILITARY:
			score += maxi(1, unit.combat_level) + (3 if unit.kind == "general" else 0)
	return score


func quote(game, sender: int, target: int, action: String) -> int:
	if action not in ["truce", "alliance"]:
		return 0
	var deficit := maxi(0, strength(game, target) - strength(game, sender))
	var base := 100 if action == "alliance" and hostile(sender, target) else 0
	return base + mini(200, deficit * 5)


func reason(game, sender: int, target: int, action: String, amount := 0, responding := false) -> String:
	var why := _blocked(game, sender, target, responding)
	if not why.is_empty():
		return why
	if action not in ACTIONS or not _valid_amount(action, amount):
		return "请检查外交项目和金额"
	var status := relation(sender, target)
	if (action == "alliance" and status == "ally") or (action == "war" and status == "enemy") or (action == "truce" and status != "enemy"):
		return "与当前外交关系不符"
	if action in ["aid", "annex"] and status != "ally":
		return "须先结盟"
	if action == "aid" and Transfer.soldiers(game, target).is_empty():
		return "没有可调动的步兵"
	if amount > 0 and amount > Transfer.gold(game, target if action == "tribute" else sender):
		return "支付方国库不足"
	return ""


func _response(game, sender: int, target: int, action: String, amount: int) -> String:
	var ask := quote(game, sender, target, action)
	if amount < ask:
		return "对方要求至少 %d 金才同意%s。" % [ask, ACTIONS[action]]
	match action:
		"tribute":
			if strength(game, sender) < 2 * strength(game, target) or amount * 2 > Transfer.gold(game, target):
				return "对方拒绝纳贡。须有两倍军力，索取不得超过对方半数国库。"
		"annex":
			if strength(game, sender) < 2 * strength(game, target):
				return "盟友拒绝归附。兼并需要两倍军力。"
		"aid":
			if Transfer.soldiers(game, target).size() < 3:
				return "盟军不足三名可调步兵，无法分兵。"
	return ""


func propose(game, sender: int, target: int, action: String, amount := 0) -> bool:
	var why := reason(game, sender, target, action, amount)
	if not why.is_empty():
		if sender == 0:
			_announce(game, why)
		return false
	_mark(game, sender)
	if target == 0 and action not in ["war", "gift"]:
		offers[sender] = {"month": month(game), "action": action, "amount": amount}
		_announce(game, "%s遣使%s，请在州府外交中答复。" % [name_for(game, sender), ACTIONS[action]])
		return true
	var reply := _response(game, sender, target, action, amount)
	if not reply.is_empty():
		if sender == 0:
			_announce(game, reply)
		return false
	_apply(game, sender, target, action, amount)
	return true


func answer(game, sender: int, accept: bool) -> bool:
	var offer: Dictionary = offers.get(sender, {})
	if game.paused or game.finished or offer.is_empty() or offer.month != month(game):
		return false
	if accept:
		var why := reason(game, sender, 0, offer.action, offer.amount, true)
		if not why.is_empty():
			_announce(game, why)
			return false
	offers.erase(sender)
	revision += 1
	if accept:
		_apply(game, sender, 0, offer.action, offer.amount)
	else:
		_announce(game, "已婉拒%s的使者。" % name_for(game, sender))
	return true


func _apply(game, sender: int, target: int, action: String, amount: int) -> void:
	var left := name_for(game, sender)
	var right := name_for(game, target)
	var result := ""
	if amount > 0:
		if action == "tribute":
			Transfer.pay(game, target, sender, amount)
		else:
			Transfer.pay(game, sender, target, amount)
	match action:
		"truce", "alliance", "war":
			var status: String = {"truce": "neutral", "alliance": "ally", "war": "enemy"}[action]
			_set_relation(game, sender, target, status)
			result = "%s与%s转为%s。" % [left, right, NAMES[status]]
			if amount > 0:
				result += "%s支付%d金。" % [left, amount]
		"gift", "tribute":
			result = "%s向%s进贡%d金。" % [left, right, amount] if action == "gift" else "%s向%s进贡%d金。" % [right, left, amount]
		"aid":
			result = "%s派遣%d名士兵归入%s麾下。" % [right, Transfer.aid(game, target, sender), left]
		"annex":
			Transfer.annex(game, target, sender)
			retire(target)
			game.check_court_victory()
			result = "%s归附%s，城池与人马一并转交。" % [right, left]
	if sender == 0 or target == 0 or action in ["alliance", "war", "annex"]:
		_announce(game, result)


func retire(side: int) -> void:
	allies.erase(side)
	offers.erase(side)
	for key: Vector2i in pairs.keys():
		if side == key.x or side == key.y:
			pairs.erase(key)
	revision += 1


func can_share_victory(game) -> bool:
	if game.finished or game.paused or month(game) < 1 or not game.config.get("skirmish", {}).get("diplomacy", false):
		return false
	var owners := []
	for site: RtsStructure in game.structures:
		if site.kind != "office" or site.side < 0 or not site.is_complete() or site.side in owners:
			continue
		for other in owners:
			if relation(site.side, other) != "ally":
				return false
		owners.append(site.side)
	return owners.size() > 1 and 0 in owners


func share_victory(game) -> bool:
	if not can_share_victory(game):
		return false
	_announce(game, "存续势力皆已相互结盟，共同获胜。")
	game.end_match(true)
	return true


func advance(game, step: int) -> void:
	if game.paused or game.finished or not game.config.get("skirmish", {}).get("diplomacy", false):
		return
	if step % DAY != 0:
		return
	for sender in offers.keys():
		if offers[sender].month != month(game) or not active(game, sender):
			offers.erase(sender)
			revision += 1
	var side := floori((step % MONTH) / float(DAY)) - 8
	if side > 0 and active(game, side) and used.get(side, -1) != month(game):
		_envoy(game, side)


func _envoy(game, sender: int) -> void:
	# Rotate contacts by month. Use no additional draws from the combat stream.
	var targets := []
	for side in range(game.config.skirmish.ai + 1):
		if side != sender and active(game, side):
			targets.append(side)
	if targets.is_empty():
		return
	var target: int = targets[(sender - 1 + month(game)) % targets.size()]
	var us := strength(game, sender)
	var them := strength(game, target)
	var purse := Transfer.gold(game, sender)
	var theirs := Transfer.gold(game, target)
	var status := relation(sender, target)
	var action := "truce"
	var amount := 0
	if status == "ally":
		if us >= 2 * them:
			action = "annex"
		elif us < them and Transfer.soldiers(game, target).size() >= 3:
			action = "aid"
		elif purse > 200 and theirs < 100:
			action = "gift"
			amount = 50
		else:
			return
	elif status == "neutral":
		action = "alliance" if us < 2 * them else "war"
	elif us >= 2 * them and theirs > 1:
		action = "tribute"
		amount = mini(100, floori(theirs * 0.5))
	elif targets.size() > 1 and them <= us:
		action = "alliance"
	if action in ["truce", "alliance"]:
		amount = quote(game, sender, target, action)
		if amount > purse / 2:
			action = "truce"
			amount = mini(purse / 2, quote(game, sender, target, action))
	propose(game, sender, target, action, amount)


func capture() -> Dictionary:
	return {"allies": allies.duplicate(), "last_month": last_month, "pairs": pairs.duplicate(),
			"used": used.duplicate(), "offers": offers.duplicate(true)}


static func _valid_amount(action: String, amount: int) -> bool:
	if amount < 0 or amount > 2147483647:
		return false
	if action in ["gift", "tribute"]:
		return amount > 0
	return action in ["alliance", "truce"] or amount == 0


static func valid(state: Variant, settings: Dictionary, elapsed: float, step: float) -> bool:
	if not state is Dictionary or not state.get("allies") is Array or not state.get("last_month") is int:
		return false
	var now := floori(roundi(elapsed / step) / float(MONTH))
	if state.last_month < -1 or state.last_month > now:
		return false
	if not settings.get("ai", 0) is int or not settings.get("diplomacy", false) is bool:
		return false
	var n: int = settings.get("ai", 0)
	for key in ["pairs", "used", "offers"]:
		if not state.get(key, {}) is Dictionary:
			return false
	var fixed: bool = not settings.get("diplomacy", false)
	if fixed and (not state.allies.is_empty() or not state.get("used", {}).is_empty() or not state.get("offers", {}).is_empty()):
		return false
	var actions: Dictionary = state.get("used", {})
	for side in actions:
		if not side is int or side < 1 or side > n or not actions[side] is int or actions[side] < 0 or actions[side] > now:
			return false
	for side in state.allies:
		if not side is int or side < 1 or side > n or state.allies.count(side) > 1:
			return false
		if state.last_month == -1 and not actions.has(side):
			return false
	for pair in state.get("pairs", {}):
		if not pair is Vector2i or pair.x < 0 or pair.y > n or pair.x >= pair.y:
			return false
		var status: Variant = state.pairs[pair]
		if fixed and (pair.x == 0 or status != "ally"):
			return false
		if status not in ["ally", "neutral"] or (pair.x == 0 and (pair.y in state.allies or status == "ally")):
			return false
	for side in state.get("offers", {}):
		var offer: Variant = state.offers[side]
		if not actions.has(side) or not offer is Dictionary or offer.get("month") != actions[side] or not offer.get("month") is int:
			return false
		if offer.get("action") not in ["truce", "alliance", "aid", "tribute", "annex"] or not offer.get("amount") is int:
			return false
		if not _valid_amount(offer.action, offer.amount):
			return false
	return true


func restore(state: Dictionary) -> void:
	allies.assign(state.get("allies", []))
	last_month = state.get("last_month", -1)
	pairs = state.get("pairs", {}).duplicate()
	used = state.get("used", {}).duplicate()
	offers = state.get("offers", {}).duplicate(true)
	message = ""
	revision += 1
