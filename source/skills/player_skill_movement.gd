class_name PlayerSkillMovement
extends Node

signal leap_started(duration: float)

const BLINK_LIFT := Vector3(0.0, 0.12, 0.0)
const LEAP_HEIGHT := 1.65
const LEAP_DURATION := 0.48
const MAX_LEAP_FALL_TIME := 1.5
const DASH_KNOCKBACK_TIME := 0.5

@export var resources: PlayerResources
@export var displacement: DisplacementReceiver
@export var facing: Node3D

var heading := Vector3.ZERO
var read_movement_input: Callable

@onready var _body := get_parent() as CharacterBody3D
var _leap_impact: ProjectileDamage
var _leap_from: Vector3
var _leap_to: Vector3
var _leap_time := 0.0
var _leap_falling := false
var _dash_time := 0.0
var _dash_speed := 0.0
var _dash_radius := 0.0
var _dash_damage := 0.0
var _dash_knockback := 0.0
var _dash_stun_duration := 0.0
var _dash_hits: Dictionary[int, bool] = {}


func _ready() -> void:
	resources.died.connect(stop)


func is_moving() -> bool:
	return _leap_impact != null or _dash_time > 0.0


func can_start() -> bool:
	return not is_moving() and not resources.is_dodging and not resources.is_dead() \
		and not displacement.is_movement_locked()


func dash_direction() -> Vector3:
	var input: Vector2 = read_movement_input.call() if read_movement_input.is_valid() else Input.get_vector(
		&"strafe_left", &"strafe_right", &"move_forward", &"move_backward"
	)
	if input.is_zero_approx():
		return -facing.global_basis.z
	return (facing.global_basis * Vector3(input.x, 0.0, input.y)).normalized()


func start_dash(
	direction: Vector3, speed: float, duration: float, radius: float, knockback: float,
	stun_duration := 0.0, damage := 0.0
) -> bool:
	if not can_start():
		return false
	heading = direction
	_dash_speed = speed
	_dash_time = duration
	_dash_radius = radius
	_dash_damage = damage
	_dash_knockback = knockback
	_dash_stun_duration = stun_duration
	displacement.clear()
	return true


func start_leap(point: Vector3, impact: ProjectileDamage) -> bool:
	if not can_start() or impact == null or impact.blast_radius <= 0.0:
		return false
	_leap_from = _body.global_position
	_leap_to = point
	_leap_time = 0.0
	_leap_falling = false
	_leap_impact = impact
	var offset := _leap_to - _leap_from
	offset.y = 0.0
	heading = offset.normalized()
	displacement.clear()
	leap_started.emit(LEAP_DURATION)
	return true


func can_land_at(point: Vector3) -> bool:
	var arrival := _body.global_transform
	arrival.origin = point + BLINK_LIFT
	return not _body.test_move(arrival, Vector3.ZERO, null, _body.safe_margin, true)


func blink(point: Vector3) -> bool:
	if not can_start() or not can_land_at(point):
		return false
	displacement.clear()
	_body.velocity = Vector3.ZERO
	_body.global_position = point + BLINK_LIFT
	_body.reset_physics_interpolation()
	return true


func step(delta: float) -> void:
	if _leap_impact != null:
		_step_leap(delta)
	elif _dash_time > 0.0:
		_step_dash(delta)


func _step_leap(delta: float) -> void:
	_leap_time += delta
	if _leap_falling:
		_body.velocity += _body.get_gravity() * delta
	else:
		var progress := minf(_leap_time / LEAP_DURATION, 1.0)
		var position := _leap_from.lerp(_leap_to, progress)
		position.y += LEAP_HEIGHT * 4.0 * progress * (1.0 - progress)
		_body.velocity = (position - _body.global_position) / delta

	displacement.move_character(delta)
	if _body.is_on_floor() and (_leap_falling or _leap_time >= LEAP_DURATION * 0.5):
		var impact := _leap_impact
		stop()
		impact.detonate(_body, _body.global_position, resources.get_instance_id(), resources.team)
	elif _leap_time >= LEAP_DURATION + MAX_LEAP_FALL_TIME:
		stop()
	elif not _leap_falling and (_body.is_on_wall() or _body.is_on_ceiling() or _leap_time >= LEAP_DURATION):
		_leap_falling = true
		_body.velocity = Vector3.DOWN * maxf(-_body.velocity.y, 0.0)


func _step_dash(delta: float) -> void:
	var start := _body.global_position
	var speed := _dash_speed * minf(_dash_time, delta) / delta
	_body.velocity.x = heading.x * speed
	_body.velocity.z = heading.z * speed
	if not _body.is_on_floor():
		_body.velocity += _body.get_gravity() * delta
	displacement.move_character(delta)
	_hit_dash_targets(start, _body.global_position)
	_dash_time -= delta
	if _dash_time <= 0.0 or _body.is_on_wall():
		stop()


func _hit_dash_targets(start: Vector3, finish: Vector3) -> void:
	var center := start.lerp(finish, 0.5)
	var search_radius := start.distance_to(finish) * 0.5 + _dash_radius
	var right := heading.cross(Vector3.UP)
	var space := _body.get_world_3d().direct_space_state
	var source_id := resources.get_instance_id()
	for hitbox in CombatHitbox.hostiles_in_radius(_body, center, search_radius, resources):
		var id := hitbox.resources.get_instance_id()
		if _dash_hits.has(id):
			continue
		var target := hitbox.get_actor_position()
		var closest := Geometry3D.get_closest_point_to_segment(target, start, finish)
		if target.distance_squared_to(closest) > _dash_radius * _dash_radius:
			continue
		var ray := PhysicsRayQueryParameters3D.create(
			closest + Vector3.UP * 0.65, hitbox.global_position, ProjectileAim.WORLD_LAYER
		)
		if not space.intersect_ray(ray).is_empty():
			continue
		_dash_hits[id] = true
		var actor := hitbox.actor
		var receiver: DisplacementReceiver
		if is_instance_valid(actor):
			receiver = actor.get_node_or_null(^"DisplacementReceiver") as DisplacementReceiver
		if receiver != null:
			var side := -1.0 if (target - closest).dot(right) < 0.0 else 1.0
			receiver.add_velocity(right * side * _dash_knockback)
			if _dash_stun_duration > 0.0:
				receiver.stun(_dash_stun_duration, DASH_KNOCKBACK_TIME)
		hitbox.resources.take_damage(_dash_damage, source_id)


func stop() -> void:
	heading = Vector3.ZERO
	_leap_impact = null
	_dash_time = 0.0
	_dash_hits.clear()
