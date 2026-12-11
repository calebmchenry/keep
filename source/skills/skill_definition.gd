class_name SkillDefinition
extends Resource

enum Targeting { DEFAULT, GROUND }

@export var display_name := "Skill"
@export_multiline var description := ""
@export var icon: Texture2D
@export var cost_pool := PlayerResources.Pool.SPIRIT
@export_range(0.0, 100.0, 0.1, "or_greater") var cost := 0.0
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:s") var cast_time := 0.0
@export_range(0.0, 60.0, 0.01, "or_greater", "suffix:s") var cooldown := 0.0
@export_range(0.0, 2.0, 0.01, "or_greater", "suffix:s") var after_cast := 0.15
@export var auto_attack := false
@export var targeting := Targeting.DEFAULT
## Optional AnimationPlayer clip played over activation and recovery.
@export var cast_animation: StringName


func get_cast_animation() -> StringName:
	return cast_animation


func is_target_in_range(_aim: ProjectileAim, _target: CombatHitbox) -> bool:
	return true


func get_ground_range() -> float:
	return INF


func get_ground_origin(aim: ProjectileAim) -> Vector3:
	return aim.get_parent_node_3d().global_position


func is_ground_point_in_range(aim: ProjectileAim, point: Vector3) -> bool:
	if not point.is_finite():
		return false
	var distance := get_ground_origin(aim).distance_to(point)
	var reach := get_ground_range()
	return distance <= reach or is_equal_approx(distance, reach)


func is_ground_point_valid(aim: ProjectileAim, point: Vector3) -> bool:
	return is_ground_point_in_range(aim, point)


func get_ground_radius() -> float:
	return 0.0


## Opt in for effects that query the physics world, including instant casts.
func resolves_on_physics_tick() -> bool:
	return false


## Capture any cast inputs before spending resources. The returned effect reports success.
func prepare_cast(caster: Node3D, resources: PlayerResources, _ground_point := Vector3.INF) -> Callable:
	return func() -> bool:
		apply(caster, resources)
		return true


## Override to apply the effect once the cast completes.
func apply(_caster: Node3D, _resources: PlayerResources) -> void:
	pass
