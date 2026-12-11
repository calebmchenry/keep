class_name MovementSpeed
extends Node

class Modifier:
	var multiplier: float
	var remaining: float

	func _init(speed_multiplier: float, duration: float) -> void:
		multiplier = speed_multiplier
		remaining = duration if duration > 0.0 else INF

## Maximum voluntary movement speed in metres per second.
@export_range(0.0, 30.0, 0.1, "or_greater", "suffix:m/s") var max_speed := 12.0
@export var resources: PlayerResources

var _modifiers: Dictionary[StringName, Modifier] = {}


func _ready() -> void:
	if resources != null:
		resources.died.connect(func() -> void: _modifiers.clear())


func _physics_process(delta: float) -> void:
	for source in _modifiers.keys():
		var modifier := _modifiers[source]
		modifier.remaining -= delta
		if modifier.remaining <= 0.0:
			_modifiers.erase(source)


## Different sources multiply together. Reapplying one source replaces its
## multiplier and refreshes its duration. Zero duration lasts until removed.
func set_modifier(source: StringName, multiplier: float, duration := 0.0) -> bool:
	if source.is_empty() or not is_finite(multiplier) or multiplier < 0.0 \
			or not is_finite(duration) or duration < 0.0:
		return false
	if is_instance_valid(resources) and resources.is_node_ready() and resources.is_dead():
		return false
	_modifiers[source] = Modifier.new(multiplier, duration)
	return true


func remove_modifier(source: StringName) -> void:
	_modifiers.erase(source)


func effective_speed(base_speed: float) -> float:
	if not is_finite(base_speed) or base_speed <= 0.0:
		return 0.0
	var speed := base_speed
	for modifier: Modifier in _modifiers.values():
		if modifier.multiplier == 0.0:
			return 0.0
		speed *= modifier.multiplier
	return minf(speed, maxf(max_speed, 0.0))


func slow_time_remaining() -> float:
	var remaining := 0.0
	for modifier: Modifier in _modifiers.values():
		if modifier.multiplier < 1.0:
			remaining = maxf(remaining, modifier.remaining)
	return remaining
