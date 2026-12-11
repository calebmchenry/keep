extends SkillDefinition

@export var effect: ProjectileEffect
@export var flight_visual: PackedScene
@export_range(0.1, 80.0, 0.1, "suffix:m") var max_range := 28.0
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:m/s") var launch_speed := 19.0
@export_range(0.0, 50.0, 0.1, "or_greater", "suffix:m/s²") var gravity := 12.0
## Arrows expire at this time. Ground projectiles land at this time.
@export_range(0.05, 10.0, 0.01, "or_greater", "suffix:s") var flight_time := 1.25
@export var ground_collides_with_world := false
## Extra enemies the projectile can damage before reaching the aimed target.
@export_range(0, 20, 1, "or_greater") var max_pierces := 0


func is_target_in_range(aim: ProjectileAim, target: CombatHitbox) -> bool:
	return aim.global_position.distance_squared_to(target.global_position) <= max_range * max_range


func get_ground_range() -> float:
	return max_range


func get_ground_origin(aim: ProjectileAim) -> Vector3:
	return aim.global_position


func get_ground_radius() -> float:
	var damage := effect as ProjectileDamage
	return damage.blast_radius if damage != null else 0.0


func prepare_cast(caster: Node3D, _resources: PlayerResources, ground_point := Vector3.INF) -> Callable:
	var aim := caster.get_node_or_null(^"ProjectileAim") as ProjectileAim
	if aim == null:
		return Callable()
	if targeting == Targeting.GROUND:
		var point := ground_point if ground_point.is_finite() else aim.ground_point
		point = aim.resolve_ground_target(self, point).get("position", Vector3.INF)
		if not is_ground_point_valid(aim, point):
			return Callable()
		return _throw_at_ground.bind(aim, point)
	var target := aim.selected_target
	if target == null or not is_target_in_range(aim, target):
		return Callable()
	return _shoot_target.bind(aim, weakref(target))


func _shoot_target(aim: ProjectileAim, target_ref: WeakRef, only_hit_target := false) -> bool:
	var target := target_ref.get_ref() as CombatHitbox
	if target == null or not target.is_inside_tree() or not target.is_damageable():
		return false
	if not is_target_in_range(aim, target):
		return false
	var offset := target.global_position - aim.global_position
	var acceleration := Vector3.DOWN * gravity
	var velocity := -aim.global_basis.z.normalized() * launch_speed
	if not offset.is_zero_approx():
		velocity = BallisticAim.intercept(
			offset, target.get_aim_velocity(), acceleration, launch_speed, flight_time
		)
	if velocity.is_zero_approx():
		return false
	var pierces := 0 if only_hit_target else max_pierces
	var target_id := target.resources.get_instance_id() if only_hit_target or pierces > 0 else 0
	CombatProjectile.new().launch(
		aim, flight_visual, effect, velocity, acceleration, flight_time, Vector3.INF, target_id, pierces
	)
	return true


func _throw_at_ground(aim: ProjectileAim, point: Vector3) -> bool:
	CombatProjectile.new().launch_at_ground(
		aim, flight_visual, effect, point, gravity, flight_time, ground_collides_with_world
	)
	return true
