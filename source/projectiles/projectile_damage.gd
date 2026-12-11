class_name ProjectileDamage
extends ProjectileEffect

const QUERY_BATCH_SIZE := 32

@export_range(0.0, 100.0, 0.1, "or_greater") var damage := 20.0
@export_range(0.0, 10.0, 0.1, "or_greater", "suffix:m") var blast_radius := 0.0
## Require an enemy impact and center the burst on that enemy's hitbox.
@export var blast_on_hit := false
## Zero lets the blast hit every enemy in range.
@export_range(0, 20, 1, "or_greater") var max_blast_targets := 0
## For marked ground attacks, actors can clear the circle even if a hitbox still overlaps it.
@export var check_actor_origin := false
@export_range(0.0, 1.0, 0.01) var cripple_multiplier := 1.0
@export_range(0.0, 20.0, 0.1, "suffix:s") var cripple_duration := 0.0
@export_range(0.0, 10.0, 0.05, "suffix:s") var stun_duration := 0.0


func apply(
	projectile: Node3D, hitbox: CombatHitbox, source_id: int,
	source_team := PlayerResources.Team.NEUTRAL
) -> void:
	if blast_radius <= 0.0:
		_hit_target(hitbox, source_id, source_team)
		return
	if blast_on_hit:
		if is_instance_valid(hitbox) and hitbox.can_be_hit_by(source_id, source_team):
			detonate(projectile, hitbox.global_position, source_id, source_team, hitbox)
		return
	detonate(projectile, projectile.global_position, source_id, source_team)


func _hit_target(hitbox: CombatHitbox, source_id: int, source_team: PlayerResources.Team) -> void:
	if not _damage_target(hitbox, source_id, source_team) or cripple_duration <= 0.0 \
			or not is_instance_valid(hitbox.actor):
		return
	var movement := hitbox.actor.get_node_or_null(^"MovementSpeed") as MovementSpeed
	if movement != null:
		var source := StringName("cripple_%d" % get_instance_id())
		movement.set_modifier(source, cripple_multiplier, cripple_duration)


func _damage_target(hitbox: CombatHitbox, source_id: int, source_team: PlayerResources.Team) -> bool:
	if not is_instance_valid(hitbox) or not hitbox.can_be_hit_by(source_id, source_team):
		return false
	var previous_health := hitbox.resources.health
	hitbox.resources.take_damage(damage, source_id)
	if hitbox.resources.health >= previous_health:
		return false
	if stun_duration > 0.0 and not hitbox.resources.is_dead() and is_instance_valid(hitbox.actor):
		var displacement := hitbox.actor.get_node_or_null(^"DisplacementReceiver") as DisplacementReceiver
		if displacement != null:
			displacement.stun(stun_duration)
		var skills := hitbox.actor.get_node_or_null(^"Skills") as PlayerSkills
		if skills != null:
			skills.lock_casting(stun_duration)
	return true


func detonate(
	origin: Node3D, point: Vector3, source_id: int, source_team: PlayerResources.Team,
	primary: CombatHitbox = null
) -> void:
	var sphere := SphereShape3D.new()
	sphere.radius = blast_radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform.origin = point
	query.collision_mask = CombatHitbox.LAYER
	query.collide_with_bodies = false
	query.collide_with_areas = true

	var space := origin.get_world_3d().direct_space_state
	var affected: Dictionary[int, bool] = {}
	var targets: Array[CombatHitbox] = []
	if primary != null:
		affected[primary.resources.get_instance_id()] = true
	var excluded: Array[RID] = []
	while true:
		var hits := space.intersect_shape(query, QUERY_BATCH_SIZE)
		for hit in hits:
			excluded.append(hit.rid)
			var hitbox := hit.collider as CombatHitbox
			if is_instance_valid(hitbox) and hitbox.can_be_hit_by(source_id, source_team):
				if check_actor_origin and is_instance_valid(hitbox.actor) \
						and point.distance_squared_to(hitbox.get_actor_position()) \
						> blast_radius * blast_radius:
					continue
				var resource_id := hitbox.resources.get_instance_id()
				if not affected.has(resource_id):
					affected[resource_id] = true
					targets.append(hitbox)
		if hits.size() < QUERY_BATCH_SIZE:
			break
		query.exclude = excluded
	var splash_limit := max_blast_targets - (1 if primary != null else 0)
	if max_blast_targets > 0 and targets.size() > splash_limit:
		targets.sort_custom(func(first: CombatHitbox, second: CombatHitbox) -> bool:
			var first_distance := point.distance_squared_to(first.global_position)
			return first_distance < point.distance_squared_to(second.global_position)
		)
		targets.resize(splash_limit)
	if primary != null:
		_hit_target(primary, source_id, source_team)
	for target in targets:
		_damage_target(target, source_id, source_team)
	_show_blast(origin.get_parent(), point)


func _show_blast(parent: Node, point: Vector3) -> void:
	var effects := parent.get_tree().get_first_node_in_group(&"coop_effects")
	if effects != null:
		effects.get_parent().present_blast(point, blast_radius)
	else:
		draw_blast(parent, point, blast_radius)


static func draw_blast(parent: Node, point: Vector3, radius: float) -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.88
	ring.outer_radius = 1.0
	ring.rings = 32
	ring.ring_segments = 8
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.42, 0.12, 0.95)
	ring.material = material
	var flash := MeshInstance3D.new()
	flash.mesh = ring
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(flash)
	flash.global_position = point + Vector3.UP * 0.08
	flash.scale = Vector3(0.25, 1.0, 0.25)
	var tween := flash.create_tween().set_parallel()
	tween.tween_property(flash, ^"scale", Vector3(radius, 1.0, radius), 0.26)
	tween.tween_property(material, ^"albedo_color:a", 0.0, 0.26).set_delay(0.08)
	tween.chain().tween_callback(flash.queue_free)
