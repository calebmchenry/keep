extends BasicEnemy

const LAVA_ROCK := preload("res://source/enemies/lava_rock_attack.tres")
const THROW_LIBRARY := preload("res://assets/characters/animations/magic_cast.fbx")


func _setup_attack() -> void:
	var animations := AnimationLibrary.new()
	var throw := LocomotionAnimation.in_place_animation(THROW_LIBRARY)
	# Use the throwing gesture and release the rock as the hand extends.
	throw.add_marker(&"cast_start", 49.0 / 30.0)
	throw.add_marker(&"cast_end", 72.0 / 30.0)
	animations.add_animation(&"throw", throw)
	animator.add_animation_library(&"body", animations)
	if not presentation_only:
		skills.request_cast(LAVA_ROCK)


func _physics_process(delta: float) -> void:
	if resources.is_dead() or is_queued_for_deletion():
		return

	var taunted := _get_taunt_target(delta)
	var target := taunted if taunted != null else _find_target()
	aim.select_target(target)
	if taunted != null:
		var stopping_distance := LAVA_ROCK.attack_range * 0.9 if can_see(taunted) else ATTACK_STOPPING_DISTANCE
		step_toward(taunted.global_position, delta, stopping_distance)
		return
	if target != null or _waypoint_index >= route.size():
		step_toward(global_position, delta)
	else:
		_follow_route(delta)


func _find_target() -> CombatHitbox:
	var reach := LAVA_ROCK.attack_range
	if is_instance_valid(objective) and objective.is_damageable() \
			and hitbox.global_position.distance_to(objective.global_position) <= reach and can_see(objective):
		return objective
	return nearest_visible_target(CombatHitbox.GROUP, reach, INF, hitbox.global_position, PlayerResources.Team.KEEP)
