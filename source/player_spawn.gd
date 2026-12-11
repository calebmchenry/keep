extends Marker3D

const PLAYER_SCENE := preload("res://source/player.tscn")

@export var camera_pitch_offset := 0.0
@export var king: CastleDefender
@export var skill_vendor: NpcInteraction
@export_file("*.tscn") var title_scene_path: String

@onready var _menu: CanvasLayer = $ClassSelection
@onready var _pause_menu: CanvasLayer = $PauseMenu
@onready var _skill_shop: SkillShop = $SkillShop
@onready var _respawn_timer: Timer = $RespawnTimer
@onready var _respawn_countdown: Label = $RespawnStatus/Countdown

var _player: KeepPlayer
var _player_source_ids: Dictionary[int, bool] = {}
var _paused_world := false


func _ready() -> void:
	_bind_class(%Warrior, KeepPlayer.CharacterClass.WARRIOR)
	_bind_class(%Ranger, KeepPlayer.CharacterClass.RANGER)
	_bind_class(%Caster, KeepPlayer.CharacterClass.CASTER)
	%Restart.pressed.connect(_restart)
	if not title_scene_path.is_empty():
		for button: Button in [%ClassBack, %ReturnToTitle]:
			button.pressed.connect(_return_to_title)
			button.show()
	_respawn_timer.timeout.connect(_respawn)
	_skill_shop.close_requested.connect(_close_skill_shop)
	if skill_vendor != null:
		skill_vendor.interacted.connect(_open_skill_shop)
	if king != null:
		king.resources.died.connect(_show_defeat, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
	set_process_input(false)
	set_process(false)
	%Warrior.grab_focus()
	_pause_world()


func _exit_tree() -> void:
	_resume_world()


func _process(_delta: float) -> void:
	_respawn_countdown.text = "Respawning in %d" % ceili(_respawn_timer.time_left)


func _input(event: InputEvent) -> void:
	if _skill_shop.visible and (event.is_action_pressed(&"interact") or event.is_action_pressed(&"ui_cancel")):
		get_viewport().set_input_as_handled()
		_close_skill_shop()
		return
	if not event.is_action_pressed(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _pause_menu.visible:
		_pause_menu.hide()
		_resume_world()
	elif not get_tree().paused:
		_pause_world()
		_pause_menu.show()
		%Restart.grab_focus()


func _bind_class(button: Button, character_class: KeepPlayer.CharacterClass) -> void:
	var accent := KeepPlayer.CLASS_COLORS[character_class].lightened(0.38)
	for font_color in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color"]:
		button.add_theme_color_override(font_color, accent)
	button.pressed.connect(_spawn.bind(character_class))


func _spawn(character_class: KeepPlayer.CharacterClass) -> void:
	if _menu.is_queued_for_deletion():
		return
	_menu.hide()
	_menu.queue_free()
	_spawn_player(character_class)
	_resume_world()
	set_process_input(true)


func _spawn_player(character_class: KeepPlayer.CharacterClass, progression: SkillProgression = null) -> void:
	_player = PLAYER_SCENE.instantiate() as KeepPlayer
	_player.character_class = character_class
	_player.progression = progression
	_player.transform = transform
	_player.camera_pitch.rotation.x += camera_pitch_offset
	get_parent().add_child(_player)
	# Projectiles carry their original caster's ID, even across respawns.
	_player_source_ids[_player.resources.get_instance_id()] = true
	_player.resources.died.connect(_on_player_died, CONNECT_ONE_SHOT)


func award_kill_gold(source_id: int, gold_reward: int) -> void:
	if _player_source_ids.has(source_id):
		_player.progression.earn_gold(gold_reward)


func _open_skill_shop() -> void:
	if get_tree().paused or not is_instance_valid(_player) or _player.resources.is_dead():
		return
	_pause_world()
	_skill_shop.open(_player.progression)


func _close_skill_shop() -> void:
	_skill_shop.hide()
	_resume_world()


func _on_player_died() -> void:
	_respawn_timer.start()
	_process(0.0)
	_respawn_countdown.show()
	set_process(true)


func _respawn() -> void:
	var character_class := _player.character_class
	var progression := _player.progression
	get_parent().remove_child(_player)
	_player.queue_free()
	_spawn_player(character_class, progression)
	_respawn_countdown.hide()
	set_process(false)


func _show_defeat() -> void:
	_show_result("Game Over", "The king has fallen.")


func show_victory(wave_count: int) -> void:
	_show_result("Victory", "All %d waves cleared. The keep stands." % wave_count)


func _show_result(title: String, detail: String) -> void:
	_pause_world()
	_skill_shop.hide()
	set_process_input(false)
	_respawn_timer.stop()
	_respawn_countdown.hide()
	set_process(false)
	if is_instance_valid(_menu):
		_menu.hide()
	%PauseTitle.text = title
	%ResultDetail.text = detail
	%ResultDetail.show()
	%ResumeHint.hide()
	_pause_menu.show()
	%Restart.grab_focus()


func _restart() -> void:
	var error := get_tree().reload_current_scene()
	if error != OK:
		push_error("Could not restart the current scene: %s" % error_string(error))


func _return_to_title() -> void:
	var error := get_tree().change_scene_to_file(title_scene_path)
	if error != OK:
		push_error("Could not return to the title screen: %s" % error_string(error))


func _pause_world() -> void:
	if not get_tree().paused:
		_paused_world = true
		get_tree().paused = true


func _resume_world() -> void:
	if _paused_world:
		get_tree().paused = false
		_paused_world = false
