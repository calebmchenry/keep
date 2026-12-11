extends CanvasLayer

const BACKDROP := preload("res://assets/title/crown_terrace.webp")

@onready var _session: CoopSession = get_parent()

var _screen := Control.new()
var _body := VBoxContainer.new()
var _connection := VBoxContainer.new()
var _seats := VBoxContainer.new()
var _address := LineEdit.new()
var _port := LineEdit.new()
var _class_choice := OptionButton.new()
var _ready_button := CheckButton.new()
var _roster := Label.new()
var _status := Label.new()
var _start: Button
var _back: Button
var _leave: Button


func _ready() -> void:
	add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := TextureRect.new()
	_screen.add_child(backdrop)
	backdrop.texture = BACKDROP
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.045, 0.055, 0.075, 0.82)
	_screen.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	_screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(_body)
	_body.custom_minimum_size.x = 390
	_body.add_theme_constant_override(&"separation", 9)
	var title := Label.new()
	title.text = "Private Co-op"
	title.add_theme_font_size_override(&"font_size", 34)
	_body.add_child(title)

	_body.add_child(_connection)
	_connection.add_theme_constant_override(&"separation", 6)
	_address.placeholder_text = "Host IPv4 address"
	_address.accessibility_name = "Host IPv4 address"
	_connection.add_child(_address)
	var port_row := HBoxContainer.new()
	_connection.add_child(port_row)
	var caption := Label.new()
	caption.text = "UDP port"
	port_row.add_child(caption)
	_port.text = str(CoopSession.DEFAULT_PORT)
	_port.max_length = 5
	_port.accessibility_name = "UDP port"
	port_row.add_child(_port)
	var connect_row := HBoxContainer.new()
	_connection.add_child(connect_row)
	_button(connect_row, "Host", func(): _session.host(_read_port()))
	_button(connect_row, "Join by IP", func(): _session.join(_address.text, _read_port()))
	_address.text_submitted.connect(func(_value: String): _session.join(_address.text, _read_port()))

	_body.add_child(_seats)
	for entry in CoopSession.CLASS_NAMES:
		_class_choice.add_item(entry)
	_class_choice.accessibility_name = "Character class"
	_class_choice.item_selected.connect(func(index: int): _session.set_choice(index, false))
	_seats.add_child(_class_choice)
	_ready_button.text = "Ready"
	_ready_button.toggled.connect(func(pressed: bool): _session.set_choice(_class_choice.selected, pressed))
	_seats.add_child(_ready_button)
	_roster.custom_minimum_size.y = 132
	_seats.add_child(_roster)

	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(390, 38)
	_body.add_child(_status)
	_start = _button(_body, "Start match", _on_start)
	_leave = _button(_body, "Leave session", func(): _session.leave())
	_back = _button(_body, "Main menu", func(): _session.leave(true))
	_session.changed.connect(_refresh)
	_refresh()


func _button(parent: Container, label: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size.y = 32
	parent.add_child(button)
	button.pressed.connect(action)
	return button


func _read_port() -> int:
	return _port.text.to_int() if _port.text.is_valid_int() else 0


func _on_start() -> void:
	if _session.state == CoopSession.State.RESULTS:
		_session.back_to_lobby()
	else:
		_session.start_match()


func _refresh() -> void:
	var state := _session.state
	var local_id := _session.local_peer_id()
	_screen.visible = state != CoopSession.State.PLAYING
	_connection.visible = state == CoopSession.State.OFFLINE
	_seats.visible = state == CoopSession.State.LOBBY
	_back.visible = state != CoopSession.State.CLOSING
	_leave.visible = state not in [CoopSession.State.OFFLINE, CoopSession.State.CLOSING]
	_leave.text = "Cancel join" if state == CoopSession.State.CONNECTING else "Leave session"
	_start.visible = local_id == 1 and state in [CoopSession.State.LOBBY, CoopSession.State.RESULTS]
	_start.text = "Return to lobby" if state == CoopSession.State.RESULTS else "Start match"
	_start.disabled = state != CoopSession.State.RESULTS and not _session.can_start()
	_status.text = _session.status
	if state == CoopSession.State.LOBBY:
		var own: Dictionary = _session.roster[local_id]
		_class_choice.select(own["class"])
		_ready_button.set_pressed_no_signal(own.ready)
		var players := _session.roster.values()
		players.sort_custom(func(a: Dictionary, b: Dictionary): return a.seat < b.seat)
		var lines := PackedStringArray(["Players (%d/%d)" % [players.size(), CoopSession.MAX_PLAYERS]])
		for entry in players:
			var label := "Host" if entry.seat == 1 else "Player %d" % entry.seat
			if entry.seat == own.seat:
				label += " (you)"
			lines.append("%s  ·  %s  ·  %s" % [
				label, CoopSession.CLASS_NAMES[entry["class"]], "Ready" if entry.ready else "Choosing",
			])
		_roster.text = "\n".join(lines)
