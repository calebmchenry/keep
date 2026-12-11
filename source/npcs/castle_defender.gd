class_name CastleDefender
extends CombatNpc

enum Role { KING, GUARD, ARCHER, HEALER }

const CLASS_SKILLS := preload("res://source/skills/skill_catalog.tres")
const PROJECTILE_SKILL := preload("res://source/projectiles/projectile_skill.gd")
const MEND := preload("res://source/skills/mend.tres")
const RESTORE_RESOURCE_SKILL := preload("res://source/skills/restore_resource_skill.gd")
const ROLE_COLORS: Array[Color] = [
	Color(1.0, 0.84, 0.12), Color(1.0, 0.43, 0.12), Color(0.59, 0.91, 0.46), Color(0.68, 0.55, 0.94),
]
const GUARD_PURSUIT_RADIUS := 7.0
const GUARD_STOPPING_DISTANCE := 1.65
const GUARD_SLASH_REACH := 2.4
const ARCHER_RANGE := 10.0
const ARCHER_ARROW_SPEED := 18.0
const MEND_RANGE := 12.0
const HEALER_SPIRIT_REGEN := 5.0

@export var role := Role.KING
@export_range(1.0, 1000.0, 1.0) var max_health := 100.0
@export_range(0.0, 10.0, 0.1, "suffix:m") var archer_target_height_tolerance := 3.0

@onready var _post := global_position

var _defense_skill: SkillDefinition


func _enter_tree() -> void:
	var pools: PlayerResources = $Resources
	pools.team = PlayerResources.Team.KEEP
	pools.max_health = max_health


func _ready() -> void:
	body_color = ROLE_COLORS[role]
	super._ready()
	if not presentation_only:
		resources.revived.connect(_on_revived)
	hitbox.display_name = Role.keys()[role].capitalize()
	if role == Role.KING:
		return
	hitbox.add_to_group(DEFENDER_TARGETS)
	var animations := AnimationLibrary.new()
	if role == Role.HEALER:
		aim.target_allies = true
		var mend := MEND.duplicate() as RESTORE_RESOURCE_SKILL
		mend.ally_range = MEND_RANGE
		mend.cast_animation = &"body/magic_cast"
		_defense_skill = mend
		LocomotionAnimation.add_magic_cast_animation(animations)
		animator.add_animation_library(&"body", animations)
		return
	LocomotionAnimation.add_weapon_animations(animations)
	animator.add_animation_library(&"body", animations)
	if role == Role.GUARD:
		var slash := CLASS_SKILLS.warrior[0].duplicate() as MeleeSkill
		slash.hitbox = slash.hitbox.duplicate() as MeleeArc
		slash.hitbox.reach = GUARD_SLASH_REACH
		slash.show_debug_hitbox = false
		slash.origin_path = ^"Visual/MeleeOrigin"
		_defense_skill = slash
	else:
		var shoot := CLASS_SKILLS.ranger[0].duplicate() as PROJECTILE_SKILL
		shoot.launch_speed = ARCHER_ARROW_SPEED
		_defense_skill = shoot
	skills.request_cast(_defense_skill)


func _on_revived() -> void:
	resources.restore_stamina(resources.max_stamina)
	resources.restore_spirit(resources.max_spirit)
	aim.select_target(null)
	animator.play(animator.idle_animation, 0.0)
	animator.advance(0.0)
	set_physics_process(true)
	if _defense_skill != null and _defense_skill.auto_attack:
		skills.request_cast(_defense_skill)


func _physics_process(delta: float) -> void:
	if role == Role.HEALER:
		step_toward(global_position, delta)
		resources.restore_spirit(HEALER_SPIRIT_REGEN * delta)
		_try_mend()
		return
	if role == Role.GUARD:
		var target := nearest_visible_target(ENEMY_TARGETS, GUARD_PURSUIT_RADIUS, 0.7, _post)
		aim.select_target(target)
		if target != null:
			step_toward(target.global_position, delta, GUARD_STOPPING_DISTANCE)
		else:
			step_toward(_post, delta)
	else:
		if role == Role.ARCHER:
			aim.select_target(nearest_visible_target(
				ENEMY_TARGETS, ARCHER_RANGE, archer_target_height_tolerance, aim.global_position
			))
		step_toward(global_position, delta)


func _try_mend() -> void:
	if skills.active_skill != null:
		return
	aim.select_target(null)
	if skills.recovery_remaining > 0.0 or skills.cooldown_remaining(_defense_skill) > 0.0 \
			or not resources.can_spend(_defense_skill.cost_pool, _defense_skill.cost):
		return
	var mend := _defense_skill as RESTORE_RESOURCE_SKILL
	var nearest: CombatHitbox
	var nearest_distance := INF
	for ally: CombatHitbox in get_tree().get_nodes_in_group(CombatHitbox.GROUP):
		if not ally.can_be_helped_by(resources) or ally.resources.health >= ally.resources.max_health:
			continue
		var distance := aim.global_position.distance_squared_to(ally.global_position)
		if distance < nearest_distance and mend.can_restore_ally(aim, ally):
			nearest = ally
			nearest_distance = distance
	if nearest != null:
		aim.select_target(nearest)
		skills.request_cast(mend)
