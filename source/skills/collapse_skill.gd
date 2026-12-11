extends GroundSkill

@export_range(0.1, 10.0, 0.1, "suffix:m") var radius := 4.0
@export_range(0.1, 30.0, 0.1, "suffix:m/s") var pull_speed := 14.0
@export_range(0.05, 2.0, 0.05, "suffix:s") var pull_duration := 0.4
@export_range(0.1, 10.0, 0.1, "suffix:s") var stun_duration := 1.0


func get_ground_radius() -> float:
	return radius


func prepare_cast(caster: Node3D, resources: PlayerResources, point := Vector3.INF) -> Callable:
	return _pull_toward.bind(caster, resources, point) if point.is_finite() else Callable()


func _pull_toward(caster: Node3D, resources: PlayerResources, point: Vector3) -> bool:
	var pull := DisplacementEffect.new()
	pull.restrict_to_hostiles_of(resources)
	pull.direction = DisplacementEffect.Direction.INWARD
	pull.horizontal_only = true
	pull.ramp_up_from_center = true
	pull.radius = radius
	pull.strength = pull_speed
	pull.stun_delay = pull_duration
	pull.stun_duration = stun_duration
	caster.get_parent().add_child(pull)
	pull.global_position = point
	return true
