extends Node3D

@export var defenders: Node3D

var presentation_only := false
var start_automatically := true

@onready var _pickup: Area3D = $Pickup
@onready var _crystal: Node3D = $Pickup/Crystal
@onready var _lifetime: Timer = $Lifetime
@onready var _message_timer: Timer = $MessageTimer
@onready var _banner: PanelContainer = $Announcement/Banner
@onready var _title: Label = %Title
@onready var _hint: Label = %Hint


func _enter_tree() -> void:
	if not start_automatically or presentation_only:
		$SpawnTimer.autostart = false


func _ready() -> void:
	set_process(false)
	if presentation_only:
		return
	$SpawnTimer.timeout.connect(_spawn)
	_lifetime.timeout.connect(_expire)
	_message_timer.timeout.connect(_banner.hide)
	_pickup.body_entered.connect(_collect)


func start_schedule() -> void:
	if not presentation_only:
		$SpawnTimer.start()


func _process(_delta: float) -> void:
	var elapsed := _lifetime.wait_time - _lifetime.time_left
	_crystal.rotation.y = elapsed * 0.9
	_crystal.position.y = 1.45 + sin(elapsed * 2.6) * 0.16
	var seconds := ceili(_lifetime.time_left)
	_title.text = "Revival Ward appeared   ·   %d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _spawn() -> void:
	var ray := PhysicsRayQueryParameters3D.create(
		global_position + Vector3.UP * 5.0,
		global_position + Vector3.DOWN * 5.0,
		ProjectileAim.WORLD_LAYER
	)
	var ground := get_world_3d().direct_space_state.intersect_ray(ray)
	if ground.is_empty():
		return
	_pickup.global_position = ground.position
	_pickup.show()
	_pickup.set_deferred(&"monitoring", true)
	_lifetime.start()
	_message_timer.stop()
	_hint.show()
	_banner.show()
	_process(0.0)
	set_process(true)


func _collect(body: Node3D) -> void:
	var player := body as KeepPlayer
	if not _pickup.visible or player == null or player.resources.is_dead():
		return
	_despawn()
	var revived := 0
	for child in defenders.get_children():
		var defender := child as CastleDefender
		if defender != null and defender.role != CastleDefender.Role.KING and defender.resources.is_dead():
			defender.resources.reset_health()
			revived += 1
	match revived:
		0: _show_result("No fallen defenders to revive")
		1: _show_result("1 defender revived")
		_: _show_result("%d defenders revived" % revived)


func _expire() -> void:
	_despawn()
	_show_result("The Revival Ward faded")


func _despawn() -> void:
	_pickup.hide()
	_pickup.set_deferred(&"monitoring", false)
	_lifetime.stop()
	set_process(false)


func _show_result(message: String) -> void:
	_title.text = message
	_hint.hide()
	_message_timer.start()



func presentation_state() -> Array:
	return [_pickup.visible, _pickup.global_position, _crystal.position.y, _crystal.rotation.y,
		_banner.visible, _title.text, _hint.visible]


func apply_presentation(state: Array) -> void:
	_pickup.visible = state[0]
	_pickup.global_position = state[1]
	_crystal.position.y = state[2]
	_crystal.rotation.y = state[3]
	_banner.visible = state[4]
	_title.text = state[5]
	_hint.visible = state[6]
