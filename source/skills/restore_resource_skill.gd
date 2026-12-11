extends SkillDefinition

@export var restored_pool := PlayerResources.Pool.HEALTH
@export_range(0.0, 100.0, 0.1, "or_greater") var restored_amount := 0.0
## A positive range restores the selected ally. Zero restores the caster.
@export_range(0.0, 40.0, 0.1, "or_greater", "suffix:m") var ally_range := 0.0


func can_restore_ally(aim: ProjectileAim, target: CombatHitbox) -> bool:
	return ally_range > 0.0 and is_instance_valid(target) and target.is_inside_tree() \
		and not target.is_queued_for_deletion() and target.get_world_3d() == aim.get_world_3d() \
		and target.can_be_helped_by(aim.resources) \
		and aim.global_position.distance_squared_to(target.global_position) <= ally_range * ally_range \
		and aim.can_see(target)


func prepare_cast(caster: Node3D, resources: PlayerResources, ground_point := Vector3.INF) -> Callable:
	if ally_range <= 0.0:
		return super.prepare_cast(caster, resources, ground_point)
	var aim := caster.get_node_or_null(^"ProjectileAim") as ProjectileAim
	if aim == null:
		return Callable()
	var target := aim.selected_target
	if not can_restore_ally(aim, target):
		return Callable()
	return _restore_ally.bind(aim, weakref(target))


func _restore_ally(aim: ProjectileAim, target_ref: WeakRef) -> bool:
	var target := target_ref.get_ref() as CombatHitbox
	if not can_restore_ally(aim, target):
		return false
	apply(aim.get_parent_node_3d(), target.resources)
	return true


func apply(_caster: Node3D, resources: PlayerResources) -> void:
	resources.restore(restored_pool, restored_amount)
