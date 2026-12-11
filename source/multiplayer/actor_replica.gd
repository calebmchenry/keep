class_name CoopActorReplica
extends Node

# The same rig and authored clips are initialized by the player and NPC scenes.
var body: CharacterBody3D
var _position: Vector3
var _heading := 0.0
var _visual_heading := 0.0
var _last_tick := -1
var _animation_tick := -1


func _ready() -> void:
	body = get_parent()
	_position = body.global_position
	_heading = _get_heading()
	if body is KeepPlayer:
		_visual_heading = body.visual.rotation.y


func accept_pose(tick: int, pose: Array, snap := false) -> void:
	if tick <= _last_tick:
		return
	_last_tick = tick
	_position = pose[1]
	_heading = pose[2]
	_visual_heading = pose[3]
	apply_animation(tick, pose[4], pose[5], pose[7])
	var pools: PlayerResources = body.resources
	pools.apply_presented_pools(pose[6], pools.stamina, pools.spirit)
	var hitbox: CombatHitbox = body.hitbox if body is CombatNpc else body.get_node("CombatHitbox")
	hitbox.presented_conditions = pose[8]
	if snap or body.global_position.distance_squared_to(_position) > 25.0:
		body.global_position = _position


func apply_animation(tick: int, animation: StringName, time: float, speed: float) -> void:
	if tick < _animation_tick or animation.is_empty():
		return
	var animator: AnimationPlayer = body.animator
	if not animator.has_animation(animation):
		return
	_animation_tick = tick
	if animator.current_animation != animation:
		animator.play(animation, 0.06)
		animator.seek(time, true, true)
	elif absf(animator.current_animation_position - time) > 0.085 or speed == 0.0:
		animator.seek(time, true, true)
	animator.speed_scale = speed


func _process(delta: float) -> void:
	var weight := 1.0 - exp(-19.0 * delta)
	body.global_position = body.global_position.lerp(_position, weight)
	if body is KeepPlayer:
		if body.control_role != KeepPlayer.ControlRole.LOCAL_VIEW:
			body.facing.rotation.y = lerp_angle(body.facing.rotation.y, _heading, weight)
		body.visual.rotation.y = lerp_angle(body.visual.rotation.y, _visual_heading, weight)
	else:
		body.global_rotation.y = lerp_angle(body.global_rotation.y, _heading, weight)


func _get_heading() -> float:
	if body is KeepPlayer:
		return body.facing.rotation.y
	return body.global_rotation.y
