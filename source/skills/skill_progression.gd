class_name SkillProgression
extends RefCounted

signal gold_changed(total: int)

# Prices follow the class catalog order and the corresponding hotbar slots.
const GOLD_PRICES := [0, 2, 5, 8]

var offers: Array[SkillDefinition]
var loadout: Array[SkillDefinition] = []
var gold: int:
	get:
		return _gold

var _gold := 0


func _init(class_skills: Array[SkillDefinition]) -> void:
	offers = class_skills
	loadout.resize(offers.size())
	loadout[0] = offers[0]


func earn_gold(amount: int) -> void:
	if amount > 0:
		_gold += amount
		gold_changed.emit(_gold)


func can_buy(slot: int) -> bool:
	return slot > 0 and slot < loadout.size() and loadout[slot] == null and _gold >= GOLD_PRICES[slot]


func buy(slot: int) -> bool:
	if not can_buy(slot):
		return false
	loadout[slot] = offers[slot]
	_gold -= GOLD_PRICES[slot]
	gold_changed.emit(_gold)
	return true
