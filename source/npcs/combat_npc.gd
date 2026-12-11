class_name CombatNpc
extends CharacterBody3D

const DEFENDER_TARGETS := &"castle_defender_targets"
const ENEMY_TARGETS := &"castle_enemy_targets"
const HIT_REACTION := &"hit/mixamo_com"
const DEATH := &"death/mixamo_com"

@export_range(0.1, 12.0, 0.1, "suffix:m/s") var walk_speed := 2.0
@export var body_color := Color(0.56, 0.24, 0.15)

@onready var resources: PlayerResources = $Resources
@onready var movement_speed: MovementSpeed = $MovementSpeed
@onready var displacement: DisplacementReceiver = $DisplacementReceiver
@onready var animator: LocomotionAnimation = $Visual/AnimationPlayer
@onready var hitbox: CombatHitbox = $Hitbox
@onready var aim: ProjectileAim = $ProjectileAim
@onready var skills: PlayerSkills = $Skills

var presentation_only := false
var _cast_target: CombatHitbox
var _cast_animation: StringName


func configure_replica() -> void:
	presentation_only = true
	collision_layer = 0
	collision_mask = 0
	$Skills.presentation_only = true
	$Skills.local_input = false


func _ready() -> void:
	for mesh: MeshInstance3D in $Visual/YBot.find_children("*", "MeshInstance3D", true, false):
		var original := mesh.get_active_material(0)
		if original == null:
			continue
		var material := original.duplicate() as BaseMaterial3D
		material.albedo_color = body_color if mesh.name == &"Alpha_Surface" else body_color.darkened(0.55)
		mesh.set_surface_override_material(0, material)
	if presentation_only:
		set_physics_process(false)
	skills.set_process_input(false)
	skills.set_process_unhandled_input(false)
	skills.cast_started.connect(_on_cast_started)
	skills.cast_interrupted.connect(_on_cast_interrupted)
	resources.died.connect(_on_died)
	resources.damage_taken.connect(_on_damage_taken)
	animator.play(animator.idle_animation)
	animator.advance(0.0)


func nearest_visible_target(
	group: StringName, radius: float, height_tolerance: float, center := Vector3.INF,
	team := PlayerResources.Team.NEUTRAL
) -> CombatHitbox:
	if not center.is_finite():
		center = hitbox.global_position
	var nearest: CombatHitbox
	var nearest_distance := INF
	var radius_squared := radius * radius
	for candidate: CombatHitbox in get_tree().get_nodes_in_group(group):
		if not candidate.is_damageable() or absf(candidate.global_position.y - hitbox.global_position.y) > height_tolerance:
			continue
		if team != PlayerResources.Team.NEUTRAL and candidate.resources.team != team:
			continue
		if center.distance_squared_to(candidate.global_position) > radius_squared:
			continue
		var distance := hitbox.global_position.distance_squared_to(candidate.global_position)
		if distance < nearest_distance and can_see(candidate):
			nearest = candidate
			nearest_distance = distance
	return nearest


func can_see(target: CombatHitbox) -> bool:
	return aim.can_see(target)


func step_toward(destination: Vector3, delta: float, stopping_distance := 0.0) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta
	var offset := destination - global_position
	offset.y = 0.0
	var moving := skills.active_skill == null and animator.current_animation != HIT_REACTION \
		and not displacement.is_movement_locked()
	var distance := maxf(offset.length() - stopping_distance, 0.0)
	var speed := minf(movement_speed.effective_speed(walk_speed), distance / delta) if moving else 0.0
	var movement := offset.normalized() * speed
	var target := _cast_target if skills.active_skill != null else aim.selected_target
	if is_instance_valid(target):
		_face(target.global_position - global_position)
	elif speed > 0.0:
		_face(movement)
	velocity.x = movement.x
	velocity.z = movement.z
	displacement.move_character(delta)
	if animator.is_playing() and (animator.current_animation == _cast_animation \
			or animator.current_animation == HIT_REACTION):
		return
	animator.update_ground_movement(self, speed)


func _face(direction: Vector3) -> void:
	if not Vector2(direction.x, direction.z).is_zero_approx():
		global_rotation.y = atan2(-direction.x, -direction.z)


func _on_cast_started(skill: SkillDefinition) -> void:
	_cast_target = aim.selected_target
	_cast_animation = skill.get_cast_animation()
	if _cast_target != null:
		_face(_cast_target.global_position - global_position)
	animator.play_cast(_cast_animation, skills.active_action_duration)


func _on_cast_interrupted(skill: SkillDefinition) -> void:
	var animation := skill.get_cast_animation()
	if not animation.is_empty() and animator.current_animation == animation:
		animator.stop()


func _on_damage_taken(_amount: float) -> void:
	if resources.is_dead() or skills.active_skill != null or animator.current_animation == HIT_REACTION \
			or not animator.has_animation(HIT_REACTION):
		return
	animator.speed_scale = 1.0
	animator.play(HIT_REACTION, 0.08)


func _on_died() -> void:
	set_physics_process(false)
	velocity = Vector3.ZERO
	animator.speed_scale = 1.0
	animator.play(DEATH, 0.1)
