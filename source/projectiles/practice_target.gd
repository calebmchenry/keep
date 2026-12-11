extends CharacterBody3D

@export var patrol_offset := Vector3.ZERO
@export var patrol_speed := 4.2

@onready var resources: PlayerResources = $Resources
@onready var movement_speed: MovementSpeed = $MovementSpeed
@onready var displacement: DisplacementReceiver = $DisplacementReceiver
@onready var animator: LocomotionAnimation = $Visual/AnimationPlayer

@onready var _home := global_position
var _returning := false


func _ready() -> void:
	resources.died.connect(_on_died)
	animator.play(animator.idle_animation)
	animator.advance(0.0)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta
	var movement := Vector3.ZERO
	if not patrol_offset.is_zero_approx() and not displacement.is_movement_locked():
		var destination := _home if _returning else _home + patrol_offset
		var remaining := Vector3(destination.x - global_position.x, 0.0, destination.z - global_position.z)
		if remaining.length_squared() <= 0.0001:
			_returning = not _returning
			remaining = Vector3(patrol_offset.x, 0.0, patrol_offset.z) * (-1.0 if _returning else 1.0)
		var speed := movement_speed.effective_speed(patrol_speed)
		movement = remaining.limit_length(speed * delta) / delta
		if not movement.is_zero_approx():
			rotation.y = atan2(-movement.x, -movement.z)
	velocity.x = movement.x
	velocity.z = movement.z
	displacement.move_character(delta)
	animator.update_ground_movement(self, movement.length())


func _on_died() -> void:
	hide()
	set_physics_process(false)
	await get_tree().create_timer(3.0, false, true).timeout
	global_position = _home
	velocity = Vector3.ZERO
	_returning = false
	resources.reset_health()
	show()
	set_physics_process(true)
