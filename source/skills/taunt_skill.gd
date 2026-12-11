extends SkillDefinition

@export_range(0.1, 20.0, 0.1, "suffix:m") var radius := 8.0
@export_range(0.1, 20.0, 0.1, "suffix:s") var duration := 5.0


func apply(caster: Node3D, resources: PlayerResources) -> void:
	var hitbox := caster.get_node(^"CombatHitbox") as CombatHitbox
	for nearby in CombatHitbox.hostiles_in_radius(caster, caster.global_position, radius, resources):
		var enemy := nearby.actor as BasicEnemy
		if enemy != null:
			enemy.taunt(hitbox, duration)
