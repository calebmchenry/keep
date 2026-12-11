extends Control

const MAX_MODE_LIST_HEIGHT := 190.0

@export var modes: Array[GameMode]

var session_notice := ""

@onready var _mode_list: VBoxContainer = %ModeList
@onready var _mode_scroll: ScrollContainer = %ModeScroll
@onready var _quit: Button = %Quit
@onready var _status: Label = %Status


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not session_notice.is_empty():
		_status.text = session_notice
		_status.show()
	_quit.pressed.connect(get_tree().quit)
	var first_button: Button
	for mode in modes:
		if mode == null or mode.scene == null:
			continue
		var button := _add_mode(mode)
		if first_button == null:
			first_button = button
	_mode_list.minimum_size_changed.connect(_update_mode_list_height)
	_update_mode_list_height()
	if first_button != null:
		first_button.grab_focus()
	else:
		_quit.grab_focus()


func _update_mode_list_height() -> void:
	_mode_scroll.custom_minimum_size.y = minf(
		_mode_list.get_combined_minimum_size().y, MAX_MODE_LIST_HEIGHT
	)


func _add_mode(mode: GameMode) -> Button:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override(&"separation", 8)
	_mode_list.add_child(entry)

	var button := Button.new()
	button.text = mode.title
	button.accessibility_description = mode.description
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 54
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(_start_mode.bind(mode))
	entry.add_child(button)

	var description := Label.new()
	description.text = mode.description
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	entry.add_child(description)
	return button


func _start_mode(mode: GameMode) -> void:
	var error := get_tree().change_scene_to_packed(mode.scene)
	if error != OK:
		_status.text = "Could not start %s." % mode.title
		_status.show()
		push_error("Could not start %s: %s" % [mode.title, error_string(error)])
