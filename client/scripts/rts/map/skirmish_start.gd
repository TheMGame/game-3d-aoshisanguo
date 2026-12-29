extends RefCounted
## Ordinary player in a generated skirmish, before the first simulation update.

const BASE_THOUSANDS := [5, 8, 10]
const START_GOLD := [150, 300, 600]
const CITY_STOCK := [100, 200, 300]
const Math := preload("res://scripts/sim/sim_math.gd")


static func ordinary(city_level: int, resource_level: int, population_roll: int) -> Dictionary:
	if city_level < 0 or city_level >= BASE_THOUSANDS.size():
		return {}
	if resource_level < 0 or resource_level >= START_GOLD.size():
		return {}
	if population_roll < 0 or population_roll > 32767:
		return {}
	var base: int = BASE_THOUSANDS[city_level]
	var residents := 1000 * (base + population_roll % base)
	return {
		"gold": START_GOLD[resource_level],
		"store_each": CITY_STOCK[resource_level],
		"residents": residents,
		"morale": 85,
		"tax": 10,
	}


# 6287E1: all computer treasuries first. 628A28 / 628A8D: one population
# roll then six independent goods rolls per computer. The local player has
# its own recorded population roll, outside this reproducible opening stream.
static func rivals(seed_state: int, count: int, city_level: int, resource_level: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var state := seed_state & Math.U32_MASK
	for i in count:
		var roll := Math.rng_step(state)
		state = roll.seed_state
		result.append({"gold": START_GOLD[resource_level] * (1 + roll.value % 5), "goods": []})
	for row in result:
		var roll := Math.rng_step(state)
		state = roll.seed_state
		row.residents = ordinary(city_level, resource_level, roll.value).residents
		for i in 6:
			roll = Math.rng_step(state)
			state = roll.seed_state
			row.goods.append(CITY_STOCK[resource_level] * (1 + roll.value % 5))
	return result
