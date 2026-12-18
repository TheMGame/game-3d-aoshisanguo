extends RefCounted
## Ordinary player in a generated skirmish, before the first simulation update.

const BASE_THOUSANDS := [5, 8, 10]
const START_GOLD := [150, 300, 600]
const CITY_STOCK := [100, 200, 300]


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
