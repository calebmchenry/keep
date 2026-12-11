class_name CoopMatch
extends Node3D

enum Action { ENABLE_INPUT, DISABLE_INPUT, TARGET, JUMP, DODGE, CAST, INTERACT, BUY, CLOSE_SHOP }

const ARENA := preload("res://keep_demo.tscn")
const PLAYER := preload("res://source/player.tscn")
const SHAMBLER := preload("res://source/enemies/basic_enemy.tscn")
const HURLER := preload("res://source/enemies/magma_hurler.tscn")
const INPUT_EXPIRY_MS := 350
const ACTIONS_PER_TICK := 24
const SPAWN_OFFSETS := [Vector3.ZERO, Vector3(1.6, 0, 0), Vector3(-1.6, 0, 0),
	Vector3(0.8, 0, -1.6), Vector3(-0.8, 0, -1.6)]


class Seat:
	var player: KeepPlayer
	var progression: SkillProgression
	var life := 0
	var epoch := 0
	var enabled := false
	var action_sequence := 0
	var motion_sequence := 0
	var last_motion := 0
	var motion: Array = []
	var actions: Array = []
	var respawn_at := 0.0
	var shop_open := false


var session: CoopSession
var authoritative := false
var started := false
# Internal proof scenario used by the integration driver.
var combat_pilot := false
var arena: Node3D
var replication := CoopReplication.new()
var _seats: Dictionary[int, Seat] = {}
var _source_seats: Dictionary[int, int] = {}
var _spawn_transform: Transform3D
var _pitch_offset: float
var _clock := 0.0
var _respawn_delay: float
var _world_tick := -1
var _owner_tick := -1
var _settle_pending := false
var _view: CoopPlayerView
var _spawner: Node3D
var _ward: Node3D
var _vendor: NpcInteraction
var _healer: NpcInteraction
var _king: CastleDefender
var _status: Label
var _objective_status: Label


func prepare() -> bool:
	arena = ARENA.instantiate() as Node3D
	if arena == null:
		return false
	var solo_spawn: Marker3D = arena.get_node("PlayerSpawn")
	_spawn_transform = solo_spawn.transform
	_pitch_offset = solo_spawn.camera_pitch_offset
	_respawn_delay = solo_spawn.get_node("RespawnTimer").wait_time
	solo_spawn.free()
	_spawner = arena.get_node("EnemySpawner")
	_spawner.presentation_only = not authoritative
	_spawner.start_automatically = false
	_ward = arena.get_node("RevivalWard")
	_ward.presentation_only = not authoritative
	_ward.start_automatically = false
	_vendor = arena.get_node("SkillVendor")
	_healer = arena.get_node("Defenders/Healer/WaveInteraction")
	_king = arena.get_node("Defenders/King")
	if not authoritative:
		for defender: CastleDefender in arena.get_node("Defenders").get_children():
			defender.configure_replica()

	# Role selection happens before any of the arena's _ready methods.
	arena.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(arena)
	_status = _spawner.get_node("SpawnStatus/WaveStatus")
	_objective_status = Label.new()
	_status.get_parent().add_child(_objective_status)
	_objective_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_objective_status.offset_left = -230.0
	_objective_status.offset_right = -16.0
	_objective_status.offset_top = 31.0
	_objective_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_objective_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objective_status.add_theme_color_override(&"font_outline_color", Color("13161e"))
	_objective_status.add_theme_constant_override(&"outline_size", 7)
	_objective_status.hide()
	replication.session = session
	replication.match_node = self
	replication.effects = $Effects
	add_child(replication)
	if authoritative:
		$Effects.add_to_group(&"coop_effects")
		$Effects.child_entered_tree.connect(replication.watch_effect)
		_spawner.enemy_spawned.connect(_register_enemy)
		_spawner.enemy_killed.connect(_award_gold)
		_spawner.all_waves_cleared.connect(_queue_result)
		_king.resources.died.connect(_queue_result)
	return true


func begin() -> void:
	started = true
	arena.process_mode = Node.PROCESS_MODE_INHERIT
	if not authoritative:
		return
	for defender: CastleDefender in arena.get_node("Defenders").get_children():
		replication.register_actor(defender, CoopReplication.Actor.DEFENDER, String(defender.name))
	for peer_id in session.roster:
		_seats[peer_id] = Seat.new()
		_spawn_player(peer_id)
	if combat_pilot:
		_spawn_pilot_enemy.call_deferred()
	else:
		_spawner.start_campaign()
		_ward.start_schedule()


func _spawn_pilot_enemy() -> void:
	var enemy := SHAMBLER.instantiate() as BasicEnemy
	enemy.position = _spawn_transform.origin + Vector3(0.0, 0.0, 3.4)
	arena.add_child(enemy)
	_register_enemy(enemy)


func _spawn_player(peer_id: int) -> void:
	var seat := _seats[peer_id]
	var entry: Dictionary = session.roster[peer_id]
	var player := PLAYER.instantiate() as KeepPlayer
	player.name = "Player%d" % entry.seat
	player.control_role = KeepPlayer.ControlRole.HOST_BODY
	player.character_class = entry["class"]
	player.progression = seat.progression
	player.position = _spawn_transform.origin + SPAWN_OFFSETS[entry.seat - 1]
	(player.get_node("Facing") as Node3D).rotation.y = _spawn_transform.basis.get_euler().y
	arena.add_child(player, true)
	seat.player = player
	seat.progression = player.progression
	seat.enabled = false
	seat.epoch = 0
	seat.action_sequence = 0
	seat.motion_sequence = 0
	seat.actions.clear()
	seat.motion.clear()
	seat.respawn_at = 0.0
	seat.life = replication.register_actor(player, CoopReplication.Actor.PLAYER, entry["class"], peer_id)
	_add_nameplate(player, entry.seat)
	_source_seats[player.resources.get_instance_id()] = peer_id
	player.resources.died.connect(_on_player_died.bind(peer_id), CONNECT_ONE_SHOT)
	player.skills.cast_rejected.connect(_send_rejection.bind(peer_id))
	player.skills.cast_completed.connect(_send_cast_release.bind(peer_id))
	if peer_id == 1:
		var proxy := _create_player_replica(entry["class"], peer_id, seat.life, player.global_position)
		proxy.visual.hide()
		_view.follow = player


func _create_player_replica(character_class: int, owner: int, life: int, point: Vector3) -> KeepPlayer:
	var player := PLAYER.instantiate() as KeepPlayer
	var local := owner == session.local_peer_id()
	player.control_role = KeepPlayer.ControlRole.LOCAL_VIEW if local else KeepPlayer.ControlRole.REPLICA
	player.character_class = character_class
	player.position = point
	player.get_node("Facing").rotation.y = _spawn_transform.basis.get_euler().y
	player.get_node("CameraYaw").rotation.y = _spawn_transform.basis.get_euler().y
	player.camera_pitch.rotation.x += _pitch_offset
	if local and is_instance_valid(_view):
		_view.process_mode = Node.PROCESS_MODE_DISABLED
		_view.body.set_process_unhandled_input(false)
		_view.body.aim.set_process_unhandled_input(false)
		_view.body.camera.current = false
		if authoritative:
			_view.body.queue_free()
		_view.queue_free()
	arena.add_child(player)
	if local:
		_view = CoopPlayerView.new()
		_view.session = session
		_view.body = player
		_view.life = life
		_view.replication = replication
		add_child(_view)
	else:
		_add_nameplate(player, session.roster[owner].seat)
	return player


func _add_nameplate(player: KeepPlayer, seat: int) -> void:
	if seat == session.roster[session.local_peer_id()].seat:
		return
	var label := Label3D.new()
	label.text = "Host" if seat == 1 else "Player %d" % seat
	label.position.y = 2.22
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 32
	label.outline_size = 8
	label.pixel_size = 0.007
	label.modulate = KeepPlayer.CLASS_COLORS[player.character_class].lightened(0.45)
	player.add_child(label)


func create_replica(kind: int, detail: Variant, owner: int, id: int, point: Vector3) -> CharacterBody3D:
	match kind:
		CoopReplication.Actor.PLAYER:
			return _create_player_replica(detail, owner, id, point)
		CoopReplication.Actor.DEFENDER:
			return arena.get_node("Defenders").get_node(NodePath(detail))
	var scene := HURLER if kind == CoopReplication.Actor.HURLER else SHAMBLER
	var enemy := scene.instantiate() as BasicEnemy
	enemy.configure_replica()
	enemy.position = point
	arena.add_child(enemy)
	return enemy


func _register_enemy(enemy: BasicEnemy) -> void:
	var kind := CoopReplication.Actor.HURLER if enemy.scene_file_path == HURLER.resource_path else CoopReplication.Actor.SHAMBLER
	replication.register_actor(enemy, kind, "")


func remove_seat(peer_id: int) -> void:
	if not _seats.has(peer_id):
		return
	var seat := _seats[peer_id]
	_clear_input(seat)
	seat.player.queue_free()
	_seats.erase(peer_id)


func accept_motion(peer_id: int, life: int, epoch: int, sequence: int,
		movement: Vector2, yaw: float, mode: int, steering: bool) -> void:
	var seat: Seat = _seats.get(peer_id)
	if seat == null or life != seat.life or not seat.enabled or seat.epoch != epoch or sequence <= seat.motion_sequence:
		return
	if not movement.is_finite() or not is_finite(yaw) or mode < 0 or mode > 2:
		return
	seat.motion_sequence = sequence
	seat.last_motion = Time.get_ticks_msec()
	seat.motion = [movement.limit_length(), wrapf(yaw, -PI, PI), mode, steering]


func accept_action(peer_id: int, life: int, epoch: int, sequence: int, action: int, value: int, point: Vector3) -> void:
	var seat: Seat = _seats.get(peer_id)
	if seat == null or seat.life != life or sequence <= seat.action_sequence \
			or action < Action.ENABLE_INPUT or action > Action.CLOSE_SHOP or not point.is_finite() \
			or epoch < seat.epoch or epoch > seat.epoch + ACTIONS_PER_TICK \
			or seat.actions.size() >= ACTIONS_PER_TICK:
		return
	seat.action_sequence = sequence
	seat.actions.append([epoch, action, value, point])


func _physics_process(delta: float) -> void:
	if not started or not authoritative:
		return
	_clock += delta
	_update_objective(_king.resources.health, _king.resources.max_health)
	var owners := {}
	for peer_id in _seats:
		var seat := _seats[peer_id]
		if seat.respawn_at > 0.0 and seat.respawn_at <= _clock:
			seat.player.queue_free()
			_spawn_player(peer_id)
		if not _vendor.visible and seat.shop_open:
			_set_shop(peer_id, seat, false)
		_apply_motion(seat)
		_apply_actions(peer_id, seat)
		owners[peer_id] = _owner_state(seat)
	replication.advance(_world_state(), owners)


func _apply_motion(seat: Seat) -> void:
	var player := seat.player
	if seat.motion.is_empty() or Time.get_ticks_msec() - seat.last_motion >= INPUT_EXPIRY_MS:
		player.network_move = Vector2.ZERO
		player.network_steering = false
		return
	player.network_move = seat.motion[0]
	player.facing.rotation.y = seat.motion[1]
	player.network_speed_mode = seat.motion[2]
	player.network_steering = seat.motion[3]


func _apply_actions(peer_id: int, seat: Seat) -> void:
	var commands := seat.actions
	seat.actions = []
	for command in commands:
		var epoch: int = command[0]
		var action: int = command[1]
		var value: int = command[2]
		var point: Vector3 = command[3]
		if seat.player.resources.is_dead():
			break
		if action in [Action.ENABLE_INPUT, Action.DISABLE_INPUT]:
			if epoch > seat.epoch:
				seat.epoch = epoch
				_clear_input(seat)
				seat.enabled = action == Action.ENABLE_INPUT and not seat.shop_open
			continue
		if epoch != seat.epoch:
			continue
		if action == Action.CLOSE_SHOP:
			_set_shop(peer_id, seat, false)
		elif action == Action.BUY:
			if seat.shop_open and _vendor.is_available_to(seat.player):
				seat.progression.buy(value)
		elif seat.enabled:
			_apply_gameplay_action(peer_id, seat, action, value, point)


func _apply_gameplay_action(peer_id: int, seat: Seat, action: int, value: int, point: Vector3) -> void:
	var player := seat.player
	match action:
		Action.TARGET:
			var target: CombatHitbox = replication.hitboxes.get(value)
			var visible := is_instance_valid(target) and player.aim._can_target(target) \
				and player.aim.global_position.distance_to(target.global_position) <= ProjectileAim.AIM_DISTANCE \
				and player.aim.can_see(target)
			player.aim.select_target(target if visible else null)
		Action.JUMP:
			player.network_jump = true
		Action.DODGE:
			var direction := Vector3(point.x, 0.0, point.z)
			if not direction.is_zero_approx():
				player.network_dodge = direction.limit_length()
		Action.CAST:
			_cast(player, value, point)
		Action.INTERACT:
			var interaction := player._nearest_interaction()
			if interaction == _vendor:
				_set_shop(peer_id, seat, true)
			elif interaction == _healer:
				_healer.interact(player)


func _cast(player: KeepPlayer, slot: int, point: Vector3) -> void:
	if slot < 0 or slot >= player.skills.loadout.size():
		return
	var skill := player.skills.loadout[slot]
	if skill == null:
		return
	if skill.targeting == SkillDefinition.Targeting.GROUND:
		if player.aim.global_position.distance_to(point) > ProjectileAim.AIM_DISTANCE:
			return
		var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.5,
			point - Vector3.UP * 0.5, ProjectileAim.WORLD_LAYER)
		var hit := player.aim.intersect_ground(query)
		var adjusted: Vector3 = hit.get("position", Vector3.INF)
		if not adjusted.is_finite() or not skill.is_ground_point_valid(player.aim, adjusted):
			player.skills.cast_rejected.emit(skill, PlayerSkills.Rejection.INVALID_AIM)
			return
		point = adjusted
	player.skills.request_cast_at(skill, point)


func _set_shop(peer_id: int, seat: Seat, open: bool) -> void:
	if seat.shop_open == open:
		return
	seat.shop_open = open
	_clear_input(seat)
	session.send_event(peer_id, CoopReplication.Event.SHOP, [seat.life, open])


func _clear_input(seat: Seat) -> void:
	seat.enabled = false
	seat.motion.clear()
	seat.player.network_move = Vector2.ZERO
	seat.player.network_speed_mode = 0
	seat.player.network_steering = false
	seat.player.network_jump = false
	seat.player.network_dodge = Vector3.ZERO
	seat.player.skills.clear_player_input()


func _on_player_died(peer_id: int) -> void:
	var seat := _seats[peer_id]
	_set_shop(peer_id, seat, false)
	_clear_input(seat)
	seat.respawn_at = _clock + _respawn_delay


func _award_gold(source_id: int, reward: int) -> void:
	var peer_id: int = _source_seats.get(source_id, 0)
	if _seats.has(peer_id):
		_seats[peer_id].progression.earn_gold(reward)


func _send_rejection(skill: SkillDefinition, reason: int, peer_id: int) -> void:
	var seat := _seats[peer_id]
	session.send_event(peer_id, CoopReplication.Event.REJECTED, [seat.life, seat.progression.offers.find(skill), reason])


func _send_cast_release(skill: SkillDefinition, peer_id: int) -> void:
	var seat: Seat = _seats.get(peer_id)
	if seat != null:
		session.send_event(peer_id, CoopReplication.Event.CAST_RELEASED, [seat.life, seat.progression.offers.find(skill)])


func _queue_result(_wave_count := 0) -> void:
	if not _settle_pending:
		_settle_pending = true
		_settle_result.call_deferred()


func _settle_result() -> void:
	session.show_results(not _king.resources.is_dead())


func present_blast(point: Vector3, radius: float) -> void:
	preload("res://source/projectiles/projectile_damage.gd").draw_blast($Effects, point, radius)
	session.send_event(0, CoopReplication.Event.BLAST, [point, radius])


func _world_state() -> Array:
	return [_status.visible, _status.text, _king.resources.health, _king.resources.max_health,
		_vendor.visible, _healer.enabled, _ward.presentation_state()]


func _owner_state(seat: Seat) -> Array:
	var player := seat.player
	var skills: PlayerSkills = player.skills
	var loadout: Array[SkillDefinition] = skills.loadout
	var cooldowns: Array = []
	for skill in loadout:
		cooldowns.append(skills.cooldown_remaining(skill) if skill != null else 0.0)
	return [seat.life, player.resources.health, player.resources.stamina, player.resources.spirit,
		seat.progression.gold, seat.progression.learned_mask(), cooldowns,
		_slot_of(loadout, skills.active_skill), _slot_of(loadout, skills.queued_skill),
		_slot_of(loadout, skills.auto_attack_skill), maxf(0.0, seat.respawn_at - _clock)]


func _slot_of(loadout: Array[SkillDefinition], skill: SkillDefinition) -> int:
	return loadout.find(skill) if skill != null else -1


func receive_event(kind: int, data: Array) -> void:
	if kind in [CoopReplication.Event.SHOP, CoopReplication.Event.REJECTED, CoopReplication.Event.CAST_RELEASED]:
		if is_instance_valid(_view) and _view.life == data[0]:
			_view.apply_event(kind, data)
	else:
		replication.receive_event(kind, data)


func receive_snapshot(kind: int, tick: int, data: Array) -> void:
	match kind:
		CoopReplication.Snapshot.ACTORS, CoopReplication.Snapshot.EFFECTS:
			replication.apply_pose_snapshot(kind, tick, data)
		CoopReplication.Snapshot.WORLD:
			if tick > _world_tick:
				_world_tick = tick
				_status.visible = data[0]
				_status.text = data[1]
				_update_objective(data[2], data[3])
				_vendor.visible = data[4]
				_healer.enabled = data[5]
				_ward.apply_presentation(data[6])
		CoopReplication.Snapshot.OWNER:
			if tick > _owner_tick and is_instance_valid(_view) and _view.life == data[0]:
				_owner_tick = tick
				_view.apply_owner_state(data)


func _update_objective(health: float, maximum: float) -> void:
	_objective_status.text = "King  %.0f / %.0f" % [health, maximum]
	_objective_status.show()
