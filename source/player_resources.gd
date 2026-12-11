class_name PlayerResources
extends Node

signal health_changed(current: float, maximum: float)
signal damage_taken(amount: float)
## Emitted after damage lands, with the attacker's PlayerResources instance ID.
signal damaged_by(source_id: int)
signal damage_dodged
signal healing_received(amount: float)
signal stamina_changed(current: float, maximum: float)
signal spirit_changed(current: float, maximum: float)
signal died
signal revived

enum Pool { HEALTH, STAMINA, SPIRIT }
enum Team { NEUTRAL, KEEP, ENEMY }

@export var team := Team.NEUTRAL
@export_range(0.1, 1000.0, 0.1, "or_greater") var max_health := 100.0
@export_range(0.1, 1000.0, 0.1, "or_greater") var max_stamina := 100.0
@export_range(0.1, 1000.0, 0.1, "or_greater") var max_spirit := 100.0

var is_dodging := false
var is_traversal_dodging := false
var health: float:
	get:
		return _health
var stamina: float:
	get:
		return _stamina
var spirit: float:
	get:
		return _spirit

@onready var _health := max_health
@onready var _stamina := max_stamina
@onready var _spirit := max_spirit


func is_dead() -> bool:
	return health == 0.0


func is_hostile_to(source_id: int, source_team: Team) -> bool:
	return get_instance_id() != source_id and (source_team == Team.NEUTRAL or team != source_team)


func can_spend(pool: Pool, amount: float) -> bool:
	if is_dead() or not is_finite(amount) or amount < 0.0:
		return false
	match pool:
		Pool.HEALTH:
			# A health cost must leave the caster alive.
			return health > amount
		Pool.STAMINA:
			return stamina >= amount
		Pool.SPIRIT:
			return spirit >= amount
	return false


func try_spend(pool: Pool, amount: float) -> bool:
	if not can_spend(pool, amount):
		return false
	match pool:
		Pool.HEALTH:
			_set_health(health - amount)
		Pool.STAMINA:
			drain_stamina(amount)
		Pool.SPIRIT:
			drain_spirit(amount)
	return true


func restore(pool: Pool, amount: float) -> void:
	match pool:
		Pool.HEALTH:
			heal(amount)
		Pool.STAMINA:
			restore_stamina(amount)
		Pool.SPIRIT:
			restore_spirit(amount)


func take_damage(amount: float, source_id := 0) -> void:
	var incoming := _valid_amount(amount)
	if incoming == 0.0 or is_dead():
		return
	if is_dodging or is_traversal_dodging:
		damage_dodged.emit()
		return
	var applied := -_set_health(health - incoming)
	if applied > 0.0:
		damage_taken.emit(applied)
		if source_id != 0:
			damaged_by.emit(source_id)


func heal(amount: float) -> void:
	var applied := _set_health(health + _valid_amount(amount))
	if applied > 0.0:
		healing_received.emit(applied)


func reset_health() -> void:
	_set_health(max_health)


func drain_stamina(amount: float) -> void:
	_set_stamina(stamina - _valid_amount(amount))


func restore_stamina(amount: float) -> void:
	_set_stamina(stamina + _valid_amount(amount))


func drain_spirit(amount: float) -> void:
	_set_spirit(spirit - _valid_amount(amount))


func restore_spirit(amount: float) -> void:
	_set_spirit(spirit + _valid_amount(amount))


func _set_health(value: float) -> float:
	var next := clampf(value, 0.0, max_health)
	var change := next - _health
	if change == 0.0:
		return 0.0
	var was_dead := is_dead()
	_health = next
	health_changed.emit(_health, max_health)
	if next == 0.0:
		died.emit()
	elif was_dead:
		revived.emit()
	return change


func _set_stamina(value: float) -> void:
	var next := clampf(value, 0.0, max_stamina)
	if next == _stamina:
		return
	_stamina = next
	stamina_changed.emit(_stamina, max_stamina)


func _set_spirit(value: float) -> void:
	var next := clampf(value, 0.0, max_spirit)
	if next == _spirit:
		return
	_spirit = next
	spirit_changed.emit(_spirit, max_spirit)


func _valid_amount(amount: float) -> float:
	return maxf(amount, 0.0) if is_finite(amount) else 0.0


func apply_presented_pools(new_health: float, new_stamina: float, new_spirit: float) -> void:
	if new_health != _health:
		_health = new_health
		health_changed.emit(_health, max_health)
	_stamina = new_stamina
	_spirit = new_spirit
