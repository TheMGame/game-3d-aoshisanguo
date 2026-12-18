extends RefCounted
class_name RtsStock

var amounts: Dictionary


func _init(initial: Dictionary = {}) -> void:
	amounts = initial.duplicate()


func count(key: String) -> int:
	return int(amounts.get(key, 0))


func add(key: String, amount: int) -> void:
	amounts[key] = count(key) + amount


func can_pay(cost: Dictionary) -> bool:
	for key in cost:
		if count(key) < int(cost[key]):
			return false
	return true


func pay(cost: Dictionary) -> bool:
	if not can_pay(cost):
		return false
	for key in cost:
		add(key, -int(cost[key]))
	return true
