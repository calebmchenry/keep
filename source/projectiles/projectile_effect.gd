class_name ProjectileEffect
extends Resource


## Override to resolve the effect at the projectile's impact position.
func apply(
	_projectile: Node3D, _hitbox: CombatHitbox, _source_id: int,
	_source_team := PlayerResources.Team.NEUTRAL
) -> void:
	pass
