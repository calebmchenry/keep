class_name CoopPlayerView
extends Node

signal cast_confirmed(slot: int)

const SHOP_SCENE := preload("res://source/skills/skill_shop.tscn")
const MOVE_ACTIONS := [&"strafe_left", &"strafe_right", &"move_forward", &"move_backward", &"walk", &"sprint"]

var session: CoopSession
var body: KeepPlayer
var follow: KeepPlayer
var life := 0
var replication: CoopReplication
var _epoch := 0
var _action_sequence := 0
var _motion_sequence := 0
var _focus := true
var _active := false
var _menu := CanvasLayer.new()
var _pause_panel := CenterContainer.new()
var _info := Label.new()
var _shop: SkillShop
var _ground_slot := -1
var _release_slot := -1
var _ground_ray: PhysicsRayQueryParameters3D
var _target_pending := false
var _held_during_menu: Dictionary[StringName, bool] = {}


func _ready() -> void:
	_menu.layer = 8
	add_child(_menu)
	_menu.add_child(_info)
	_info.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_info.offset_top = 34.0
	_info.offset_left = -200.0
	_info.offset_right = 200.0
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info.add_theme_color_override(&"font_color", Color("ffe1a4"))
	_info.add_theme_color_override(&"font_outline_color", Color("13161e"))
	_info.add_theme_constant_override(&"outline_size", 7)
	_menu.add_child(_pause_panel)
	_pause_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	_pause_panel.add_child(panel)
	var buttons := VBoxContainer.new()
	panel.add_child(buttons)
	for label in ["Resume", "Leave session"]:
		var button := Button.new()
		button.text = label
		button.custom_minimum_size = Vector2(230, 44)
		buttons.add_child(button)
		if label == "Resume":
			button.pressed.connect(_toggle_pause)
		else:
			button.pressed.connect(func(): session.leave(true))
	_pause_panel.hide()

	_shop = SHOP_SCENE.instantiate() as SkillShop
	_shop.confirm_remotely = true
	add_child(_shop)
	_shop.close_requested.connect(_close_shop)
	_shop.purchase_requested.connect(_purchase)
	body.aim.target_changed.connect(func(): _target_pending = true)
	body.interaction_requested.connect(func(): _send(CoopMatch.Action.INTERACT))
	get_window().focus_exited.connect(_on_focus_changed.bind(false))
	get_window().focus_entered.connect(_on_focus_changed.bind(true))
	_focus = DisplayServer.get_name() == "headless" or get_window().has_focus()
	_update_input.call_deferred()


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(_delta: float) -> void:
	if is_instance_valid(follow):
		body.global_position = follow.global_position


func _physics_process(_delta: float) -> void:
	if not _active:
		return
	for action in _held_during_menu.keys():
		if not Input.is_action_pressed(action):
			_held_during_menu.erase(action)
	var movement := Vector2(
		_strength(&"strafe_right") - _strength(&"strafe_left"),
		_strength(&"move_backward") - _strength(&"move_forward")
	).limit_length()
	var mode := 2 if _strength(&"sprint") > 0.0 else (1 if _strength(&"walk") > 0.0 else 0)
	_motion_sequence += 1
	session.send_motion(life, _epoch, _motion_sequence, movement, body.facing.rotation.y, mode, body.steer_held)
	if _target_pending:
		_target_pending = false
		_send_target()
	if _release_slot >= 0:
		var skill := body.skills.loadout[_release_slot]
		var hit := body.aim.intersect_ground(_ground_ray)
		if skill != null and not hit.is_empty():
			var resolved := body.aim.resolve_ground_target(skill, hit.position, hit.normal)
			if not resolved.is_empty():
				_send(CoopMatch.Action.CAST, _release_slot, resolved.position)
		_release_slot = -1
		_ground_ray = null
	if _ground_slot >= 0:
		body.aim.update_ground_marker(body.skills.loadout[_ground_slot])


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if _shop.visible:
			_close_shop()
		else:
			_toggle_pause()
	elif _shop.visible and event.is_action_pressed(&"interact"):
		get_viewport().set_input_as_handled()
		_close_shop()
	elif _active and _ground_slot >= 0 and event.is_action_released(PlayerSkills.SLOT_ACTIONS[_ground_slot]):
		_release_slot = _ground_slot
		_ground_ray = body.aim.ground_cursor_ray()
		_ground_slot = -1
		body.aim.update_ground_marker(null)
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event.is_action_pressed(&"jump"):
		_send(CoopMatch.Action.JUMP)
	elif event.is_action_pressed(&"dodge_roll"):
		_send(CoopMatch.Action.DODGE, 0, body.dodge_aim_direction())
	else:
		for slot in PlayerSkills.SLOT_ACTIONS.size():
			var skill := body.skills.loadout[slot]
			if skill == null or not event.is_action_pressed(PlayerSkills.SLOT_ACTIONS[slot]):
				continue
			if skill.targeting == SkillDefinition.Targeting.GROUND:
				_ground_slot = slot
			else:
				if skill.auto_attack and body.aim.selected_target == null:
					body.aim.select_next_target()
				_send_target()
				_send(CoopMatch.Action.CAST, slot)
			get_viewport().set_input_as_handled()
			return


func _send_target() -> void:
	_send(CoopMatch.Action.TARGET, replication.id_for_target(body.aim.selected_target))


func _send(action: int, value := 0, point := Vector3.ZERO) -> void:
	_action_sequence += 1
	session.send_action(life, _epoch, _action_sequence, action, value, point)


func _strength(action: StringName) -> float:
	return 0.0 if _held_during_menu.has(action) else Input.get_action_strength(action)


func _toggle_pause() -> void:
	_pause_panel.visible = not _pause_panel.visible
	_update_input()


func _on_focus_changed(focused: bool) -> void:
	_focus = focused
	_update_input()


func _update_input() -> void:
	if not is_instance_valid(body) or not is_instance_valid(_shop):
		return
	var active := _focus and not _pause_panel.visible and not _shop.visible and not body.resources.is_dead()
	body.set_process_unhandled_input(active)
	body.aim.set_process_unhandled_input(active)
	if _active == active:
		return
	_active = active
	_epoch += 1
	if active:
		for action in MOVE_ACTIONS:
			if Input.is_action_pressed(action):
				_held_during_menu[action] = true
		_send(CoopMatch.Action.ENABLE_INPUT)
	else:
		body._release_camera_drag()
		body.aim.select_target(null)
		body.aim.update_ground_marker(null)
		_ground_slot = -1
		_release_slot = -1
		_ground_ray = null
		_send(CoopMatch.Action.DISABLE_INPUT)


func _purchase(slot: int) -> void:
	_send(CoopMatch.Action.BUY, slot)


func _close_shop() -> void:
	_send(CoopMatch.Action.CLOSE_SHOP)


func apply_event(kind: int, data: Array) -> void:
	match kind:
		CoopReplication.Event.SHOP:
			if data[1]:
				_shop.open(body.progression)
			else:
				_shop.hide()
			_update_input()
		CoopReplication.Event.REJECTED:
			var slot: int = data[1]
			if slot >= 0 and body.skills.loadout[slot] != null:
				body.skills.cast_rejected.emit(body.skills.loadout[slot], data[2])
		CoopReplication.Event.CAST_RELEASED:
			cast_confirmed.emit(data[1])


func apply_owner_state(data: Array) -> void:
	body.resources.apply_presented_pools(data[1], data[2], data[3])
	body.progression.apply_owner_state(data[4], data[5])
	body.skills.apply_owner_state(data[6], data[7], data[8], data[9])
	_info.text = "Respawning in %d" % ceili(data[10]) if data[10] > 0.0 else ""
	_update_input()
