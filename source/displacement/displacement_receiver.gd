class_name DisplacementReceiver
extends Node3D

## Add one as a direct child of a CharacterBody3D or RigidBody3D.
const GROUP := &"displacement_receivers"

@export var resources: PlayerResources
## Rate at which a character loses horizontal momentum from displacement.
@export_range(0.0, 20.0, 0.1, "or_greater") var horizontal_damping := 5.0

@onready var _character := get_parent() as CharacterBody3D
@onready var _rigid_body := get_parent() as RigidBody3D
var _horizontal_velocity := Vector3.ZERO
var _pending_vertical_velocity := 0.0
var _stun_remaining := 0.0
var _stun_delay := 0.0


func _ready() -> void:
	if _character != null or _rigid_body != null:
		add_to_group(GROUP)
	if resources != null:
		resources.died.connect(_on_died)


func can_receive() -> bool:
	if not is_inside_tree() or is_queued_for_deletion() or get_parent().is_queued_for_deletion():
		return false
	if is_instance_valid(resources) and resources.is_dead():
		return false
	return _character != null or (_rigid_body != null and not _rigid_body.freeze)


## Apply a world-space change in velocity in metres per second.
func add_velocity(change: Vector3) -> void:
	if not change.is_finite() or not can_receive():
		return
	if _character != null:
		_add_character_velocity(change)
	else:
		_rigid_body.apply_central_impulse(change * _rigid_body.mass)


## Apply a world-space acceleration in metres per second squared for this physics tick.
func accelerate(acceleration: Vector3, delta: float) -> void:
	if not acceleration.is_finite() or not can_receive():
		return
	if _character != null:
		_add_character_velocity(acceleration * delta)
	else:
		_rigid_body.apply_central_force(acceleration * _rigid_body.mass)


## Lock voluntary movement immediately and let a preceding burst finish before the stun timer starts.
func stun(duration: float, displacement_time := 0.0) -> void:
	if _character == null or not can_receive() or not is_finite(duration) or duration <= 0.0 \
			or not is_finite(displacement_time):
		return
	_stun_remaining = maxf(_stun_remaining, duration)
	_stun_delay = maxf(_stun_delay, displacement_time)


func is_movement_locked() -> bool:
	return _stun_remaining > 0.0


func stun_time_remaining() -> float:
	return _stun_delay + _stun_remaining


## Call once per physics tick after setting the character's own movement and gravity.
func move_character(delta: float) -> void:
	if is_movement_locked():
		_character.velocity.x = 0.0
		_character.velocity.z = 0.0
		if _stun_delay > 0.0:
			_stun_delay = maxf(_stun_delay - delta, 0.0)
		else:
			clear()
			_stun_remaining = maxf(_stun_remaining - delta, 0.0)
	_character.velocity += _horizontal_velocity
	_character.velocity.y += _pending_vertical_velocity
	_pending_vertical_velocity = 0.0
	_character.move_and_slide()
	if _horizontal_velocity.is_zero_approx():
		_horizontal_velocity = Vector3.ZERO
		return

	# An obstruction should spend the momentum directed into it.
	var floor_limit := cos(_character.floor_max_angle)
	for index in _character.get_slide_collision_count():
		var normal := _character.get_slide_collision(index).get_normal()
		if absf(normal.y) < floor_limit:
			var wall_normal := Vector3(normal.x, 0.0, normal.z).normalized()
			if _horizontal_velocity.dot(wall_normal) < 0.0:
				_horizontal_velocity = _horizontal_velocity.slide(wall_normal)
	_horizontal_velocity *= exp(-horizontal_damping * delta)


func clear() -> void:
	_horizontal_velocity = Vector3.ZERO
	_pending_vertical_velocity = 0.0


func _on_died() -> void:
	clear()
	_stun_remaining = 0.0
	_stun_delay = 0.0


func _add_character_velocity(change: Vector3) -> void:
	_horizontal_velocity += Vector3(change.x, 0.0, change.z)
	_pending_vertical_velocity += change.y
