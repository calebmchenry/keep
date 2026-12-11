class_name PlayerSkills
extends Node

signal cast_started(skill: SkillDefinition)
signal cast_completed(skill: SkillDefinition)
signal cast_interrupted(skill: SkillDefinition)
signal cast_rejected(skill: SkillDefinition, reason: Rejection)

enum Rejection { TOO_EARLY, COOLDOWN, RESOURCE, DEAD, INVALID_AIM, STUNNED }

class AttackSpeedModifier:
	var multiplier: float
	var expires_at: float

	func _init(rate: float, expiry: float) -> void:
		multiplier = rate
		expires_at = expiry

const SLOT_ACTIONS: Array[StringName] = [&"skill_1", &"skill_2", &"skill_3", &"skill_4"]
const MIN_ATTACK_SPEED := 0.5
const MAX_ATTACK_SPEED := 2.0

@export var resources: PlayerResources
@export var aim: ProjectileAim
@export var loadout: Array[SkillDefinition]
## Continue auto-attacking only while the original target stays selected and in range.
@export var require_auto_attack_target := false

var local_input := true
var presentation_only := false
@export_range(0.0, 1.0, 0.01, "suffix:s") var queue_window := 0.35

var auto_attack_skill: SkillDefinition:
	get:
		return _auto_attack_skill
var active_skill: SkillDefinition:
	get:
		return _active_skill
var active_ground_point: Vector3:
	get:
		return _active_ground_point if _active_skill != null else Vector3.INF
var queued_skill: SkillDefinition:
	get:
		return _queued_skill
## Scheduled activation and recovery time for the current cast, in seconds.
var active_action_duration: float:
	get:
		return _ready_at - _cast_started_at if _active_skill != null else 0.0
var cast_progress: float:
	get:
		if _active_skill == null or _cast_ends_at <= _cast_started_at:
			return 0.0
		return clampf(inverse_lerp(_cast_started_at, _cast_ends_at, _clock), 0.0, 1.0)
var recovery_remaining: float:
	get:
		return maxf(_ready_at - _clock, 0.0) if _active_skill == null else 0.0
var recovery_fraction_remaining: float:
	get:
		return recovery_remaining / _recovery_duration if _recovery_duration > 0.0 else 0.0
## Effective rate for the next cast. 1.0 is the authored speed.
var attack_speed: float:
	get:
		# Sum in log space so strong opposing modifiers can offset each other.
		var log_rate := 0.0
		for modifier in _attack_speed_modifiers.values():
			log_rate += log(modifier.multiplier)
		return clampf(exp(log_rate), MIN_ATTACK_SPEED, MAX_ATTACK_SPEED)

var _active_skill: SkillDefinition
var _active_ground_point := Vector3.INF
var _active_free_swing := false
var _auto_attack_skill: SkillDefinition
var _auto_attack_target: CombatHitbox
var _release_effect: Callable
var _queued_skill: SkillDefinition
var _queued_ground_point := Vector3.INF
var _aimed_skill: SkillDefinition
var _aim_action: StringName
var _released_ground_skill: SkillDefinition
var _released_ground_ray: PhysicsRayQueryParameters3D
var _finishing_cast := false
var _clock := 0.0
var _casting_locked_until := 0.0
var _cast_started_at := 0.0
var _cast_ends_at := 0.0
var _ready_at := 0.0
var _recovery_duration := 0.0
var _recovering_from_auto_attack := false
var _cooldown_ends: Dictionary[SkillDefinition, float] = {}
var _attack_speed_modifiers: Dictionary[StringName, AttackSpeedModifier] = {}


func _ready() -> void:
	if not local_input or presentation_only:
		set_process_input(false)
		set_process_unhandled_input(false)
	if presentation_only:
		set_physics_process(false)
		return
	resources.died.connect(_on_died)
	if require_auto_attack_target and aim != null:
		aim.target_changed.connect(_validate_auto_attack_target)
	if local_input:
		get_window().focus_exited.connect(_cancel_ground_targeting)


func _input(event: InputEvent) -> void:
	if _aimed_skill == null or not event.is_action_released(_aim_action):
		return
	# Freeze the cursor ray now and intersect the physics world on the next tick.
	_released_ground_skill = _aimed_skill
	_released_ground_ray = aim.ground_cursor_ray()
	_clear_ground_preview()
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	for slot in mini(loadout.size(), SLOT_ACTIONS.size()):
		var skill := loadout[slot]
		var action := SLOT_ACTIONS[slot]
		if skill == null or not event.is_action_pressed(action):
			continue
		if skill.targeting == SkillDefinition.Targeting.GROUND and aim != null and not resources.is_dead():
			_aimed_skill = skill
			_aim_action = action
		else:
			if skill.auto_attack and aim != null and aim.selected_target == null:
				aim.select_next_target()
			request_cast(skill)
		get_viewport().set_input_as_handled()
		return


func _physics_process(delta: float) -> void:
	_clock += delta
	for source in _attack_speed_modifiers.keys():
		if _attack_speed_modifiers[source].expires_at <= _clock:
			_attack_speed_modifiers.erase(source)
	for skill in _cooldown_ends.keys():
		if _cooldown_ends[skill] <= _clock:
			_cooldown_ends.erase(skill)
	_validate_auto_attack_target()
	if _active_skill != null and _clock >= _cast_ends_at:
		_finish_cast()
	if _queued_skill != null and _clock >= _ready_at:
		var skill := _queued_skill
		var point := _queued_ground_point
		_queued_skill = null
		_request_cast(skill, point)
	if _released_ground_skill != null:
		var skill := _released_ground_skill
		var hit := aim.intersect_ground(_released_ground_ray)
		_released_ground_skill = null
		_released_ground_ray = null
		_request_cast(skill, hit.get("position", Vector3.INF))
	if _aimed_skill != null:
		aim.update_ground_marker(_aimed_skill)
	_try_auto_attack()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_cancel_ground_targeting()


func _clear_ground_preview() -> void:
	if _aimed_skill != null:
		aim.update_ground_marker(null)
	_aimed_skill = null
	_aim_action = &""


func _cancel_ground_targeting() -> void:
	_clear_ground_preview()
	_released_ground_skill = null
	_released_ground_ray = null


func cooldown_remaining(skill: SkillDefinition) -> float:
	return maxf(_cooldown_ends.get(skill, 0.0) - _clock, 0.0)


## Distinct sources multiply. Reapplying a source replaces its modifier and
## refreshes its duration. Zero duration lasts until removal or death.
func set_attack_speed_modifier(source: StringName, multiplier: float, duration := 0.0) -> bool:
	if source.is_empty() or not is_finite(multiplier) or multiplier <= 0.0 \
			or not is_finite(duration) or duration < 0.0:
		return false
	if resources.is_node_ready() and resources.is_dead():
		return false
	var expiry := _clock + duration if duration > 0.0 else INF
	_attack_speed_modifiers[source] = AttackSpeedModifier.new(multiplier, expiry)
	return true


func remove_attack_speed_modifier(source: StringName) -> void:
	_attack_speed_modifiers.erase(source)


## Interrupt the current cast and prevent new casts for the given duration.
func lock_casting(duration: float) -> void:
	if not is_finite(duration) or duration <= 0.0 or resources.is_dead():
		return
	_casting_locked_until = maxf(_casting_locked_until, _clock + duration)
	_cancel_ground_targeting()
	_queued_skill = null
	if _active_skill != null:
		_interrupt_cast()


## Returns true if the skill starts, takes the queue slot, or enables auto-attack.
func request_cast(skill: SkillDefinition) -> bool:
	return request_cast_at(skill, aim.ground_point if aim != null else Vector3.INF)


func request_cast_at(skill: SkillDefinition, point: Vector3) -> bool:
	return not presentation_only and _request_cast(skill, point)


func clear_player_input() -> void:
	_cancel_ground_targeting()
	_queued_skill = null
	_auto_attack_skill = null
	_auto_attack_target = null
	if _active_skill != null and _active_skill.auto_attack and not _active_free_swing:
		_interrupt_cast()


func apply_owner_state(cooldowns: Array, active: int, queued: int, repeating: int) -> void:
	for slot in loadout.size():
		var skill := loadout[slot]
		if skill != null:
			_cooldown_ends[skill] = _clock + float(cooldowns[slot])
	_active_skill = loadout[active] if active >= 0 else null
	_queued_skill = loadout[queued] if queued >= 0 else null
	_auto_attack_skill = loadout[repeating] if repeating >= 0 else null


func _request_cast(skill: SkillDefinition, ground_point: Vector3) -> bool:
	if skill == null:
		return false
	if resources.is_dead():
		return _reject(skill, Rejection.DEAD)
	if _clock < _casting_locked_until:
		return _reject(skill, Rejection.STUNNED)
	var free_swing := false
	if skill.auto_attack:
		if require_auto_attack_target:
			_validate_auto_attack_target()
			var target := aim.selected_target if aim != null else null
			if target != null and skill.is_target_in_range(aim, target):
				_auto_attack_target = target
			elif skill is MeleeSkill:
				free_swing = true
			else:
				return _reject(skill, Rejection.INVALID_AIM)
		if not free_swing:
			_auto_attack_skill = skill
			_try_auto_attack()
			return true
	if skill.targeting == SkillDefinition.Targeting.GROUND:
		if aim == null:
			return _reject(skill, Rejection.INVALID_AIM)
		ground_point = aim.resolve_ground_target(skill, ground_point).get("position", Vector3.INF)
		if not skill.is_ground_point_valid(aim, ground_point):
			return _reject(skill, Rejection.INVALID_AIM)
	else:
		ground_point = Vector3.INF
	if _can_start_cast(not free_swing):
		if cooldown_remaining(skill) > 0.0:
			return _reject(skill, Rejection.COOLDOWN)
		return _start_cast(skill, ground_point, free_swing)

	var cooldown_end: float = _cooldown_ends.get(skill, 0.0)
	if skill == _active_skill:
		cooldown_end = _cast_ends_at + skill.cooldown
	if cooldown_end > _ready_at:
		return _reject(skill, Rejection.COOLDOWN)
	if queue_window <= 0.0 or _ready_at - _clock > queue_window:
		return _reject(skill, Rejection.TOO_EARLY)
	# The current effect may fund this cast. Check affordability when it starts.
	_queued_skill = skill
	_queued_ground_point = ground_point
	return true


func _can_start_cast(allow_auto_attack_interrupt := false) -> bool:
	if _finishing_cast or _clock < _casting_locked_until:
		return false
	if _active_skill != null:
		return allow_auto_attack_interrupt and _active_skill.auto_attack
	return _clock >= _ready_at or (allow_auto_attack_interrupt and _recovering_from_auto_attack)


func _try_auto_attack() -> void:
	if _auto_attack_skill != null and _queued_skill == null and _can_start_cast() \
			and cooldown_remaining(_auto_attack_skill) <= 0.0:
		_start_cast(_auto_attack_skill)


func _validate_auto_attack_target() -> void:
	if not require_auto_attack_target or _auto_attack_skill == null:
		return
	var target := aim.selected_target
	if target != null and target == _auto_attack_target and _auto_attack_skill.is_target_in_range(aim, target):
		return
	var stopped_attack := _auto_attack_skill
	_auto_attack_skill = null
	_auto_attack_target = null
	if _active_skill == stopped_attack and not _active_free_swing:
		_interrupt_cast()


func _start_cast(skill: SkillDefinition, ground_point := Vector3.INF, free_swing := false) -> bool:
	var caster := get_parent() as Node3D
	var effect := (skill as MeleeSkill).prepare_free_swing(caster, resources) if free_swing \
		else skill.prepare_cast(caster, resources, ground_point)
	if not effect.is_valid():
		return false if skill.auto_attack else _reject(skill, Rejection.INVALID_AIM)
	if not resources.can_spend(skill.cost_pool, skill.cost):
		return false if skill.auto_attack else _reject(skill, Rejection.RESOURCE)
	if _active_skill != null:
		_interrupt_cast()
	_active_skill = skill
	_active_free_swing = free_swing
	_active_ground_point = ground_point
	_release_effect = effect
	_recovering_from_auto_attack = false
	# Keep the timing sampled here through impact and recovery.
	var speed := attack_speed
	_cast_started_at = _clock
	_cast_ends_at = _clock + skill.cast_time / speed
	_recovery_duration = skill.after_cast / speed
	_ready_at = _cast_ends_at + _recovery_duration
	if not resources.try_spend(skill.cost_pool, skill.cost):
		_active_skill = null
		_release_effect = Callable()
		_ready_at = _clock
		return false if skill.auto_attack else _reject(skill, Rejection.RESOURCE)
	if _active_skill != null:
		cast_started.emit(skill)
	if _active_skill != null and _clock >= _cast_ends_at \
			and (not skill.resolves_on_physics_tick() or Engine.is_in_physics_frame()):
		_finish_cast()
	return true


func _finish_cast() -> void:
	var skill := _active_skill
	var effect := _release_effect
	_active_skill = null
	_release_effect = Callable()
	_ready_at = _clock + _recovery_duration
	_recovering_from_auto_attack = skill.auto_attack
	_cooldown_ends[skill] = _clock + skill.cooldown
	_finishing_cast = true
	if effect.call():
		cast_completed.emit(skill)
	elif not skill.auto_attack:
		_reject(skill, Rejection.INVALID_AIM)
	_finishing_cast = false


func _reject(skill: SkillDefinition, reason: Rejection) -> bool:
	cast_rejected.emit(skill, reason)
	return false


func _interrupt_cast() -> void:
	var interrupted := _active_skill
	_active_skill = null
	_release_effect = Callable()
	_ready_at = _clock
	_recovering_from_auto_attack = false
	if interrupted != null:
		cast_interrupted.emit(interrupted)


func _on_died() -> void:
	_cancel_ground_targeting()
	_casting_locked_until = 0.0
	_queued_skill = null
	_auto_attack_skill = null
	_auto_attack_target = null
	_attack_speed_modifiers.clear()
	_interrupt_cast()
