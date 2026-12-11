extends GroundSkill

enum Travel { LEAP, DASH, BLINK }

@export var travel := Travel.LEAP
@export var impact: ProjectileDamage
@export_range(0.1, 40.0, 0.1, "suffix:m/s") var dash_speed := 22.0
@export_range(0.1, 1.0, 0.01, "suffix:s") var dash_duration := 0.30
@export_range(0.1, 3.0, 0.1, "suffix:m") var dash_radius := 1.15
@export_range(0.0, 100.0, 0.1, "or_greater") var dash_damage := 0.0
@export_range(0.1, 25.0, 0.1, "suffix:m/s") var knockback_speed := 12.0
@export_range(0.0, 10.0, 0.05, "suffix:s") var dash_stun_duration := 0.0


func get_ground_radius() -> float:
	return impact.blast_radius if impact != null else 0.0


func is_ground_point_valid(aim: ProjectileAim, point: Vector3) -> bool:
	if not super.is_ground_point_valid(aim, point):
		return false
	if travel == Travel.BLINK:
		var movement := aim.get_parent().get_node_or_null(^"SkillMovement") as PlayerSkillMovement
		return movement != null and movement.can_land_at(point)
	return true


func resolves_on_physics_tick() -> bool:
	return true


func prepare_cast(caster: Node3D, _resources: PlayerResources, point := Vector3.INF) -> Callable:
	var movement := caster.get_node_or_null(^"SkillMovement") as PlayerSkillMovement
	if movement == null or not movement.can_start():
		return Callable()
	if travel == Travel.DASH:
		var direction := movement.dash_direction()
		return movement.start_dash.bind(
			direction, dash_speed, dash_duration, dash_radius, knockback_speed, dash_stun_duration,
			dash_damage
		)
	var aim := caster.get_node_or_null(^"ProjectileAim") as ProjectileAim
	if aim == null:
		return Callable()
	return _move_to.bind(aim, movement, point)


func _move_to(aim: ProjectileAim, movement: PlayerSkillMovement, point: Vector3) -> bool:
	point = aim.resolve_ground_target(self, point).get("position", Vector3.INF)
	if not point.is_finite():
		return false
	if travel == Travel.LEAP:
		return movement.start_leap(point, impact)
	return movement.blink(point)
