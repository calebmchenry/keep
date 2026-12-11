class_name CoopReplication
extends Node

enum Actor { PLAYER, DEFENDER, SHAMBLER, HURLER }
enum Event { SPAWN, RETIRE, PROJECTILE, END_PROJECTILE, WARNING, POPUP, BLAST, SHOP, REJECTED, CAST_RELEASED, ANIMATION_EDGE }
enum Snapshot { ACTORS, EFFECTS, WORLD, OWNER }

const REPLICA := preload("res://source/multiplayer/actor_replica.tscn")
const BALLISTICS := [
	preload("res://source/projectiles/arrow.tscn"),
	preload("res://source/projectiles/firebomb.tscn"),
	preload("res://source/projectiles/magic_bolt.tscn"),
	preload("res://source/projectiles/lava_rock.tscn"),
]
const MAX_POSES_PER_PACKET := 8
const SNAPSHOT_INTERVAL := 3

var session: CoopSession
var match_node: Node
var effects: Node3D
var actors: Dictionary[int, CharacterBody3D] = {}
var hitboxes: Dictionary[int, CombatHitbox] = {}
var _projectiles: Dictionary[int, Node3D] = {}
var _projectile_goals: Dictionary[int, Array] = {}
var _warning_clocks: Dictionary[int, Array] = {}
var _actor_ids: Dictionary[CombatHitbox, int] = {}
var _serial := 0
var _effect_serial := 0
var _tick := 0


func register_actor(body: CharacterBody3D, kind: Actor, detail: Variant, owner := 0) -> int:
	_serial += 1
	var id := _serial
	_index_actor(id, body)
	body.tree_exiting.connect(_retire.bind(id), CONNECT_ONE_SHOT)
	body.skills.cast_started.connect(_broadcast_animation.bind(id))
	body.skills.cast_completed.connect(_broadcast_animation.bind(id))
	body.skills.cast_interrupted.connect(_broadcast_animation.bind(id))
	var numbers := body.get_node_or_null("CombatNumbers")
	if numbers != null:
		numbers.popup_presented.connect(_broadcast_popup)
	session.send_event(0, Event.SPAWN, [id, kind, detail, owner, _tick, _pose(id, body)])
	return id


func id_for_target(hitbox: CombatHitbox) -> int:
	return _actor_ids.get(hitbox, 0) if is_instance_valid(hitbox) else 0


func _index_actor(id: int, body: CharacterBody3D) -> void:
	actors[id] = body
	var hitbox: CombatHitbox = body.hitbox if body is CombatNpc else body.get_node("CombatHitbox")
	hitboxes[id] = hitbox
	_actor_ids[hitbox] = id


func _retire(id: int) -> void:
	_forget_actor(id)
	session.send_event(0, Event.RETIRE, [id])


func _forget_actor(id: int) -> void:
	_actor_ids.erase(hitboxes.get(id))
	hitboxes.erase(id)
	actors.erase(id)


func watch_effect(node: Node) -> void:
	var projectile := node as CombatProjectile
	if projectile == null or projectile.presentation_scene == null:
		return
	var visual := BALLISTICS.find(projectile.presentation_scene)
	if visual == -1:
		return
	_effect_serial += 1
	var id := _effect_serial
	_projectiles[id] = projectile
	projectile.tree_exiting.connect(_end_projectile.bind(id), CONNECT_ONE_SHOT)
	projectile.warning_started.connect(_broadcast_warning.bind(id))
	# Launch sets its transform after attaching the node.
	_broadcast_projectile.call_deferred(id, visual)


func _broadcast_projectile(id: int, visual: int) -> void:
	if _projectiles.has(id):
		var projectile: CombatProjectile = _projectiles[id]
		session.send_event(0, Event.PROJECTILE, [id, visual, projectile.global_transform])
		if _warning_clocks.has(id):
			session.send_event(0, Event.WARNING, _warning_clocks[id])


func _broadcast_warning(point: Vector3, radius: float, remaining: float, id: int) -> void:
	_warning_clocks[id] = [id, point, radius, remaining]


func _end_projectile(id: int) -> void:
	_projectiles.erase(id)
	_warning_clocks.erase(id)
	session.send_event(0, Event.END_PROJECTILE, [id])


func _broadcast_animation(_skill: SkillDefinition, id: int) -> void:
	var animator: AnimationPlayer = actors[id].animator
	var animation := animator.assigned_animation
	if not animation.is_empty():
		session.send_event(0, Event.ANIMATION_EDGE, [id, _tick, animation,
			animator.current_animation_position, animator.get_playing_speed()])


func _broadcast_popup(point: Vector3, message: String, kind: int, lane: Vector2) -> void:
	session.send_event(0, Event.POPUP, [point, message, kind, lane])


func advance(world_state: Array, owner_states: Dictionary) -> void:
	_tick += 1
	if _tick % SNAPSHOT_INTERVAL != 0:
		return
	var packet: Array = []
	for id in actors:
		var body: CharacterBody3D = actors[id]
		if not body.is_queued_for_deletion():
			packet.append(_pose(id, body))
		if packet.size() == MAX_POSES_PER_PACKET:
			session.send_snapshot(Snapshot.ACTORS, _tick, packet)
			packet = []
	if not packet.is_empty():
		session.send_snapshot(Snapshot.ACTORS, _tick, packet)

	packet = []
	for id in _projectiles:
		var projectile := _projectiles[id] as CombatProjectile
		packet.append([id, projectile.global_transform, projectile.flight_progress()])
		if packet.size() == MAX_POSES_PER_PACKET:
			session.send_snapshot(Snapshot.EFFECTS, _tick, packet)
			packet = []
	if not packet.is_empty():
		session.send_snapshot(Snapshot.EFFECTS, _tick, packet)
	session.send_snapshot(Snapshot.WORLD, _tick, world_state)
	for owner in owner_states:
		session.send_snapshot(Snapshot.OWNER, _tick, owner_states[owner], owner)


func _pose(id: int, body: CharacterBody3D) -> Array:
	var animator: AnimationPlayer = body.animator
	var animation := animator.assigned_animation
	var time := animator.current_animation_position if not animation.is_empty() else 0.0
	var heading: float = body.facing.rotation.y if body is KeepPlayer else body.global_rotation.y
	var visual: float = body.visual.rotation.y if body is KeepPlayer else 0.0
	return [id, body.global_position, heading, visual, animation, time, body.resources.health,
		animator.get_playing_speed(), hitboxes[id].current_conditions()]


func receive_event(kind: int, data: Array) -> void:
	var id: int = data[0] if kind in [Event.SPAWN, Event.RETIRE, Event.PROJECTILE, Event.END_PROJECTILE, Event.WARNING] else 0
	match kind:
		Event.SPAWN:
			var body: CharacterBody3D = match_node.create_replica(data[1], data[2], data[3], id, data[5][1])
			_index_actor(id, body)
			var replica := REPLICA.instantiate() as CoopActorReplica
			body.add_child(replica)
			replica.accept_pose(data[4], data[5], true)
		Event.RETIRE:
			if actors.has(id):
				if is_instance_valid(actors[id]):
					actors[id].queue_free()
				_forget_actor(id)
		Event.PROJECTILE:
			var visual: Node3D = BALLISTICS[data[1]].instantiate()
			effects.add_child(visual)
			visual.global_transform = data[2]
			_projectiles[id] = visual
		Event.END_PROJECTILE:
			if _projectiles.has(id):
				_projectiles[id].queue_free()
				_projectiles.erase(id)
				_projectile_goals.erase(id)
				_warning_clocks.erase(id)
		Event.WARNING:
			if _projectiles.has(id):
				_warning_clocks[id] = [data[1], data[2], data[3], 0.0, null]
		Event.ANIMATION_EDGE:
			var body: CharacterBody3D = actors.get(data[0])
			if is_instance_valid(body):
				var replica := body.get_node("PoseReplica") as CoopActorReplica
				replica.apply_animation(data[1], data[2], data[3], data[4])
		Event.POPUP:
			preload("res://source/combat_numbers.gd")._spawn_popup(effects, data[0], data[1], data[2], data[3])
		Event.BLAST:
			preload("res://source/projectiles/projectile_damage.gd").draw_blast(effects, data[0], data[1])


func apply_pose_snapshot(kind: int, tick: int, data: Array) -> void:
	for pose in data:
		var id: int = pose[0]
		if kind == Snapshot.ACTORS and actors.has(id):
			var replica := actors[id].get_node("PoseReplica") as CoopActorReplica
			replica.accept_pose(tick, pose)
		elif kind == Snapshot.EFFECTS and _projectiles.has(id):
			if not _projectile_goals.has(id) or tick > _projectile_goals[id][0]:
				_projectile_goals[id] = [tick, pose[1]]
				if _warning_clocks.has(id):
					var warning: Array = _warning_clocks[id]
					warning[3] = maxf(warning[3], warning[2] * float(pose[2]))


func _process(delta: float) -> void:
	if match_node.authoritative:
		return
	var weight := 1.0 - exp(-26.0 * delta)
	for id in _projectile_goals:
		var visual := _projectiles[id]
		visual.global_transform = visual.global_transform.interpolate_with(_projectile_goals[id][1], weight)


func _physics_process(delta: float) -> void:
	if match_node.authoritative:
		return
	for id in _warning_clocks:
		var warning: Array = _warning_clocks[id]
		if warning[4] == null:
			warning[4] = GroundImpactWarning.create(_projectiles[id], warning[0], warning[1])
		warning[3] = minf(warning[3] + delta, warning[2])
		warning[4].set_progress(warning[3] / maxf(warning[2], 0.01))
