class_name CombatHitbox
extends Area3D

const GROUP := &"combat_hitboxes"
const LAYER := 4

@export var display_name := "Target"
@export var resources: PlayerResources
@export var actor: CharacterBody3D

var query_enabled := true
# Negative components indicate an authoritative or solo actor.
var presented_conditions := -Vector3.ONE


static func hostiles_in_radius(
	origin: Node3D, center: Vector3, radius: float, source: PlayerResources
) -> Array[CombatHitbox]:
	var targets: Array[CombatHitbox] = []
	var seen: Dictionary[PlayerResources, bool] = {}
	var source_id := source.get_instance_id()
	var world := origin.get_world_3d()
	for hitbox: CombatHitbox in origin.get_tree().get_nodes_in_group(GROUP):
		if hitbox.is_queued_for_deletion() or hitbox.get_world_3d() != world \
				or not hitbox.can_be_hit_by(source_id, source.team) or seen.has(hitbox.resources):
			continue
		if hitbox.get_actor_position().distance_squared_to(center) <= radius * radius:
			seen[hitbox.resources] = true
			targets.append(hitbox)
	return targets


func _ready() -> void:
	if query_enabled:
		add_to_group(GROUP)
	monitoring = false
	monitorable = true
	collision_mask = 0
	if is_instance_valid(resources):
		resources.health_changed.connect(_on_health_changed)
		if not resources.is_node_ready():
			resources.ready.connect(_sync_collision_layer, CONNECT_ONE_SHOT)
	collision_layer = LAYER if query_enabled and is_damageable() else 0


func is_damageable() -> bool:
	return is_instance_valid(resources) and not resources.is_dead()


func can_be_hit_by(source_id: int, source_team: PlayerResources.Team) -> bool:
	return is_damageable() and resources.is_hostile_to(source_id, source_team)


func can_be_helped_by(source: PlayerResources) -> bool:
	return is_damageable() and resources != source \
		and source.team != PlayerResources.Team.NEUTRAL and resources.team == source.team


func current_conditions() -> Vector3:
	if presented_conditions.x >= 0.0:
		return presented_conditions
	var displacement := actor.get_node_or_null("DisplacementReceiver") as DisplacementReceiver if is_instance_valid(actor) else null
	var speed := actor.get_node_or_null("MovementSpeed") as MovementSpeed if is_instance_valid(actor) else null
	var taunt_time := 0.0
	if is_instance_valid(actor) and actor.has_method("taunt_time_remaining"):
		taunt_time = actor.call("taunt_time_remaining")
	return Vector3(
		displacement.stun_time_remaining() if displacement != null else 0.0,
		speed.slow_time_remaining() if speed != null else 0.0,
		taunt_time
	)


func get_aim_velocity() -> Vector3:
	return actor.get_real_velocity() if is_instance_valid(actor) else Vector3.ZERO


func get_actor_position() -> Vector3:
	return actor.global_position if is_instance_valid(actor) else global_position


func _on_health_changed(_current: float, _maximum: float) -> void:
	_sync_collision_layer()


func _sync_collision_layer() -> void:
	set_deferred(&"collision_layer", LAYER if query_enabled and is_damageable() else 0)
