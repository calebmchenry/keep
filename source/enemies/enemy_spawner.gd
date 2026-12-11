extends Node3D

signal all_waves_cleared(wave_count: int)
signal enemy_killed(source_id: int, gold_reward: int)
signal enemy_spawned(enemy: BasicEnemy)

enum Phase { COUNTDOWN, ACTIVE, INTERMISSION, FINISHED }

const SHAMBLER_SCENE := preload("res://source/enemies/basic_enemy.tscn")
const HURLER_SCENE := preload("res://source/enemies/magma_hurler.tscn")
# Each group lists its Shambler and Magma Hurler counts. The interval is in seconds.
const WAVES := [
	{ "interval": 9.5, "groups": [Vector2i(4, 0), Vector2i(4, 0)] },
	{ "interval": 9.0, "groups": [Vector2i(5, 0), Vector2i(5, 0)] },
	{ "interval": 8.5, "groups": [Vector2i(5, 0), Vector2i(6, 1)] },
	{ "interval": 8.0, "groups": [Vector2i(5, 0), Vector2i(4, 1), Vector2i(4, 1)] },
	{ "interval": 7.5, "groups": [Vector2i(6, 1), Vector2i(5, 0), Vector2i(5, 1)] },
	{ "interval": 7.0, "groups": [Vector2i(6, 1), Vector2i(6, 1), Vector2i(6, 1)] },
	{ "interval": 6.5, "groups": [Vector2i(7, 1), Vector2i(7, 1), Vector2i(6, 2)] },
	{ "interval": 6.0, "groups": [Vector2i(7, 1), Vector2i(6, 1), Vector2i(6, 1), Vector2i(4, 1)] },
	{ "interval": 5.5, "groups": [Vector2i(7, 1), Vector2i(7, 1), Vector2i(6, 2), Vector2i(6, 1)] },
	{ "interval": 5.0, "groups": [Vector2i(8, 1), Vector2i(7, 2), Vector2i(7, 1), Vector2i(7, 2)] },
]

@export var spawn_points: Array[Marker3D]
## One route per spawn point, in the same order. Each route's Marker3D children are its waypoints.
@export var spawn_routes: Array[Node3D]
@export var objective: CombatHitbox
@export var healer_interaction: NpcInteraction
@export var skill_vendor: NpcInteraction
## Maximum horizontal distance from a spawn marker for enemies in a group.
@export_range(4.0, 20.0, 0.5, "or_greater", "suffix:m") var group_spawn_radius := 5.0
@export_range(0.1, 60.0, 0.1, "or_greater", "suffix:s") var first_spawn_delay := 20.0
@export_range(0.1, 60.0, 0.1, "or_greater", "suffix:s") var next_wave_delay := 5.0

@onready var _timer: Timer = $SpawnTimer
@onready var _wave_status: Label = $SpawnStatus/WaveStatus

var start_automatically := true
var presentation_only := false
var _running := false

var _phase := Phase.COUNTDOWN
var _wave_index := 0
var _next_group := 0
var _next_spawn := 0
var _enemies_remaining := 0


func _ready() -> void:
	set_process(false)
	if presentation_only:
		return
	if spawn_points.is_empty() or spawn_points.size() != spawn_routes.size():
		push_error("EnemySpawner requires at least one spawn point and a route for each spawn point.")
		return
	_timer.timeout.connect(_on_spawn_timeout)
	objective.resources.died.connect(_on_objective_died)
	healer_interaction.interacted.connect(_start_next_wave)
	healer_interaction.npc.resources.died.connect(_restore_healer_during_intermission, CONNECT_DEFERRED)
	if start_automatically:
		start_campaign()


func start_campaign() -> void:
	if not presentation_only and not _running:
		_running = true
		_start_countdown(first_spawn_delay)


func _process(_delta: float) -> void:
	_wave_status.text = "Wave %d / %d begins in %ds" % [_wave_index + 1, WAVES.size(), ceili(_timer.time_left)]


func _start_countdown(delay: float) -> void:
	_phase = Phase.COUNTDOWN
	skill_vendor.show()
	_timer.start(delay)
	_process(0.0)
	_wave_status.show()
	set_process(true)


func _start_next_wave() -> void:
	if _phase != Phase.INTERMISSION:
		return
	healer_interaction.enabled = false
	_wave_index += 1
	_start_countdown(next_wave_delay)


func _on_spawn_timeout() -> void:
	var wave: Dictionary = WAVES[_wave_index]
	var groups: Array = wave.groups
	if _phase == Phase.COUNTDOWN:
		_phase = Phase.ACTIVE
		skill_vendor.hide()
		set_process(false)
		_next_group = 0
		for group: Vector2i in groups:
			_enemies_remaining += group.x + group.y
		_show_remaining()
	_spawn_group(groups[_next_group])
	_next_group += 1
	if _next_group < groups.size():
		_timer.start(wave.interval)


func _spawn_group(group: Vector2i) -> void:
	var center := spawn_points[_next_spawn].global_position
	var positions := _group_spawn_positions(center, group.x + group.y)
	var waypoints: Array[Vector3] = []
	for waypoint in spawn_routes[_next_spawn].get_children():
		if waypoint is Marker3D:
			waypoints.append(waypoint.global_position)
	for index in positions.size():
		var enemy_scene := SHAMBLER_SCENE if index < group.x else HURLER_SCENE
		var enemy := enemy_scene.instantiate() as BasicEnemy
		enemy.position = to_local(positions[index])
		enemy.objective = objective
		enemy.route.assign(waypoints)
		add_child(enemy)
		enemy.resources.died.connect(_on_enemy_defeated, CONNECT_ONE_SHOT)
		enemy_spawned.emit(enemy)
		enemy.resources.damaged_by.connect(_on_enemy_damaged.bind(enemy))
	_next_spawn = (_next_spawn + 1) % spawn_points.size()


func _on_enemy_damaged(source_id: int, enemy: BasicEnemy) -> void:
	if _phase == Phase.ACTIVE and enemy.resources.is_dead():
		enemy_killed.emit(source_id, enemy.gold_reward)


func _group_spawn_positions(center: Vector3, count: int) -> Array[Vector3]:
	var positions: Array[Vector3] = [_grounded_spawn_position(center)]
	var start_angle := randf() * TAU
	# Give each outer enemy a sector so random offsets still leave room between them.
	for index in range(count - 1):
		var angle := start_angle + (index + randf_range(-0.2, 0.2)) * TAU / (count - 1)
		var distance := randf_range(0.55, 1.0) * group_spawn_radius
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * distance
		positions.append(_grounded_spawn_position(center + offset))
	return positions


func _grounded_spawn_position(spawn_position: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(
		spawn_position + Vector3.UP * 3.0,
		spawn_position + Vector3.DOWN * 3.0,
		ProjectileAim.WORLD_LAYER
	)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		spawn_position.y = hit.position.y + 0.05
	return spawn_position


func _on_enemy_defeated() -> void:
	if _phase != Phase.ACTIVE:
		return
	_enemies_remaining -= 1
	if _enemies_remaining == 0:
		_finish_wave.call_deferred()
	else:
		_show_remaining()


func _show_remaining() -> void:
	_wave_status.text = "Wave %d / %d   ·   %d remaining" % [_wave_index + 1, WAVES.size(), _enemies_remaining]


func _finish_wave() -> void:
	if not is_inside_tree() or _phase != Phase.ACTIVE:
		return
	if _wave_index + 1 == WAVES.size():
		_phase = Phase.FINISHED
		_wave_status.hide()
		all_waves_cleared.emit(WAVES.size())
		return
	_phase = Phase.INTERMISSION
	skill_vendor.show()
	_restore_healer_during_intermission()
	healer_interaction.enabled = true
	_wave_status.text = "Wave %d cleared   ·   Shop for skills or talk to the healer to start wave %d" % [
		_wave_index + 1, _wave_index + 2,
	]


func _restore_healer_during_intermission() -> void:
	# A fallen healer would leave the player unable to start the next wave.
	var resources := healer_interaction.npc.resources
	if _phase == Phase.INTERMISSION and resources.is_dead():
		resources.reset_health()


func _on_objective_died() -> void:
	_phase = Phase.FINISHED
	_timer.stop()
	set_process(false)
	_wave_status.hide()
	healer_interaction.enabled = false
	skill_vendor.hide()
