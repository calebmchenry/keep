class_name MeleeSkill
extends SkillDefinition

@export var hitbox: MeleeArc
## Temporarily show the collision volume at the moment the swing hits.
@export var show_debug_hitbox := false
@export_range(0.0, 100.0, 0.1, "or_greater") var damage := 20.0
## Relative to the caster. The marker supplies the swing's centre height and facing.
@export_node_path("Node3D") var origin_path: NodePath
@export var swing_animation: StringName


func get_cast_animation() -> StringName:
	return swing_animation if cast_animation.is_empty() else cast_animation


func is_target_in_range(aim: ProjectileAim, target: CombatHitbox) -> bool:
	var origin := _get_origin(aim.get_parent_node_3d())
	return origin != null and hitbox != null and _can_reach(origin, target)


func resolves_on_physics_tick() -> bool:
	return true


func prepare_cast(caster: Node3D, resources: PlayerResources, _ground_point := Vector3.INF) -> Callable:
	return _prepare_swing(caster, resources, auto_attack)


func prepare_free_swing(caster: Node3D, resources: PlayerResources) -> Callable:
	return _prepare_swing(caster, resources, false)


func _prepare_swing(caster: Node3D, resources: PlayerResources, require_target: bool) -> Callable:
	if caster == null or hitbox == null or not hitbox.is_configured():
		return Callable()
	var origin := _get_origin(caster)
	if origin == null:
		return Callable()
	if require_target:
		var aim := caster.get_node_or_null(^"ProjectileAim") as ProjectileAim
		var target := aim.selected_target if aim != null else null
		if not _can_reach(origin, target):
			return Callable()
		return _swing.bind(origin, resources, weakref(target))
	return _swing.bind(origin, resources)


func _get_origin(caster: Node3D) -> Node3D:
	return caster if origin_path.is_empty() else caster.get_node_or_null(origin_path) as Node3D


func _can_reach(origin: Node3D, target: CombatHitbox) -> bool:
	if not is_instance_valid(target) or not target.is_inside_tree() or not target.is_damageable():
		return false
	var offset := target.global_position - origin.global_position
	return absf(offset.y) <= hitbox.height * 0.5 and Vector2(offset.x, offset.z).length() <= hitbox.reach


func _swing(origin: Node3D, resources: PlayerResources, target_ref: WeakRef = null) -> bool:
	if hitbox == null or not is_instance_valid(origin) or not origin.is_inside_tree():
		return false
	var preferred := target_ref.get_ref() as CombatHitbox if target_ref != null else null
	if target_ref != null and not _can_reach(origin, preferred):
		return false
	var source_id := resources.get_instance_id()
	for target in hitbox.collect_targets(origin, resources, preferred, show_debug_hitbox):
		if is_instance_valid(target) and not target.is_queued_for_deletion():
			target.take_damage(damage, source_id)
	# A swing still completes and recovers when the arc is empty.
	return true
