class_name LavaRockAttack
extends SkillDefinition

const ROCK_VISUAL := preload("res://source/projectiles/lava_rock.tscn")

@export_range(0.1, 40.0, 0.1, "suffix:m") var attack_range := 11.0
@export_range(0.1, 5.0, 0.05, "suffix:s") var flight_time := 1.35
@export var impact: ProjectileDamage


func prepare_cast(caster: Node3D, _resources: PlayerResources, _ground_point := Vector3.INF) -> Callable:
	var hurler := caster as CombatNpc
	if hurler == null or not hurler.is_on_floor() or impact == null:
		return Callable()
	var target := hurler.aim.selected_target
	if target == null:
		return Callable()
	return _throw_at.bind(hurler, weakref(target))


func _throw_at(hurler: CombatNpc, target_ref: WeakRef) -> bool:
	var target := target_ref.get_ref() as CombatHitbox
	if target == null or not target.is_inside_tree() or not target.is_damageable() \
			or hurler.hitbox.global_position.distance_to(target.global_position) > attack_range \
			or not hurler.can_see(target):
		return false
	var feet := target.actor.global_position if is_instance_valid(target.actor) else target.global_position
	var ray := PhysicsRayQueryParameters3D.create(
		feet + Vector3.UP * 0.3, feet + Vector3.DOWN * 5.0, ProjectileAim.WORLD_LAYER
	)
	var ground := hurler.aim.intersect_ground(ray)
	if ground.is_empty():
		return false
	var projectile := CombatProjectile.new()
	projectile.launch_at_ground(hurler.aim, ROCK_VISUAL, impact, ground.position, 15.0, flight_time)
	projectile.warn_at_impact(impact.blast_radius)
	return true
