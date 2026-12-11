class_name MovementSpeedSkill
extends SkillDefinition

## Fraction of normal speed. Values above 1.0 hasten, and values below 1.0 slow.
@export_range(0.0, 3.0, 0.01, "or_greater") var speed_multiplier := 1.35
@export_range(0.0, 60.0, 0.01, "or_greater", "suffix:s") var duration := 5.0
@export_range(0.0, 100.0, 0.1, "or_greater") var restored_stamina := 0.0


func prepare_cast(caster: Node3D, resources: PlayerResources, _ground_point := Vector3.INF) -> Callable:
	if caster == null:
		return Callable()
	var movement := caster.get_node_or_null(^"MovementSpeed") as MovementSpeed
	if movement == null:
		return Callable()
	var source := StringName("skill_%d" % get_instance_id())
	return func() -> bool:
		if not is_instance_valid(movement) or not movement.is_inside_tree() \
				or not movement.set_modifier(source, speed_multiplier, duration):
			return false
		resources.restore_stamina(restored_stamina)
		return true
