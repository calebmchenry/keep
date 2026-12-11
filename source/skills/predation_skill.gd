extends "res://source/projectiles/projectile_skill.gd"

@export_range(0.1, 10.0, 0.1, "suffix:m") var radius := 4.0


func get_ground_range() -> float:
	return max_range - radius


func get_ground_radius() -> float:
	return radius


func _throw_at_ground(aim: ProjectileAim, point: Vector3) -> bool:
	for target in CombatHitbox.hostiles_in_radius(aim, point, radius, aim.resources):
		_shoot_target(aim, weakref(target), true)
	return true
