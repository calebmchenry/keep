class_name CombatProjectile
extends Node3D

signal warning_started(point: Vector3, radius: float, remaining: float)

var presentation_scene: PackedScene
var _origin: Vector3
var _initial_velocity: Vector3
var _acceleration: Vector3
var _lifetime: float
var _elapsed := 0.0
var _effect: ProjectileEffect
var _source_id: int
var _source_team: PlayerResources.Team
var _target_id: int
var _remaining_pierces := 0
var _pierced_targets: Dictionary[int, bool] = {}
var _sweep: PhysicsRayQueryParameters3D
var _landing_point := Vector3.INF
var _impact_warning: GroundImpactWarning


func launch_at_ground(
	emitter: ProjectileAim, visual: PackedScene, effect: ProjectileEffect,
	point: Vector3, gravity: float, flight_time: float, collide_with_world := false
) -> void:
	var acceleration := Vector3.DOWN * gravity
	var velocity := (point - emitter.global_position) / flight_time - acceleration * (0.5 * flight_time)
	launch(emitter, visual, effect, velocity, acceleration, flight_time, point)
	if collide_with_world:
		_sweep = PhysicsRayQueryParameters3D.new()
		_sweep.collision_mask = ProjectileAim.WORLD_LAYER


func warn_at_impact(radius: float) -> void:
	if _landing_point.is_finite() and radius > 0.0:
		_impact_warning = GroundImpactWarning.create(self, _landing_point, radius)
		warning_started.emit(_landing_point, radius, _lifetime - _elapsed)


func launch(
	emitter: ProjectileAim, visual: PackedScene, effect: ProjectileEffect,
	initial_velocity: Vector3, acceleration: Vector3, lifetime: float,
	landing_point := Vector3.INF, target_id := 0, max_pierces := 0
) -> void:
	_origin = emitter.global_position
	_initial_velocity = initial_velocity
	_acceleration = acceleration
	_lifetime = lifetime
	_effect = effect
	_source_id = emitter.resources.get_instance_id()
	_source_team = emitter.resources.team
	_target_id = target_id
	_remaining_pierces = max_pierces
	_landing_point = landing_point
	if not landing_point.is_finite():
		_sweep = PhysicsRayQueryParameters3D.new()
		_sweep.collision_mask = ProjectileAim.WORLD_LAYER | CombatHitbox.LAYER
		_sweep.collide_with_areas = true
		_sweep.hit_from_inside = true
		var exclusions: Array[RID] = []
		for hitbox: CombatHitbox in emitter.get_tree().get_nodes_in_group(CombatHitbox.GROUP):
			if hitbox.resources == emitter.resources:
				exclusions.append(hitbox.get_rid())
		_sweep.exclude = exclusions
	presentation_scene = visual
	if visual != null:
		add_child(visual.instantiate())
	# Tick after character movement and keep flying independently of the caster.
	process_physics_priority = 10
	top_level = true
	var world := emitter.get_tree().get_first_node_in_group(&"coop_effects")
	if world == null:
		world = emitter.get_tree().current_scene
	if world == null:
		world = emitter.get_tree().root
	world.add_child(self)
	global_position = _origin
	_face_velocity(initial_velocity)


func flight_progress() -> float:
	return _elapsed / maxf(_lifetime, 0.01)


func _physics_process(delta: float) -> void:
	_elapsed = minf(_elapsed + delta, _lifetime)
	if _impact_warning != null:
		_impact_warning.set_progress(_elapsed / _lifetime)
	var next := _origin + _initial_velocity * _elapsed + _acceleration * (0.5 * _elapsed * _elapsed)
	if _sweep != null and not global_position.is_equal_approx(next):
		var hit := _sweep_to(next)
		if not hit.is_empty():
			global_position = hit.position
			_impact(hit.collider as CombatHitbox)
			return
	global_position = next
	_face_velocity(_initial_velocity + _acceleration * _elapsed)
	if _elapsed >= _lifetime:
		if _landing_point.is_finite():
			global_position = _landing_point
			_impact(null)
		else:
			queue_free()


func _sweep_to(next: Vector3) -> Dictionary:
	_sweep.from = global_position
	_sweep.to = next
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(_sweep)
	while not hit.is_empty():
		var hitbox := hit.collider as CombatHitbox
		if hitbox == null:
			return hit
		if hitbox.can_be_hit_by(_source_id, _source_team):
			var hit_id := hitbox.resources.get_instance_id()
			if _target_id == 0 or hit_id == _target_id:
				return hit
			if _remaining_pierces > 0 and not _pierced_targets.has(hit_id):
				_remaining_pierces -= 1
				_pierced_targets[hit_id] = true
				global_position = hit.position
				if _effect != null:
					_effect.apply(self, hitbox, _source_id, _source_team)
		# Keep sweeping the same segment past this hitbox, including overlapping ones.
		var exclusions := _sweep.exclude
		exclusions.append(hit.rid)
		_sweep.exclude = exclusions
		hit = space.intersect_ray(_sweep)
	return hit


func _face_velocity(velocity: Vector3) -> void:
	if velocity.is_zero_approx():
		return
	var direction := velocity.normalized()
	var up := Vector3.FORWARD if absf(direction.y) > 0.99 else Vector3.UP
	look_at(global_position + direction, up)


func _impact(hitbox: CombatHitbox) -> void:
	if _effect != null:
		_effect.apply(self, hitbox, _source_id, _source_team)
	queue_free()
