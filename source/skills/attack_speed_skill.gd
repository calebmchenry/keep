class_name AttackSpeedSkill
extends SkillDefinition

## Fraction of normal attack speed. Above 1.0 hastens and below 1.0 slows.
@export_range(0.01, 3.0, 0.01, "or_greater") var speed_multiplier := 1.35
@export_range(0.0, 60.0, 0.01, "or_greater", "suffix:s") var duration := 5.0


func prepare_cast(caster: Node3D, _resources: PlayerResources, _ground_point := Vector3.INF) -> Callable:
	if caster == null:
		return Callable()
	var skills := caster.get_node_or_null(^"Skills") as PlayerSkills
	if skills == null:
		return Callable()
	var source := StringName("skill_%d" % get_instance_id())
	return func() -> bool:
		return is_instance_valid(skills) and skills.is_inside_tree() \
			and skills.set_attack_speed_modifier(source, speed_multiplier, duration)
