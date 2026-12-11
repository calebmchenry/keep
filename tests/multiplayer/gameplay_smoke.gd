extends SceneTree

const SESSION := preload("res://source/multiplayer/coop_session.tscn")
const WAVE_TOTALS := [8, 10, 12, 15, 18, 21, 24, 27, 31, 35]
const HURLER_TOTALS := [0, 0, 1, 2, 2, 3, 4, 4, 5, 6]
const GROUP_TOTALS := [2, 2, 2, 3, 3, 3, 3, 4, 4, 4]

var _session: CoopSession
var _match: CoopMatch
var _role := "host"
var _address := "127.0.0.1"
var _port := 7000
var _case := "pilot"
var _class := 0
var _failed := false
var _menu_intermission := -1


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--role":
				_role = value
			"--host":
				_address = value
			"--port":
				_port = value.to_int()
			"--case":
				_case = value
			"--class":
				_class = value.to_int()
	_run.call_deferred()


func _run() -> void:
	create_timer(100.0).timeout.connect(func():
		_check(false, "Integration test timed out")
		quit(1)
	)
	change_scene_to_packed(SESSION)
	await scene_changed
	_session = current_scene
	_session.changed.connect(_on_session_changed)
	if _role == "host":
		_check(_session.host(_port) == OK, "Host opened the game session")
		_session.set_choice(_class, true)
		var expected := 5 if _case == "campaign" else (3 if _case == "skills" else 2)
		await _until(func(): return _session.roster.size() == expected and _session.can_start())
		_session.start_match()
	else:
		_check(_session.join(_address, _port) == OK, "Guest opened the game session")
		await _until(func(): return _session.state == CoopSession.State.LOBBY)
		_session.set_choice(_class, true)
	await _until(func(): return _session.state == CoopSession.State.PLAYING and _match != null and _match._view != null)
	await _frames(16)

	match [_role, _case]:
		["host", "pilot"]:
			await _pilot_host()
		["guest", "pilot"]:
			await _pilot_guest()
		["host", "campaign"]:
			await _campaign_host()
		["guest", "campaign"]:
			await _campaign_guest()
		["host", "skills"]:
			await _skills_host()
		["guest", "skills"]:
			await _skills_guest()
	quit(int(_failed))


func _on_session_changed() -> void:
	if _session.state == CoopSession.State.PLAYING:
		_match = _session.match_node
		_match.combat_pilot = _case in ["pilot", "skills"]


func _pilot_host() -> void:
	var seat: CoopMatch.Seat = _match._seats[1]
	var host := seat.player
	var guest_id := _guest_with_class(0)
	var guest: CoopMatch.Seat = _match._seats[guest_id]
	var enemy := _enemy()
	var guest_start := guest.player.global_position
	guest.player.global_position += Vector3.RIGHT * 7.0
	_check(enemy != null and host.is_on_floor(), "Warriors and Shambler use the authored courtyard collision")
	host.skills.cast_completed.connect(func(_skill: SkillDefinition): print("HOST cast released"))
	var enemy_id := _match.replication.id_for_target(enemy.hitbox)
	enemy.global_position = host.global_position + Vector3(0.0, 0.0, 1.85)
	var health := enemy.resources.health
	_match._view._send(CoopMatch.Action.CAST, 0)
	await _until(func(): return enemy.resources.health < health)
	_check(enemy._get_retaliation_target() == host.get_node("CombatHitbox"), "A normal Slash draws Shambler retaliation")
	await _until(func(): return host.resources.health < host.resources.max_health)
	_check(is_equal_approx(host.resources.health, 90.0), "An incoming strike deals the authored ten damage")
	var dodged := [false]
	host.resources.damage_dodged.connect(func(): dodged[0] = true)
	await enemy.skills.cast_started
	await _until(func(): return enemy.skills.cast_progress >= 0.72 or enemy.skills.active_skill == null)
	var stamina := host.resources.stamina
	var health_before_dodge := host.resources.health
	print("Before dodge: ", host.resources.health, " hp, ", stamina, " stamina, grounded=", host.is_on_floor(),
		" enabled=", seat.enabled, " strike progress=", enemy.skills.cast_progress)
	_match._view._send(CoopMatch.Action.DODGE, 0, enemy.global_position - host.global_position)
	await _until(func(): return dodged[0] or host.resources.health < health_before_dodge)
	print("After strike: ", host.resources.health, " hp, ", host.resources.stamina, " stamina, dodged=", dodged[0])
	_check(dodged[0] and host.resources.health >= health_before_dodge, "The real retaliation strike produces a host dodge event")
	_check(is_equal_approx(stamina - host.resources.stamina, 20.0) or absf(stamina - host.resources.stamina - 20.0) < 1.0,
		"Dodge spends stamina exactly once")
	# Let the second seat finish checking its local menu before placing the target.
	enemy.set_physics_process(false)
	enemy.skills.set_physics_process(false)
	await _until(func(): return guest.epoch >= 3 and guest.enabled)
	await _frames(18)
	guest.player.global_position = guest_start
	enemy.global_position = guest_start + Vector3(0.0, 0.0, 1.85)
	await _until(func(): return enemy.resources.health < 30.0)
	_check(enemy.resources.health == 10.0, "Guest Slash changes the same Shambler's host health")
	_check(enemy_id == _match.replication.id_for_target(enemy.hitbox), "Both seats fought the same actor life")

	var previous_life := guest.life
	var old_epoch := guest.epoch
	guest.player.resources.take_damage(guest.player.resources.max_health)
	guest.respawn_at = _match._clock + 0.65
	await _until(func(): return guest.life != previous_life)
	_match.accept_action(guest_id, previous_life, old_epoch, 999, CoopMatch.Action.JUMP, 0, Vector3.ZERO)
	_match.accept_motion(guest_id, previous_life, old_epoch, 999, Vector2.ONE, 2.0, 2, true)
	await _frames(17)
	_check(guest.player.network_move.is_zero_approx() and guest.player.is_on_floor(), "Obsolete motion cannot steer the fresh actor")
	await _frames(15)
	_session.show_results(true)
	await _frames(25)
	_session.leave()
	await _until(func(): return _session.state == CoopSession.State.OFFLINE)


func _pilot_guest() -> void:
	var player := _match._view.body
	var life := _match._view.life
	var enemy := _enemy()
	_check(enemy != null and enemy.presentation_only and not enemy.skills.is_physics_processing(),
		"Guest Shambler has a passive animation rig and pickable hitbox")
	await _check_remote_controls(player)
	await _until(func(): return (enemy.resources.health == 30.0
		and player.global_position.distance_to(enemy.global_position) < 2.35))
	_match._view.body.facing.rotation.y = PI
	var started := Time.get_ticks_msec()
	var rtt := (_session.multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(1).get_statistic(
		ENetPacketPeer.PEER_ROUND_TRIP_TIME)
	_match._view._send(CoopMatch.Action.CAST, 0)
	await _match._view.cast_confirmed
	print("Guest ENet RTT ms=", rtt, " cast request to confirmation ms=", Time.get_ticks_msec() - started)
	await _until(func(): return enemy.resources.health == 10.0)
	_check(enemy.resources.health == 10.0, "Guest observes the second Slash on the replica")
	await _until(func(): return _match._view.life != life)
	_check(_match._view.body.camera.current and _match._view.body.resources.health == 100.0,
		"Guest camera and HUD rebind to its fresh actor")
	await _until(func(): return _session.state == CoopSession.State.RESULTS)
	_check("Victory" in _session.status, "Guest receives result from the host")
	await scene_changed
	_check("host ended" in current_scene.session_notice, "Graceful host departure explains return to title")


func _check_remote_controls(player: KeepPlayer) -> void:
	await _until(func(): return player.global_position.x > 6.0)
	var start := player.global_position
	var input_at := Time.get_ticks_msec()
	Input.action_press(&"move_forward")
	await _until(func(): return player.global_position.z > start.z + 0.12)
	print("Guest movement input to visible position ms=", Time.get_ticks_msec() - input_at)
	_match._view._toggle_pause()
	await _frames(17)
	var stopped := player.global_position
	_match._view._toggle_pause()
	await _frames(12)
	_check(stopped.distance_to(player.global_position) < 0.15 and not paused,
		"Local Escape menu stops owner movement and requires a fresh input")
	Input.action_release(&"move_forward")


func _campaign_host() -> void:
	_check(_match._seats.size() == 5, "All five seats have one independent host body")
	var unique_points := {}
	for seat in _match._seats.values():
		unique_points[seat.player.global_position] = true
		_check(seat.player.is_on_floor(), "Starting body is grounded")
	_check(unique_points.size() == 5, "Spawn positions are distinct")
	var spawner := _match._spawner
	var timer: Timer = spawner.get_node("SpawnTimer")
	var stats := [0, 0]
	spawner.enemy_spawned.connect(func(enemy: BasicEnemy):
		stats[0] += 1
		if enemy.hitbox.display_name == "Magma Hurler":
			stats[1] += 1
	)
	var host: CoopMatch.Seat = _match._seats[1]
	var remote_id := _guest_with_class(1)
	var remote: CoopMatch.Seat = _match._seats[remote_id]
	var vendor := _match._vendor
	host.player.global_position = vendor.global_position + Vector3(0.0, 0.0, 1.0)
	remote.player.global_position = vendor.global_position + Vector3(0.0, 0.0, -1.0)
	host.progression.earn_gold(2)
	remote.progression.earn_gold(2)
	_match._view._send(CoopMatch.Action.INTERACT)
	await _until(func(): return host.shop_open and remote.shop_open)
	_match._view._purchase(1)
	_match._view._purchase(1)
	await _until(func(): return host.progression.loadout[1] != null and remote.progression.loadout[1] != null)
	_check(host.progression.gold == 0 and remote.progression.gold == 0, "Independent buyers each pay once")
	_check(not paused, "The local shops do not pause the host world")
	for wave in WAVE_TOTALS.size():
		stats.fill(0)
		for group in GROUP_TOTALS[wave]:
			timer.start(0.12)
			await timer.timeout
			await _frames(5)
			var enemies: Array[BasicEnemy] = []
			for node in spawner.get_children():
				if node is BasicEnemy:
					enemies.append(node)
			if wave == WAVE_TOTALS.size() - 1:
				if group < GROUP_TOTALS[wave] - 1:
					continue
				await _heavy_wave(enemies)
			for enemy in enemies:
				if is_instance_valid(enemy):
					enemy.resources.take_damage(enemy.resources.max_health, host.player.resources.get_instance_id())
			await _frames(5)
		_check(stats == [WAVE_TOTALS[wave], HURLER_TOTALS[wave]], "Wave %d retained authored enemy counts and groups" % (wave + 1))
		if wave == 0:
			_check(not host.shop_open and not remote.shop_open, "Combat closes both shops")
			_check(host.progression.gold > 0 and remote.progression.gold == 0, "Kill payouts go to the originating seat")
			await _verify_ward(host.player)
		if wave < WAVE_TOTALS.size() - 1:
			var healer := _match._healer
			remote.player.global_position = healer.global_position + Vector3(0.0, 0.0, -0.65)
			var next_wave := wave + 1
			await _until(func(): return spawner._wave_index == next_wave)
			_check(not healer.enabled, "Remote healer interaction advanced to wave %d once" % (wave + 2))
	_check(_session.state == CoopSession.State.RESULTS and "Victory" in _session.status,
		"Authoritative campaign ends in a shared victory")
	await create_timer(0.5).timeout
	_session.back_to_lobby()
	_session.set_choice(0, true)
	await _until(func(): return _session.can_start())
	_session.start_match()
	await _until(func(): return _session.state == CoopSession.State.PLAYING)
	await _frames(8)
	_check(_match._seats[1].progression.gold == 0 and _match._seats[1].progression.loadout[1] == null,
		"Fresh match clears gold and unlocks")
	_match._queue_result(10)
	_match._king.resources.take_damage(_match._king.resources.max_health)
	await _until(func(): return _session.state == CoopSession.State.RESULTS)
	_check("king has fallen" in _session.status, "King death takes priority over a same-tick victory candidate")
	await create_timer(0.5).timeout
	_session.leave()
	await _until(func(): return _session.state == CoopSession.State.OFFLINE)


func _heavy_wave(enemies: Array[BasicEnemy]) -> void:
	var hurler: BasicEnemy
	for enemy in enemies:
		if enemy.hitbox.display_name == "Magma Hurler":
			hurler = enemy
			break
	_check(hurler != null and enemies.size() >= 30, "Late wave has at least 30 simultaneous live enemies")
	if hurler == null:
		return
	hurler.global_position = _match._king.global_position + Vector3.LEFT * 4.0
	var payload: Array = []
	for id in _match.replication.actors:
		payload.append(_match.replication._pose(id, _match.replication.actors[id]))
		if payload.size() == CoopReplication.MAX_POSES_PER_PACKET:
			break
	print("Late-wave pose batch Variant payload bytes=", var_to_bytes(payload).size())
	var began := Time.get_ticks_usec()
	await _frames(30)
	print("Late-wave host mean physics frame interval ms=", (Time.get_ticks_usec() - began) / 30000.0)
	await _until(func(): return not _match.replication._warning_clocks.is_empty())
	var released := Time.get_ticks_msec()
	await _until(func(): return _match.replication._warning_clocks.is_empty())
	print("Host observed late-wave warning end after ", Time.get_ticks_msec() - released, " ms")
	await _frames(18)


func _verify_ward(player: KeepPlayer) -> void:
	var ward := _match._ward
	var guard := _match.arena.get_node("Defenders/WestGuard") as CastleDefender
	guard.resources.take_damage(guard.resources.max_health)
	ward._spawn()
	await _frames(2)
	player.global_position = ward._pickup.global_position
	await _frames(8)
	_check(not guard.resources.is_dead() and not ward._pickup.visible, "Ward revives the fallen defender and despawns once")
	player.global_position = _match._spawn_transform.origin
	await _frames(3)
	ward._spawn()
	await _frames(2)
	player.global_position = ward._pickup.global_position
	await _frames(8)
	_check("No fallen defenders" in ward._title.text, "Ward handles a zero-revive collection")
	player.global_position = _match._spawn_transform.origin
	await _frames(3)
	ward._spawn()
	ward._lifetime.start(0.1)
	await ward._lifetime.timeout
	_check("faded" in ward._title.text and not ward._pickup.visible, "Ward expiry removes the pickup")


func _campaign_guest() -> void:
	var first_match := _match
	var view := _match._view
	if _class == 1:
		await _until(func(): return _match._vendor.is_available_to(view.body))
		view._send(CoopMatch.Action.INTERACT)
		await _until(func(): return view._shop.visible and view.body.progression.gold >= 2)
		view._purchase(1)
		view._purchase(1)
		await _until(func(): return view.body.progression.loadout[1] != null)
		_check(view.body.progression.gold == 0, "Guest HUD confirms one purchase")

	var warning_start := 0
	var warning_end := 0
	while _session.state == CoopSession.State.PLAYING:
		if _class == 1:
			var healer := first_match._healer
			if healer.is_available_to(view.body):
				var status := first_match._status.text
				var intermission := status.get_slice(" ", 1).to_int()
				if intermission != _menu_intermission and status.begins_with("Wave ") and "cleared" in status:
					_menu_intermission = intermission
					view._send(CoopMatch.Action.INTERACT)
		if not first_match.replication._warning_clocks.is_empty() and warning_start == 0:
			warning_start = Time.get_ticks_msec()
		elif first_match.replication._warning_clocks.is_empty() and warning_start > 0 and warning_end == 0:
			warning_end = Time.get_ticks_msec()
		await create_timer(0.04).timeout
	print("Guest warning received at ", warning_start, ", removed at ", warning_end)
	_check(warning_end > warning_start, "Guest observed the Hurler warning and its removal")
	if warning_end > warning_start:
		print("Guest warning displayed for ", warning_end - warning_start, " ms")

	await _until(func(): return _session.state == CoopSession.State.RESULTS)
	_check("Victory" in _session.status, "Seat %s receives the same final victory" % _class)
	await _until(func(): return _session.state == CoopSession.State.LOBBY)
	_session.set_choice(_class, true)
	await _until(func(): return _session.state == CoopSession.State.RESULTS)
	_check("king has fallen" in _session.status, "Seat %s receives the same defeat after the lobby is reused" % _class)
	await scene_changed


func _skills_host() -> void:
	var enemy := _enemy()
	enemy.resources.max_health = 600.0
	enemy.resources.reset_health()
	enemy.set_physics_process(false)
	enemy.skills.set_physics_process(false)
	for defender in _match.arena.get_node("Defenders").get_children():
		defender.set_physics_process(false)
		defender.skills.set_physics_process(false)
	var origin := _match._spawn_transform.origin
	var sent := {}
	for peer_id in _match._seats:
		var seat: CoopMatch.Seat = _match._seats[peer_id]
		seat.progression.apply_owner_state(0, 15)
		seat.player.skills.cast_completed.connect(func(skill: SkillDefinition):
			sent[peer_id] = [seat.progression.offers.find(skill), Time.get_ticks_msec()]
		)
	for character_class in 3:
		var peer_id := 1 if character_class == _class else _guest_with_class(character_class)
		var seat: CoopMatch.Seat = _match._seats[peer_id]
		var player := seat.player
		for slot in PlayerSkills.SLOT_ACTIONS.size():
			player.global_position = origin
			enemy.global_position = origin + Vector3.BACK * (2.2 if character_class == 0 else 4.0)
			enemy.resources.reset_health()
			enemy.displacement._on_died()
			player.resources.reset_health()
			player.resources.restore_stamina(100.0)
			player.resources.restore_spirit(100.0)
			await _frames(12)

			if character_class == 1 and slot == 1:
				player.resources.drain_stamina(50.0)
			if character_class == 2 and slot == 2:
				player.resources.take_damage(45.0)
			var before_health := player.resources.health
			var before_stamina := player.resources.stamina
			var before_target := enemy.resources.health
			var before_position := player.global_position
			var skill := seat.progression.loadout[slot]
			sent.erase(peer_id)
			if peer_id == 1:
				_issue_skill(_match._view, character_class, slot, enemy)
			else:
				seat.progression.earn_gold(1)
			await _until(func(): return sent.has(peer_id) and sent[peer_id][0] == slot)
			if slot == 0 and peer_id == 1:
				_match._view._send(CoopMatch.Action.TARGET)
			var landed := await _observe_skill(character_class, slot, player, enemy,
				before_target, before_health, before_stamina, before_position)
			_check(landed and player.skills.cooldown_remaining(skill) > 0.0,
				"%s slot %d released and applied its authored effect" % [skill.display_name, slot + 1])
			await create_timer(0.24).timeout
	_session.show_results(true)
	await create_timer(0.5).timeout
	_session.leave()
	await _until(func(): return _session.state == CoopSession.State.OFFLINE)


func _observe_skill(character_class: int, slot: int, player: KeepPlayer, enemy: BasicEnemy,
		before_target: float, before_health: float, before_stamina: float, before_position: Vector3) -> bool:
	var elapsed := 0.0
	while elapsed < 2.0:
		var target_lost := before_target - enemy.resources.health
		match [character_class, slot]:
			[0, 0], [1, 0], [2, 0]:
				if target_lost >= 20.0:
					return true
			[0, 1]:
				if target_lost == 32.0 and enemy.displacement.is_movement_locked():
					return true
			[0, 2]:
				if target_lost == 25.0 and enemy.displacement.is_movement_locked():
					return true
			[0, 3]:
				if enemy._taunt_target == player.get_node("CombatHitbox"):
					return true
			[1, 1]:
				if player.resources.stamina > before_stamina + 20.0 and player.movement_speed.effective_speed(5.5) > 5.5:
					return true
			[1, 2]:
				if target_lost == 22.0 and enemy.movement_speed.effective_speed(2.0) < 2.0:
					return true
			[1, 3]:
				if target_lost == 35.0:
					return true
			[2, 1]:
				if enemy.displacement.is_movement_locked():
					return true
			[2, 2]:
				if player.resources.health > before_health:
					return true
			[2, 3]:
				if player.global_position.distance_to(before_position) > 2.0:
					return true
		await physics_frame
		elapsed += 1.0 / float(Engine.physics_ticks_per_second)
	return false


func _skills_guest() -> void:
	var view := _match._view
	for slot in PlayerSkills.SLOT_ACTIONS.size():
		var stage := slot + 1
		await _until(func(): return view.body.progression.gold == stage)
		_issue_skill(view, _class, slot, _enemy())
		var confirmed: int = await view.cast_confirmed
		_check(confirmed == slot, "%s is confirmed to the owning guest" % view.body.skills.loadout[slot].display_name)
		if slot == 0:
			view._send(CoopMatch.Action.TARGET)
	await _until(func(): return _session.state == CoopSession.State.RESULTS)
	await scene_changed


func _issue_skill(view: CoopPlayerView, character_class: int, slot: int, enemy: BasicEnemy) -> void:
	if slot == 0 and character_class != 0:
		view._send(CoopMatch.Action.TARGET, _match.replication.id_for_target(enemy.hitbox))
	var point := Vector3.ZERO
	var skill := view.body.skills.loadout[slot]
	if skill.targeting == SkillDefinition.Targeting.GROUND:
		# Fixture positions are reset by the host before the stage appears on the owner HUD.
		point = _match._spawn_transform.origin + Vector3.BACK * (2.2 if character_class == 0 else 4.0)
		if character_class == 2 and slot == 1:
			point += Vector3.RIGHT
	view._send(CoopMatch.Action.CAST, slot, point)


func _enemy() -> BasicEnemy:
	for actor in _match.replication.actors.values():
		if actor is BasicEnemy:
			return actor
	return null


func _guest_with_class(character_class: int) -> int:
	for peer_id in _session.roster:
		if peer_id != 1 and _session.roster[peer_id]["class"] == character_class:
			return peer_id
	return 0


func _until(condition: Callable) -> void:
	while not condition.call():
		await process_frame


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		_failed = true
