class_name CoopSession
extends Node

signal changed
signal match_started
signal returned_to_lobby

enum State { OFFLINE, CONNECTING, LOBBY, LOADING, PLAYING, RESULTS, CLOSING }

const MATCH_PATH := "res://source/multiplayer/coop_match.tscn"
const TITLE_PATH := "res://source/title/title_screen.tscn"
const DEFAULT_PORT := 7000
const MAX_PLAYERS := 5
# Update both when network messages or shared authored gameplay become incompatible.
const PROTOCOL := 1
const CONTENT_REVISION := "sprint-001.0.1"
const TIMEOUT_MS := 12000
const SHUTDOWN_MS := 250
const PEER_TIMEOUT_MIN_MS := 5000
const PEER_TIMEOUT_MAX_MS := 10000
const CLASS_NAMES := ["Warrior", "Ranger", "Caster"]

var state := State.OFFLINE
var status := ""
var port := DEFAULT_PORT
var roster: Dictionary = {}
var generation := 0
var match_node: Node3D
var build_revision := CONTENT_REVISION
var match_scene: PackedScene
var _peer: ENetMultiplayerPeer
var _hosting := false
var _deadline := 0
var _admission_deadlines: Dictionary[int, int] = {}
var _loaded: Dictionary[int, bool] = {}
var _leaving_to_title := false


func _ready() -> void:
	match_scene = load(MATCH_PATH) as PackedScene
	var api := SceneMultiplayer.new()
	api.server_relay = false
	get_tree().set_multiplayer(api, get_path())
	api.connected_to_server.connect(_on_connected)
	api.connection_failed.connect(_on_connection_failed)
	api.server_disconnected.connect(_on_server_lost)
	api.peer_connected.connect(_on_peer_connected)
	api.peer_disconnected.connect(_on_peer_disconnected)
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_on_window_close)


func _exit_tree() -> void:
	get_tree().auto_accept_quit = true
	_close_transport()
	get_tree().set_multiplayer(null, get_path())


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _deadline > 0 and now >= _deadline:
		match state:
			State.CONNECTING:
				_on_connection_failed()
			State.LOADING:
				if _hosting:
					_abort_load("Load timed out. Ready up to try again.")
				else:
					_reset("The host timed out while loading.")
			State.CLOSING:
				_reset("")
				if _leaving_to_title:
					_return_to_title()
	for peer_id in _admission_deadlines.keys():
		if now >= _admission_deadlines[peer_id]:
			_admission_deadlines.erase(peer_id)
			_peer.disconnect_peer(peer_id, true)


func host(listen_port := DEFAULT_PORT) -> Error:
	if state != State.OFFLINE:
		return ERR_BUSY
	if not _valid_port(listen_port):
		_set_status("Enter a UDP port from 1 to 65535.")
		return ERR_INVALID_PARAMETER
	var connection := ENetMultiplayerPeer.new()
	var error := connection.create_server(listen_port, MAX_PLAYERS - 1, 3)
	if error != OK:
		_set_status("Could not host on UDP %d. Check whether another instance is using it." % listen_port)
		return error
	_hosting = true
	port = listen_port
	_install(connection)
	roster[1] = {"seat": 1, "class": 0, "ready": false}
	_show_state(State.LOBBY, "Share your LAN or Tailscale IPv4 address and UDP port %d." % port)
	return OK


func join(address: String, host_port := DEFAULT_PORT) -> Error:
	if state != State.OFFLINE:
		return ERR_BUSY
	address = address.strip_edges()
	if not address.is_valid_ip_address() or ":" in address or not _valid_port(host_port):
		_set_status("Enter the host's IPv4 address and a UDP port from 1 to 65535.")
		return ERR_INVALID_PARAMETER
	var connection := ENetMultiplayerPeer.new()
	var error := connection.create_client(address, host_port, 3)
	if error != OK:
		_set_status("Could not open the connection to %s." % address)
		return error
	port = host_port
	_install(connection)
	_deadline = Time.get_ticks_msec() + TIMEOUT_MS
	_show_state(State.CONNECTING, "Connecting to %s:%d…" % [address, port])
	return OK


func local_peer_id() -> int:
	return _peer.get_unique_id() if _peer != null else 0


func can_start() -> bool:
	return _hosting and state == State.LOBBY and roster.size() >= 2 and roster.values().all(
		func(seat: Dictionary) -> bool: return seat.ready
	)


func set_choice(character_class: int, ready: bool) -> void:
	if state != State.LOBBY:
		return
	if _hosting:
		_apply_choice(1, character_class, ready)
	else:
		_request_choice.rpc_id(1, character_class, ready)


func start_match() -> void:
	if not can_start():
		return
	generation += 1
	_loaded.clear()
	_deadline = Time.get_ticks_msec() + TIMEOUT_MS
	_show_state(State.LOADING, "Waiting for players to load…")
	for peer_id in roster:
		if peer_id != 1:
			_load_match.rpc_id(peer_id, generation)
	_stage_match.call_deferred(generation)


func show_results(won: bool) -> void:
	if not _hosting or state != State.PLAYING:
		return
	for peer_id in roster:
		if peer_id != 1:
			_receive_result.rpc_id(peer_id, generation, won)
	_receive_result(generation, won)


func back_to_lobby() -> void:
	if _hosting and state == State.RESULTS:
		_reset_lobby("Ready up for a new match.")


func leave(to_title := false) -> void:
	if state == State.CLOSING:
		return
	if _peer == null or state == State.CONNECTING:
		_reset("")
		if to_title:
			_return_to_title()
		return
	_leaving_to_title = to_title
	if _hosting:
		for peer_id in roster:
			if peer_id != 1:
				_host_closed.rpc_id(peer_id)
	else:
		_guest_left.rpc_id(1)
	_peer.host.flush()
	_discard_match()
	_deadline = Time.get_ticks_msec() + SHUTDOWN_MS
	_show_state(State.CLOSING, "Leaving session…")


func _install(connection: ENetMultiplayerPeer) -> void:
	_peer = connection
	multiplayer.multiplayer_peer = connection


func _valid_port(value: int) -> bool:
	return value > 0 and value <= 65535


func _on_connected() -> void:
	_configure_timeout(1)
	_hello.rpc_id(1, PROTOCOL, build_revision)


func _on_connection_failed() -> void:
	if state == State.CONNECTING:
		_defer_disconnect("Couldn't join. Check the address, UDP port, host firewall and open seats.")


func _on_server_lost() -> void:
	if state == State.CONNECTING:
		_on_connection_failed()
	elif state not in [State.OFFLINE, State.CLOSING]:
		_defer_disconnect("Connection to the host was lost.", true)


func _defer_disconnect(reason: String, to_title := false) -> void:
	# SceneMultiplayer still needs its transport until signal emission and polling finish.
	_finish_disconnect.call_deferred(_peer, reason, to_title)


func _finish_disconnect(connection: ENetMultiplayerPeer, reason: String, to_title: bool) -> void:
	if connection == null or connection != _peer:
		return
	if to_title:
		_return_to_title(reason)
	else:
		_reset(reason)


func _on_window_close() -> void:
	if _peer == null:
		get_tree().quit()
		return
	leave()
	await get_tree().create_timer(float(SHUTDOWN_MS) / 1000.0 + 0.1).timeout
	get_tree().quit()


func _on_peer_connected(peer_id: int) -> void:
	if _hosting:
		_configure_timeout(peer_id)
		_admission_deadlines[peer_id] = Time.get_ticks_msec() + TIMEOUT_MS


func _configure_timeout(peer_id: int) -> void:
	var link := _peer.get_peer(peer_id)
	if link != null:
		link.set_timeout(32, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)


func _on_peer_disconnected(peer_id: int) -> void:
	if not _hosting or state == State.CLOSING:
		return
	_admission_deadlines.erase(peer_id)
	_remove_seat(peer_id)


@rpc("any_peer", "reliable")
func _hello(protocol: int, revision: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not _hosting or not _admission_deadlines.has(sender):
		return
	if protocol != PROTOCOL or revision != build_revision:
		_refuse.rpc_id(sender, "This host uses a different Keep build. Install the same version.")
	elif state != State.LOBBY:
		_refuse.rpc_id(sender, "The host has already started a match. Try again from the lobby.")
	elif roster.size() >= MAX_PLAYERS:
		_refuse.rpc_id(sender, "The lobby is full.")
	else:
		var seat := 2
		while roster.values().any(func(entry: Dictionary) -> bool: return entry.seat == seat):
			seat += 1
		_admission_deadlines.erase(sender)
		roster[sender] = {"seat": seat, "class": 0, "ready": false}
		_publish_roster()
		return
	_admission_deadlines[sender] = Time.get_ticks_msec() + SHUTDOWN_MS


@rpc("authority", "reliable")
func _refuse(reason: String) -> void:
	if state == State.CONNECTING:
		_defer_disconnect(reason)


@rpc("any_peer", "reliable")
func _request_choice(character_class: int, ready: bool) -> void:
	_apply_choice(multiplayer.get_remote_sender_id(), character_class, ready)


func _apply_choice(peer_id: int, character_class: int, ready: bool) -> void:
	if not _hosting or state != State.LOBBY or not roster.has(peer_id) \
			or character_class < 0 or character_class >= CLASS_NAMES.size():
		return
	roster[peer_id]["class"] = character_class
	roster[peer_id].ready = ready
	_publish_roster()


func _publish_roster() -> void:
	for peer_id in roster:
		if peer_id != 1 and _is_transport_connected(peer_id):
			_receive_roster.rpc_id(peer_id, roster)
	changed.emit()


func _is_transport_connected(peer_id: int) -> bool:
	var link := _peer.get_peer(peer_id)
	return link != null and link.get_state() == ENetPacketPeer.STATE_CONNECTED


@rpc("authority", "reliable")
func _receive_roster(seats: Dictionary) -> void:
	var admitted := state == State.CONNECTING and seats.has(local_peer_id())
	roster = seats
	if admitted:
		_deadline = 0
		_show_state(State.LOBBY, "Choose a class and ready up.")
	else:
		changed.emit()


@rpc("authority", "reliable")
func _load_match(load_id: int) -> void:
	if state != State.LOBBY or load_id <= generation:
		return
	generation = load_id
	_deadline = Time.get_ticks_msec() + TIMEOUT_MS + 2000
	_show_state(State.LOADING, "Loading Crown Terrace…")
	_stage_match.call_deferred(load_id)


func _stage_match(load_id: int) -> void:
	if state != State.LOADING or generation != load_id:
		return
	match_node = match_scene.instantiate() as Node3D if match_scene != null else null
	if match_node != null:
		match_node.session = self
		match_node.authoritative = _hosting
		add_child(match_node)
	var success: bool = match_node != null and match_node.prepare()
	if _hosting:
		_accept_load(1, load_id, success)
	else:
		_ack_load.rpc_id(1, load_id, success)


@rpc("any_peer", "reliable")
func _ack_load(load_id: int, success: bool) -> void:
	_accept_load(multiplayer.get_remote_sender_id(), load_id, success)


func _accept_load(peer_id: int, load_id: int, success: bool) -> void:
	if not _hosting or state != State.LOADING or generation != load_id or not roster.has(peer_id):
		return
	if not success:
		_abort_load("Player %d couldn't load. Ready up to try again." % roster[peer_id].seat)
		return
	_loaded[peer_id] = true
	if _loaded.size() == roster.size():
		for participant in roster:
			if participant != 1:
				_begin_match.rpc_id(participant, load_id)
		_begin_match(load_id)


@rpc("authority", "reliable")
func _begin_match(load_id: int) -> void:
	if state != State.LOADING or load_id != generation or match_node == null:
		return
	_deadline = 0
	_show_state(State.PLAYING, "")
	match_node.begin()
	match_started.emit()


@rpc("authority", "reliable")
func _receive_result(load_id: int, won: bool) -> void:
	if state != State.PLAYING or generation != load_id:
		return
	_discard_match()
	_show_state(State.RESULTS, "Victory · All 10 waves cleared." if won else "Game over · The king has fallen.")


@rpc("any_peer", "reliable")
func _guest_left() -> void:
	if _hosting:
		var sender := multiplayer.get_remote_sender_id()
		_remove_seat(sender)
		_peer.disconnect_peer(sender)


@rpc("authority", "reliable")
func _host_closed() -> void:
	if state != State.CLOSING:
		_defer_disconnect("The host ended the session.", true)


func _remove_seat(peer_id: int) -> void:
	if not roster.erase(peer_id):
		return
	if state == State.LOADING:
		_abort_load("A player left while loading. Ready up to try again.")
	else:
		if match_node != null:
			match_node.remove_seat(peer_id)
		_publish_roster()


func _abort_load(reason: String) -> void:
	_reset_lobby(reason)


func _reset_lobby(reason: String) -> void:
	for entry in roster.values():
		entry.ready = false
	for peer_id in roster:
		if peer_id != 1:
			_receive_lobby.rpc_id(peer_id, generation, reason, roster)
	_receive_lobby(generation, reason, roster)


@rpc("authority", "reliable")
func _receive_lobby(load_id: int, reason: String, seats: Dictionary) -> void:
	if generation != load_id or state not in [State.LOADING, State.RESULTS]:
		return
	_discard_match()
	roster = seats
	_loaded.clear()
	_deadline = 0
	_show_state(State.LOBBY, reason)
	returned_to_lobby.emit()


func send_motion(life: int, epoch: int, sequence: int, movement: Vector2, yaw: float, mode: int, steering: bool) -> void:
	if state != State.PLAYING:
		return
	if _hosting:
		match_node.accept_motion(1, life, epoch, sequence, movement, yaw, mode, steering)
	else:
		_motion.rpc_id(1, generation, life, epoch, sequence, movement, yaw, mode, steering)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _motion(load_id: int, life: int, epoch: int, sequence: int,
		movement: Vector2, yaw: float, mode: int, steering: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _hosting and state == State.PLAYING and load_id == generation and roster.has(sender):
		match_node.accept_motion(sender, life, epoch, sequence, movement, yaw, mode, steering)


func send_action(life: int, epoch: int, sequence: int, action: int, value: int, point: Vector3) -> void:
	if state != State.PLAYING:
		return
	if _hosting:
		match_node.accept_action(1, life, epoch, sequence, action, value, point)
	else:
		_action.rpc_id(1, generation, life, epoch, sequence, action, value, point)


@rpc("any_peer", "reliable")
func _action(load_id: int, life: int, epoch: int, sequence: int,
		action: int, value: int, point: Vector3) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _hosting and state == State.PLAYING and load_id == generation and roster.has(sender):
		match_node.accept_action(sender, life, epoch, sequence, action, value, point)


func send_event(peer_id: int, kind: int, data: Array) -> void:
	if not _hosting or state != State.PLAYING:
		return
	if peer_id == 0:
		for recipient in roster:
			if recipient != 1 and _is_transport_connected(recipient):
				_event.rpc_id(recipient, generation, kind, data)
	elif peer_id == 1:
		match_node.receive_event(kind, data)
	elif roster.has(peer_id) and _is_transport_connected(peer_id):
		_event.rpc_id(peer_id, generation, kind, data)


@rpc("authority", "reliable")
func _event(load_id: int, kind: int, data: Array) -> void:
	if state == State.PLAYING and load_id == generation:
		match_node.receive_event(kind, data)


func send_snapshot(kind: int, tick: int, records: Array, owner := 0) -> void:
	if not _hosting or state != State.PLAYING:
		return
	if owner == 0:
		for recipient in roster:
			if recipient != 1 and _is_transport_connected(recipient):
				_snapshot.rpc_id(recipient, generation, kind, tick, records)
	elif owner == 1:
		match_node.receive_snapshot(kind, tick, records)
	elif roster.has(owner) and _is_transport_connected(owner):
		_snapshot.rpc_id(owner, generation, kind, tick, records)


@rpc("authority", "call_remote", "unreliable", 2)
func _snapshot(load_id: int, kind: int, tick: int, records: Array) -> void:
	if state == State.PLAYING and load_id == generation:
		match_node.receive_snapshot(kind, tick, records)


func _discard_match() -> void:
	if is_instance_valid(match_node):
		match_node.process_mode = Node.PROCESS_MODE_DISABLED
		match_node.queue_free()
	match_node = null


func _reset(reason: String) -> void:
	_close_transport()
	_discard_match()
	_hosting = false
	_deadline = 0
	roster.clear()
	_loaded.clear()
	_admission_deadlines.clear()
	generation = 0
	_show_state(State.OFFLINE, reason)


func _close_transport() -> void:
	if _peer != null:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		_peer.close()
		_peer = null


func _return_to_title(reason := "") -> void:
	_reset(reason)
	var title := load(TITLE_PATH) as PackedScene
	var instance := title.instantiate()
	instance.session_notice = reason
	get_tree().change_scene_to_node(instance)


func _show_state(next: State, reason: String) -> void:
	state = next
	_set_status(reason)


func _set_status(reason: String) -> void:
	status = reason
	changed.emit()
