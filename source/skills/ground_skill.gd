class_name GroundSkill
extends SkillDefinition

@export_range(0.1, 40.0, 0.1, "suffix:m") var ground_range := 12.0


func get_ground_range() -> float:
	return ground_range
