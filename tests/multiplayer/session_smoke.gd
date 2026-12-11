extends SceneTree

const TITLE := "res://source/title/title_screen.tscn"

var _session: CoopSession
var _role := "host"
var _host := "127.0.0.1"
var _port := CoopSession.DEFAULT_PORT
var _case := "lifecycle"
var _failed := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--role="):
			_role = argument.get_slice("=", 1)
		elif argument.begins_with("--host="):
			_host = argument.get_slice("=", 1)
		elif argument.begins_with("--port="):
			_port = argument.get_slice("=", 1).to_int()
		elif argument.begins_with("--case="):
			_case = argument.get_slice("=", 1)
	_run.call_deferred()


func _run() -> void:
	create_timer(35.0).timeout.connect(func():
		_check(false, "Test timed out")
		quit(1)
	)
	change_scene_to_file(TITLE)
	await scene_changed
	var modes: VBoxContainer = current_scene.get_node("%ModeList")
	var entry: Button = modes.get_child(1).get_child(0)
	_check(entry.text == "Private Co-op", "Co-op uses the title mode list")
	entry.pressed.emit()
	await scene_changed
	_session = current_scene as CoopSession

	if _case in ["drop", "failed", "host-exit", "host-loss", "late"]:
		await _run_recovery()
	elif _case == "capacity":
		await _run_capacity()
	elif _role == "host":
		await _run_host()
	else:
		await _run_guest()
	quit(int(_failed))


func _run_host() -> void:
	_check(_session.host(_port) == OK, "Host binds the selected port")
	var collision := ENetMultiplayerPeer.new()
	_check(collision.create_server(_port) != OK, "An occupied port refuses another host")
	if _case == "mismatch":
		await create_timer(3.0).timeout
		_check(_session.roster.size() == 1, "Mismatched build gets no seat")
		return
	_session.set_choice(0, true)
	await _until(func(): return _session.can_start())
	_check(_session.roster.size() == 2 and _session.roster.values().any(
		func(seat: Dictionary): return seat["class"] == 1
	), "Host sees guest class and readiness")
	_session.start_match()
	await _until(func(): return _session.state != CoopSession.State.LOADING)
	_check(_session.state == CoopSession.State.PLAYING and _session.match_node.started,
		"Host starts after both peers load")
	await create_timer(0.4).timeout
	_session.show_results(true)
	_session.back_to_lobby()
	_check(_session.state == CoopSession.State.LOBBY and not _session.can_start(),
		"Result resets readiness in the same lobby")
	await create_timer(0.4).timeout
	_session.set_choice(2, true)
	await _until(func(): return _session.can_start())
	_session.start_match()
	await _until(func(): return _session.state == CoopSession.State.PLAYING)
	_check(_session.generation == 2, "Second match has a new generation")
	await _until(func(): return _session.roster.size() == 1)
	_check(_session.state == CoopSession.State.PLAYING, "Guest leave preserves the running host")
	_session.leave()
	await _until(func(): return _session.state == CoopSession.State.OFFLINE)
	_check(_session.host(_port) == OK and _session.roster.size() == 1
		and _session.generation == 0, "Port and lobby are reusable in the same process")
	_session.leave(true)
	await scene_changed
	_check(current_scene.name == &"TitleScreen", "Host can return to solo entry")


func _run_guest() -> void:
	if _case == "mismatch":
		_session.build_revision = "smoke-incompatible"
		_check(_session.join(_host, _port) == OK, "Guest attempts incompatible handshake")
		await _until(func(): return _session.state == CoopSession.State.OFFLINE)
		_check("different Keep build" in _session.status, "Build mismatch explains refusal")
		return
	_check(_session.join(_host, _port + 1) == OK, "Guest can start an unreachable join")
	_session.leave()
	_check(_session.state == CoopSession.State.OFFLINE, "Cancel releases the pending connection")
	_check(_session.join(_host, _port) == OK, "Guest can join after cancel")
	await _until(func(): return _session.state == CoopSession.State.LOBBY)
	_session.set_choice(1, true)
	await _until(func(): return _session.state == CoopSession.State.PLAYING)
	_check(_session.match_node.started, "Guest starts the production match scene")
	await _until(func(): return _session.state == CoopSession.State.LOBBY)
	_check(not _session.roster[_session.local_peer_id()].ready, "Guest sees reset readiness")
	_session.set_choice(1, true)
	await _until(func(): return _session.generation == 2 and _session.state == CoopSession.State.PLAYING)
	_check(_session.roster[1]["class"] == 2, "Second match uses the new host class")
	_session.leave(true)
	await scene_changed
	_check(current_scene.name == &"TitleScreen", "Guest can leave to the main menu")


func _run_recovery() -> void:
	if _role == "extra":
		_check(_session.join(_host, _port) == OK, "Attempted a join during play")
		await _until(func(): return _session.state == CoopSession.State.OFFLINE)
		_check("already started" in _session.status, "A vacant seat rejects mid-match admission with a reason")
		return
	if _role == "host":
		_check(_session.host(_port) == OK, "Host binds for recovery scenario")
		_session.set_choice(0, true)
		await _until(func(): return _session.can_start())
		_session.start_match()
		if _case in ["drop", "failed"]:
			await _until(func(): return _session.state == CoopSession.State.LOBBY)
			_check(not _session.can_start(), "A departed or failed load invalidates the previous barrier")
			var reason := "left while loading" if _case == "drop" else "couldn't load"
			_check(reason in _session.status, "Host reports why loading was cancelled")
			_session.set_choice(0, true)
			await _until(func(): return _session.can_start())
			_session.start_match()
		await _until(func(): return _session.state == CoopSession.State.PLAYING)
		print("READY playing")
		await create_timer(3.0 if _case == "late" else 0.6).timeout
		if _case == "host-loss":
			await create_timer(30.0).timeout
			_check(false, "Harness must stop the host process abruptly")
		else:
			_session.leave()
			await _until(func(): return _session.state == CoopSession.State.OFFLINE)
		return

	_check(_session.join(_host, _port) == OK, "Guest connects for recovery scenario")
	await _until(func(): return _session.state == CoopSession.State.LOBBY)
	var scene := _session.match_scene
	if _case == "failed":
		_session.match_scene = null
	if _case == "drop":
		_session.changed.connect(_drop_during_load)
	_session.set_choice(1, true)
	if _case == "failed":
		await _until(func(): return _session.generation == 1 and _session.state == CoopSession.State.LOBBY)
		_check("couldn't load" in _session.status, "Guest sees the failed-load reason")
		_session.match_scene = scene
		_session.set_choice(1, true)
	elif _case == "drop":
		await _until(func(): return _session.state == CoopSession.State.OFFLINE)
		_check(_session.join(_host, _port) == OK, "Departed guest rejoins the same port")
		await _until(func(): return _session.state == CoopSession.State.LOBBY)
		_session.set_choice(1, true)
	await _until(func(): return _session.state == CoopSession.State.PLAYING)
	_check(_session.match_node.started, "Guest enters a live match after the load barrier")
	await scene_changed
	var expected := "Connection to the host was lost" if _case == "host-loss" else "The host ended the session"
	_check(expected in current_scene.session_notice, "Title shows the host departure reason")


func _drop_during_load() -> void:
	if _session.state == CoopSession.State.LOADING:
		_session.changed.disconnect(_drop_during_load)
		_session.leave()


func _run_capacity() -> void:
	if _role == "host":
		_check(_session.host(_port) == OK, "Host opened a five-seat lobby")
		await _until(func(): return _session.roster.size() == 5)
		print("READY full")
		await create_timer(14.0).timeout
		_check(_session.roster.size() == 5, "A sixth peer could not take a seat")
		_session.leave()
		await _until(func(): return _session.state == CoopSession.State.OFFLINE)
	elif _role == "extra":
		_check(_session.join(_host, _port) == OK, "Sixth peer attempts a join")
		await _until(func(): return _session.state == CoopSession.State.OFFLINE)
		_check("open seats" in _session.status or "lobby is full" in _session.status,
			"Transport or lobby refusal gives the sixth peer an actionable message")
	else:
		_check(_session.join(_host, _port) == OK, "Guest opens connection to the five-seat lobby")
		await _until(func(): return _session.state == CoopSession.State.LOBBY and _session.roster.size() == 5)
		_check(_session.roster.has(_session.local_peer_id()), "Guest sees its own seat in a full lobby")
		await scene_changed


func _until(condition: Callable) -> void:
	while not condition.call():
		await process_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		_failed = true
