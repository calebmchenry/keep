class_name BasicEnemy
extends CombatNpc

signal reached_destination

const WAYPOINT_RADIUS := 0.12
const WAYPOINT_HEIGHT_TOLERANCE := 0.3
const DEFENDER_AGGRO_RANGE := 3.5
const ATTACK_STOPPING_DISTANCE := 1.1
const ATTACK := preload("res://source/enemies/shambler_attack.tres")
const ATTACK_LIBRARY := preload("res://assets/characters/animations/sword_swing.fbx")

@export_range(0, 20, 1, "or_greater") var gold_reward := 1

var route: Array[Vector3] = []
var objective: CombatHitbox
var _waypoint_index := 0
var _taunt_target: CombatHitbox
var _taunt_time := 0.0
var _retaliation_target: CombatHitbox


func _ready() -> void:
	super._ready()
	_setup_attack()


func _setup_attack() -> void:
	var animations := AnimationLibrary.new()
	animations.add_animation(&"strike", LocomotionAnimation.in_place_animation(ATTACK_LIBRARY))
	animator.add_animation_library(&"body", animations)
	if not presentation_only:
		resources.damaged_by.connect(_on_damaged_by)
		skills.request_cast(ATTACK)


func _physics_process(delta: float) -> void:
	if resources.is_dead() or is_queued_for_deletion():
		return

	var target := _get_taunt_target(delta)
	if target == null:
		var attacker := _get_retaliation_target()
		if attacker != null:
			var visible := can_see(attacker)
			aim.select_target(attacker if visible else null)
			var stopping_distance := ATTACK_STOPPING_DISTANCE if visible else 0.0
			step_toward(attacker.get_actor_position(), delta, stopping_distance)
			return
	if target == null:
		target = nearest_visible_target(DEFENDER_TARGETS, DEFENDER_AGGRO_RANGE, 0.7, hitbox.global_position)
	var has_objective := is_instance_valid(objective) and objective.is_inside_tree() and objective.is_damageable()
	if target == null and _waypoint_index >= route.size() and has_objective and can_see(objective):
		target = objective
	aim.select_target(target)
	if target != null:
		step_toward(target.global_position, delta, ATTACK_STOPPING_DISTANCE)
	elif _waypoint_index < route.size():
		_follow_route(delta)
	elif has_objective and not route.is_empty():
		step_toward(route.back(), delta)
	else:
		step_toward(global_position, delta)


func taunt(target: CombatHitbox, duration: float) -> void:
	_taunt_target = target
	_taunt_time = duration


func taunt_time_remaining() -> float:
	return maxf(_taunt_time, 0.0) if is_instance_valid(_taunt_target) else 0.0


func _get_taunt_target(delta: float) -> CombatHitbox:
	_taunt_time -= delta
	if _taunt_time <= 0.0 or not is_instance_valid(_taunt_target) \
			or _taunt_target.is_queued_for_deletion() or not _taunt_target.is_damageable():
		_taunt_target = null
	return _taunt_target


func _on_damaged_by(source_id: int) -> void:
	if resources.is_dead():
		return
	for candidate: CombatHitbox in get_tree().get_nodes_in_group(CombatHitbox.GROUP):
		if is_instance_valid(candidate.resources) and candidate.resources.get_instance_id() == source_id \
				and not candidate.is_queued_for_deletion() and candidate.get_world_3d() == get_world_3d() \
				and candidate.can_be_hit_by(resources.get_instance_id(), resources.team):
			_retaliation_target = candidate
			return


func _get_retaliation_target() -> CombatHitbox:
	if not is_instance_valid(_retaliation_target) or not _retaliation_target.is_inside_tree() \
			or _retaliation_target.is_queued_for_deletion() or _retaliation_target.get_world_3d() != get_world_3d() \
			or not _retaliation_target.can_be_hit_by(resources.get_instance_id(), resources.team):
		_retaliation_target = null
	# Keep following the route when an attacker is on a level our strike cannot reach.
	if _retaliation_target != null \
			and absf(_retaliation_target.global_position.y - hitbox.global_position.y) > ATTACK.hitbox.height * 0.5:
		return null
	return _retaliation_target


func _follow_route(delta: float) -> void:
	var destination := route[_waypoint_index]
	step_toward(destination, delta)
	var remaining := destination - global_position
	if is_on_floor() and Vector2(remaining.x, remaining.z).length() <= WAYPOINT_RADIUS \
			and absf(remaining.y) <= WAYPOINT_HEIGHT_TOLERANCE:
		_waypoint_index += 1
		if _waypoint_index == route.size():
			reached_destination.emit()
			if not is_instance_valid(objective):
				queue_free()


func _on_died() -> void:
	queue_free()
