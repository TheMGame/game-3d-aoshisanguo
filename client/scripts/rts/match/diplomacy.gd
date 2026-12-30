extends RefCounted
## Manual 7.7, 45D820, 460DF0 and 461030. A separate bilateral score
## determines how the computer answers an alliance request.
const Transfer := preload("res://scripts/rts/match/diplomatic_transfer.gd")
const DAY := 26 * 12
const WEEK := DAY * 7
const MONTH := WEEK * 4
const ALLIANCE_MIN := 70
const WAR_MAX := 30
const INTRIGUE_LOSS := 5
const ENVOY_LIMIT := 300
const GIFT_LIMIT := 2000
const ACTIONS := {"truce": "议和", "alliance": "结盟", "war": "宣战", "gift": "进贡",
		"tribute": "索贡", "aid": "求援", "annex": "兼并"}
const NAMES := {"enemy": "敌对", "neutral": "中立", "ally": "同盟"}
var allies: Array[int] = [] # Existing player-facing API and version-1 saves.
var last_month := -1
var pairs := {} # Canonical (lower, higher) side IDs. Player allies stay in allies.
var favor := {} # The word at +4 is symmetric, independently of the pact at +6.
var used := {}
var sent_weeks := {}
var offers := {} # At most one incoming proposal per computer.
var envoys: Array = []
var revision := 0
var message := ""


func start(count: int) -> void:
	# 6284C0..6284E7 and 628539..628560. The lock flag at byte 0
	# is independent of the relationship word at +6 (47CC40 / 47CD30).
	restore({})
	for a in range(1, count):
		for b in range(a + 1, count + 1):
			pairs[Vector2i(a, b)] = "ally"
			favor[Vector2i(a, b)] = 100


func friendship(a: int, b: int) -> int:
	return 100 if a == b else favor.get(Vector2i(mini(a, b), maxi(a, b)), 0)


# 460ED8..460FD9. For gold-only tribute the value equals the paid amount.
# The recipient's treasury is measured *after* payment. The jump table at
# 460FE8 enters a sequence of successive reductions, with truncation at each.
static func gift_score(previous: int, value: int, recipient_after: int) -> int:
	if value <= 0:
		return previous
	var gain := floori(float(value) / maxi(100, 10 * previous))
	var ratio := floori(float(recipient_after) / (value + 1))
	if ratio == 3:
		gain = (gain * 3) >> 2
	if ratio in [3, 4]:
		gain >>= 1
	if ratio in [3, 4, 5]:
		gain >>= 2
	if ratio >= 3:
		gain >>= 3
	return mini(100, previous + gain)


func gift_preview(game, from: int, to: int, amount: int) -> int:
	return gift_score(friendship(from, to), amount, Transfer.gold(game, to) + amount)


func relation(a: int, b: int) -> String:
	if a == b or (mini(a, b) == 0 and maxi(a, b) in allies):
		return "ally"
	return pairs.get(Vector2i(mini(a, b), maxi(a, b)), "enemy")


func hostile(a: int, b: int) -> bool:
	return relation(a, b) == "enemy"


func month(game) -> int:
	return floori(roundi(game.elapsed / game.STEP_SECONDS) / float(MONTH))


func week(game) -> int:
	return floori(roundi(game.elapsed / game.STEP_SECONDS) / float(WEEK))


# 45DF98..45DFB7 resets +10DC at the start of every seven days.
# Older saves recorded only the month. Keep their existing lock until
# the new month instead of giving an extra mission when loading.
func sent(game, side: int) -> bool:
	if sent_weeks.has(side):
		return sent_weeks[side] == week(game)
	return (last_month if side == 0 else used.get(side, -1)) == month(game)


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
	if not responding and sent(game, sender):
		return "本周已派出使者，请等下周" if sent_weeks.has(sender) else "旧存档本月已出使，下月起每周可出使一次"
	return ""


func blocked(game, side: int) -> String:
	return _blocked(game, 0, side)


func _announce(game, text: String) -> void:
	message = text
	game.notice.emit(text)


func _mark(game, side: int) -> void:
	sent_weeks[side] = week(game)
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
	elif friendship(a, b) > WAR_MAX:
		# 47CE77..47CE9C limits, rather than resets, the score on a break.
		favor[key] = WAR_MAX
	if status != "enemy":
		Transfer.withdraw(game, a, b)
	revision += 1


# Low-level immediate signature for local scenarios. Interactive offers use propose().
func treaty(game, side: int, join: bool) -> bool:
	if not blocked(game, side).is_empty() or (side in allies) == join:
		return false
	_mark(game, 0)
	if join:
		# Scenario setup supplies a signed pact without a negotiation.
		favor[Vector2i(0, side)] = maxi(ALLIANCE_MIN, friendship(0, side))
	_set_relation(game, 0, side, "ally" if join else "enemy")
	_announce(game, "与%s%s。" % [name_for(game, side), "结盟" if join else "解除同盟"])
	return true


func transfer_gold(game, side: int, amount: int) -> bool:
	return propose(game, 0, side, "gift", amount)


func send_aid(game, side: int, group: Array) -> bool:
	if not blocked(game, side).is_empty() or relation(0, side) != "ally":
		return false
	var members := Transfer.available_group(game, group)
	if members.is_empty():
		_announce(game, "所选编队没有可拨出的部队。")
		return false
	# 5952B1 checks +10DC, but 595383 calls 461140 directly, bypassing
	# 47D227. Sending a squad does not itself use the week's envoy.
	Transfer.send_group(game, 0, side, members)
	revision += 1
	_announce(game, "向%s派出援军，共%d个单位。" % [name_for(game, side), members.size()])
	return true


# 5950A1 -> 45DAB7 -> 461380. In an ordinary skirmish the target's
# +2CF comes from STORYMAN rows 20..27, all zero at word offset 266.
func intrigue(game, first: int, second: int) -> bool:
	if not blocked(game, first).is_empty() or not blocked(game, second).is_empty() or first == second:
		return false
	_mark(game, 0)
	return _intrigue(game, first, second)


func _intrigue(game, first: int, second: int) -> bool:
	var names := "%s与%s" % [name_for(game, first), name_for(game, second)]
	if game._draw_sample() % 200 == 0:
		_announce(game, "未能离间%s。" % names)
		return false
	var key := Vector2i(mini(first, second), maxi(first, second))
	favor[key] = maxi(0, friendship(first, second) - INTRIGUE_LOSS)
	_announce(game, "离间成功。%s的友好度为%d。" % [names, favor[key]])
	return true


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
	# 594E22 / 594E80 writes zero for an alliance. Truce is a local option.
	if action != "truce":
		return 0
	var deficit := maxi(0, strength(game, target) - strength(game, sender))
	return mini(200, deficit * 5)


func reason(game, sender: int, target: int, action: String, amount := 0, responding := false) -> String:
	var why := _blocked(game, sender, target, responding)
	if not why.is_empty():
		return why
	if action not in ACTIONS or not _valid_amount(action, amount):
		return "请检查外交项目和金额"
	if action == "alliance" and amount != 0 and not responding:
		return "结盟不收取金钱，请另行进贡"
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
		"alliance":
			if friendship(sender, target) < ALLIANCE_MIN:
				return "对方拒绝结盟。友好度须达到%d，可先向对方进贡。" % ALLIANCE_MIN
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


func dispatch(game, sender: int, target: int, action: String, amount := 0, other := -1) -> bool:
	var why := ""
	if action == "intrigue":
		if sender != 0 or amount != 0 or target == other or not blocked(game, other).is_empty():
			return false
		why = blocked(game, target)
	else:
		if other != -1:
			return false
		if action == "gift":
			# 47D16F..47D179. The paid amount, not the request, travels.
			amount = mini(mini(amount, GIFT_LIMIT), Transfer.gold(game, sender)) if active(game, sender) else 0
		why = reason(game, sender, target, action, amount)
	if not why.is_empty():
		if sender == 0:
			_announce(game, why)
		return false
	_mark(game, sender)
	if action == "gift":
		Transfer.adjust(game, sender, -amount)
	envoys.append({"sender": sender, "target": target, "other": other, "action": action, "amount": amount,
			"departed": roundi(game.elapsed / game.STEP_SECONDS)})
	if sender == 0:
		_announce(game, "使者已出发。" + ("携带贡金%d金。" % amount if action == "gift" else ""))
	return true


# Synchronous interface for scripts and scenario setup.
func propose(game, sender: int, target: int, action: String, amount := 0) -> bool:
	var why := reason(game, sender, target, action, amount)
	if not why.is_empty():
		if sender == 0:
			_announce(game, why)
		return false
	_mark(game, sender)
	return _resolve(game, sender, target, action, amount)


func _resolve(game, sender: int, target: int, action: String, amount: int, prepaid := false) -> bool:
	if target == 0 and action not in ["war", "gift"]:
		offers[sender] = {"month": month(game), "action": action, "amount": amount}
		_announce(game, "%s遣使%s，请在州府外交中答复。" % [name_for(game, sender), ACTIONS[action]])
		return true
	var reply := _response(game, sender, target, action, amount)
	if not reply.is_empty():
		if sender == 0:
			_announce(game, reply)
		return false
	_apply(game, sender, target, action, amount, prepaid)
	return true


# 47CF6D sets limit=300, elapsed=0. 47D0E4 compares before incrementing,
# dispatching only once elapsed > limit. 594F95 sets a zero limit for war.
static func arrival(mission: Dictionary) -> int:
	return mission.departed + (0 if mission.action == "war" else ENVOY_LIMIT) + 2


func deliver(game, step: int) -> void:
	if envoys.is_empty() or game.paused or game.finished:
		return
	for mission: Dictionary in envoys.duplicate():
		var sender: int = mission.sender
		var target: int = mission.target
		var action: String = mission.action
		var amount: int = mission.amount
		var gone := not active(game, sender) or not active(game, target) \
				or (action == "intrigue" and not active(game, mission.other))
		if not gone and step < arrival(mission):
			continue
		envoys.erase(mission)
		revision += 1
		if gone:
			if action == "gift" and active(game, sender):
				Transfer.adjust(game, sender, amount)
			if sender == 0:
				_announce(game, "目标势力已失城，使者折返。" + ("贡金已退回。" if action == "gift" else ""))
		elif action == "intrigue":
			_intrigue(game, target, mission.other)
		elif action == "gift":
			_resolve(game, sender, target, action, amount, true)
		else:
			var why := reason(game, sender, target, action, amount, true)
			if why.is_empty():
				_resolve(game, sender, target, action, amount)
			elif sender == 0:
				_announce(game, "使者返回。" + why)
		if game.finished:
			break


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


func _apply(game, sender: int, target: int, action: String, amount: int, prepaid := false) -> void:
	var left := name_for(game, sender)
	var right := name_for(game, target)
	var result := ""
	if amount > 0:
		if prepaid:
			Transfer.adjust(game, target, amount)
		elif action == "tribute":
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
			if action == "gift":
				var key := Vector2i(mini(sender, target), maxi(sender, target))
				favor[key] = gift_score(friendship(sender, target), amount, Transfer.gold(game, target))
				result += "友好度%d。" % favor[key]
		"aid":
			result = "%s派遣%d名士兵归入%s麾下。" % [right, Transfer.aid(game, target, sender), left]
		"annex":
			Transfer.annex(game, target, sender)
			retire(target)
			game.check_court_victory()
			result = "%s归附%s，城池与人马一并转交。" % [right, left]
	if sender == 0 or target == 0 or action in ["alliance", "war", "annex"]:
		_announce(game, result)
	if action in ["alliance", "annex"]:
		share_victory(game)


func retire(side: int) -> void:
	allies.erase(side)
	offers.erase(side)
	for key: Vector2i in pairs.keys():
		if side == key.x or side == key.y:
			pairs.erase(key)
	for key: Vector2i in favor.keys():
		if side == key.x or side == key.y:
			favor.erase(key)
	revision += 1


func can_share_victory(game) -> bool:
	if game.finished or game.paused or not game.config.get("skirmish", {}).get("diplomacy", false):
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
	# 45E0E2 -> 460CF0..460DCB. Computers can break more than one
	# pact at dawn. Each uses the same zero-limit queue as a manual war.
	for a in range(game.config.skirmish.ai):
		for b in range(a + 1, game.config.skirmish.ai + 1):
			if relation(a, b) == "ally" and friendship(a, b) <= WAR_MAX and active(game, a) and active(game, b):
				var notice := {"sender": b, "target": a, "other": -1, "action": "war", "amount": 0,
						"departed": step, "automatic": true}
				if notice in envoys:
					continue
				_mark(game, b)
				envoys.append(notice)
	if share_victory(game):
		return
	for sender in offers.keys():
		if offers[sender].month != month(game) or not active(game, sender):
			offers.erase(sender)
			revision += 1
	var side := floori((step % MONTH) / float(DAY)) - 8
	if side > 0 and active(game, side) and not sent(game, side):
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
	if action == "alliance" and friendship(sender, target) < ALLIANCE_MIN:
		# Local policy: seek a truce first, then send affordable tribute.
		if status == "enemy":
			action = "truce"
		else:
			action = "gift"
			amount = mini(purse / 2, maxi(100, 10 * friendship(sender, target)))
			if gift_preview(game, sender, target, amount) <= friendship(sender, target):
				return
	if action == "truce":
		amount = quote(game, sender, target, action)
		if amount > purse / 2:
			amount = purse / 2
	dispatch(game, sender, target, action, amount)


func capture() -> Dictionary:
	return {"allies": allies.duplicate(), "last_month": last_month, "pairs": pairs.duplicate(), "favor": favor.duplicate(),
			"used": used.duplicate(), "sent_weeks": sent_weeks.duplicate(), "offers": offers.duplicate(true),
			"envoys": envoys.duplicate(true)}


static func _valid_amount(action: String, amount: int) -> bool:
	if amount < 0 or amount > 2147483647:
		return false
	if action in ["gift", "tribute"]:
		return amount > 0
	return action in ["alliance", "truce"] or amount == 0


static func _valid_envoys(state: Dictionary, n: int, step: int, fixed: bool) -> bool:
	var list: Variant = state.get("envoys", [])
	if not list is Array or (fixed and not list.is_empty()) or list.size() > (n + 2) * (n + 1):
		return false
	var sent := {}
	for mission in list:
		if not mission is Dictionary or not mission.get("action") is String:
			return false
		for field in ["sender", "target", "other", "amount", "departed"]:
			if not mission.get(field) is int:
				return false
		if mission.sender < 0 or mission.sender > n or mission.target < 0 or mission.target > n or mission.sender == mission.target:
			return false
		if mission.action == "intrigue":
			if mission.sender != 0 or mission.other <= 0 or mission.other > n or mission.target == mission.other:
				return false
		elif mission.action not in ACTIONS or mission.other != -1:
			return false
		if not _valid_amount(mission.action, mission.amount) or (mission.action == "alliance" and mission.amount != 0):
			return false
		if mission.action == "gift" and mission.amount > GIFT_LIMIT:
			return false
		if mission.departed < 0 or mission.departed > step or arrival(mission) <= step:
			return false
		var period := floori(mission.departed / float(WEEK))
		var key := Vector3i(mission.sender, period, -1)
		if mission.has("automatic"):
			if not mission.automatic is bool or not mission.automatic or mission.action != "war" \
					or mission.sender <= mission.target or mission.departed % DAY != 0:
				return false
			key.z = mission.target
		if sent.has(key) or period > state.get("sent_weeks", {}).get(mission.sender, -1):
			return false
		sent[key] = true
	return true


static func valid(state: Variant, settings: Dictionary, elapsed: float, step: float) -> bool:
	if not state is Dictionary or not state.get("allies") is Array or not state.get("last_month") is int:
		return false
	var now := floori(roundi(elapsed / step) / float(MONTH))
	if state.last_month < -1 or state.last_month > now:
		return false
	if not settings.get("ai", 0) is int or not settings.get("diplomacy", false) is bool:
		return false
	var n: int = settings.get("ai", 0)
	for key in ["pairs", "favor", "used", "sent_weeks", "offers"]:
		if not state.get(key, {}) is Dictionary:
			return false
	var fixed: bool = not settings.get("diplomacy", false)
	for key in state.get("favor", {}):
		if not key is Vector2i or key.x < 0 or key.x >= key.y or key.y > n:
			return false
		var score: Variant = state.favor[key]
		if not score is int or score < 0 or score > 100:
			return false
	if fixed and (not state.allies.is_empty() or not state.get("used", {}).is_empty() or not state.get("offers", {}).is_empty()):
		return false
	var actions: Dictionary = state.get("used", {})
	for side in actions:
		if not side is int or side < 1 or side > n or not actions[side] is int or actions[side] < 0 or actions[side] > now:
			return false
	var this_week := floori(roundi(elapsed / step) / float(WEEK))
	for side in state.get("sent_weeks", {}):
		if fixed or not side is int or side < 0 or side > n:
			return false
		var sent_week: Variant = state.sent_weeks[side]
		if not sent_week is int or sent_week < 0 or sent_week > this_week:
			return false
		if floori(sent_week / 4.0) != (state.last_month if side == 0 else actions.get(side, -1)):
			return false
	if not _valid_envoys(state, n, roundi(elapsed / step), fixed):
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
		if not actions.has(side) or not offer is Dictionary or not offer.get("month") is int:
			return false
		# A messenger sent just before month end can arrive next month.
		if offer.month > now or offer.month < actions[side] or offer.month > actions[side] + 1:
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
	favor = state.get("favor", {}).duplicate()
	if not state.has("favor"):
		# Legacy pacts had no score. Preserve signed agreements at dawn.
		for side in allies:
			favor[Vector2i(0, side)] = ALLIANCE_MIN
		for key in pairs:
			if pairs[key] == "ally":
				favor[key] = 100
	used = state.get("used", {}).duplicate()
	sent_weeks = state.get("sent_weeks", {}).duplicate()
	offers = state.get("offers", {}).duplicate(true)
	envoys = state.get("envoys", []).duplicate(true)
	message = ""
	revision += 1
