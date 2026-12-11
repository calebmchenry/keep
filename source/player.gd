class_name KeepPlayer
extends CharacterBody3D

enum CharacterClass { WARRIOR, RANGER, CASTER }
enum ControlRole { SOLO, HOST_BODY, REPLICA, LOCAL_VIEW }

signal interaction_requested

const CLASS_COLORS: Dictionary[CharacterClass, Color] = {
	CharacterClass.WARRIOR: Color("e64444"),
	CharacterClass.RANGER: Color("43c565"),
	CharacterClass.CASTER: Color("7870f2"),
}

const MIN_PITCH := deg_to_rad(-70.0)
const MAX_PITCH := deg_to_rad(25.0)
const RESOURCE_REGEN_PER_SECOND := 5.0
const ORBIT_DRAG_THRESHOLD := 4.0
const DEATH_ANIMATION := &"death/mixamo_com"

const CLASS_SKILLS := preload("res://source/skills/skill_catalog.tres")
const RANGER_BOW := preload("res://assets/equipment/ranger_bow.tscn")
const JUMP_LIBRARY := preload("res://assets/characters/animations/jump.fbx")
const DODGE_ROLL_LIBRARY := preload("res://assets/characters/animations/standing_dive_forward.fbx")
const DODGE_ROLL_PLAYBACK_RATE := 2.5
# Takeoff, descent, and foot contact in the Mixamo Unarmed Jump clip.
const JUMP_TAKEOFF := 25.0 / 30.0
const JUMP_DESCENT := 38.0 / 30.0
const JUMP_CONTACT := 45.0 / 30.0

@export var move_speed := 5.5
@export var walk_speed := 1.75
@export var sprint_speed := 8.0
@export var jump_speed := 5.0
@export var mouse_sensitivity := 0.003
@export_range(0.0, 100.0, 0.1, "or_greater") var dodge_stamina_cost := 20.0
@export var character_class := CharacterClass.WARRIOR
@export var camera_pitch: SpringArm3D

@onready var resources: PlayerResources = $Resources
@onready var movement_speed: MovementSpeed = $MovementSpeed
@onready var aim: ProjectileAim = $ProjectileAim
@onready var displacement: DisplacementReceiver = $DisplacementReceiver
@onready var skill_movement: PlayerSkillMovement = $SkillMovement
@onready var facing: Node3D = $Facing
@onready var visual: Node3D = $Facing/Visual
@onready var model: Node3D = $Facing/Visual/XBot
@onready var animator: LocomotionAnimation = $Facing/Visual/AnimationPlayer
@onready var camera_yaw: Node3D = $CameraYaw
@onready var camera: Camera3D = $CameraYaw/CameraPitch/Camera3D

var control_role := ControlRole.SOLO
var network_move := Vector2.ZERO
var network_speed_mode := 0
var network_jump := false
var network_dodge := Vector3.ZERO
var network_steering := false

var skills: PlayerSkills
var progression: SkillProgression
var orbit_held := false
var steer_held := false
var _orbit_click_position := Vector2.INF
var _orbit_mouse_motion := 0.0
var _dodge_roll_direction := Vector3.ZERO
var _dodge_roll_time := 0.0
var _dodge_roll_source: Animation
var _dodge_roll_hips_track: int
var _skill_animation: StringName
var _cast_target: CombatHitbox
var _cast_ground_point := Vector3.INF
var _interaction_target: NpcInteraction


func _enter_tree() -> void:
	skills = $Skills
	if control_role != ControlRole.SOLO:
		skills.local_input = false
		skills.presentation_only = control_role != ControlRole.HOST_BODY
		var local_view := control_role == ControlRole.LOCAL_VIEW
		var view_camera: Camera3D = $CameraYaw/CameraPitch/Camera3D
		view_camera.current = local_view
		if not local_view:
			var aim_node: ProjectileAim = $ProjectileAim
			aim_node.camera = null
			aim_node.target_marker = null
			$CameraYaw.process_mode = Node.PROCESS_MODE_DISABLED
		$SkillHUD.visible = local_view
		$SkillHUD.process_mode = Node.PROCESS_MODE_INHERIT if local_view else Node.PROCESS_MODE_DISABLED
		if control_role != ControlRole.HOST_BODY:
			collision_layer = 0
			collision_mask = ProjectileAim.WORLD_LAYER if local_view else 0
			disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
		if local_view:
			$CombatHitbox.query_enabled = false
	if progression == null:
		var class_skills: Array[SkillDefinition]
		match character_class:
			CharacterClass.WARRIOR:
				class_skills = CLASS_SKILLS.warrior
			CharacterClass.RANGER:
				class_skills = CLASS_SKILLS.ranger
			CharacterClass.CASTER:
				class_skills = CLASS_SKILLS.caster
		progression = SkillProgression.new(class_skills)
	skills.loadout = progression.loadout


func _ready() -> void:
	skill_movement.read_movement_input = movement_input
	var passive := control_role in [ControlRole.REPLICA, ControlRole.LOCAL_VIEW]
	if passive:
		set_physics_process(false)
	if control_role in [ControlRole.REPLICA, ControlRole.HOST_BODY]:
		set_process(false)
		set_process_unhandled_input(false)
	_apply_class_color()
	_prepare_body_animations()
	if character_class == CharacterClass.RANGER:
		var bow := RANGER_BOW.instantiate() as RangerBow
		bow.equip(model.get_node(^"Skeleton3D") as Skeleton3D, animator)
	skills.cast_started.connect(_on_cast_started)
	skills.cast_interrupted.connect(_on_cast_interrupted)
	skill_movement.leap_started.connect(_on_skill_leap_started)
	resources.died.connect(_on_died)
	animator.play(&"body/idle")
	animator.advance(0.0)


func _apply_class_color() -> void:
	var color := CLASS_COLORS[character_class]
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		for surface in mesh.get_surface_override_material_count():
			var original := mesh.get_active_material(surface) as BaseMaterial3D
			if original == null:
				continue
			var material := original.duplicate() as BaseMaterial3D
			material.albedo_color = color.darkened(1.0 - original.albedo_color.v)
			mesh.set_surface_override_material(surface, material)


func _physics_process(delta: float) -> void:
	var use_network := control_role == ControlRole.HOST_BODY
	var jump_edge := network_jump if use_network else Input.is_action_just_pressed(&"jump")
	var dodge_edge := not network_dodge.is_zero_approx() if use_network else Input.is_action_just_pressed(&"dodge_roll")
	var dodge_direction := network_dodge
	network_jump = false
	network_dodge = Vector3.ZERO
	# Keep the last movement tick protected for attacks that resolve after movement.
	resources.is_traversal_dodging = false
	if resources.is_dead():
		if not is_on_floor():
			velocity += get_gravity() * delta
			move_and_slide()
		return

	var restored := RESOURCE_REGEN_PER_SECOND * delta
	resources.restore_stamina(restored)
	resources.restore_spirit(restored)

	var was_grounded := is_on_floor()
	if displacement.is_movement_locked():
		if skill_movement.is_moving():
			skill_movement.stop()
			velocity.y = 0.0
		if resources.is_dodging:
			resources.is_dodging = false
			animator.stop()
		if not was_grounded:
			velocity += get_gravity() * delta
		displacement.move_character(delta)
		_animate_movement(delta, Vector2.ZERO, 0.0, was_grounded, false)
		return
	if skill_movement.is_moving():
		resources.is_traversal_dodging = true
		var heading := skill_movement.heading
		skill_movement.step(delta)
		var motion := get_real_velocity()
		_animate_movement(delta, Vector2.ZERO, Vector2(motion.x, motion.z).length(), was_grounded, false)
		if not heading.is_zero_approx():
			visual.rotation.y = _visual_heading_for(heading)
		return

	# Projectiles and skills can resolve after movement on the roll's last tick.
	if resources.is_dodging and _dodge_roll_time >= _dodge_roll_source.length:
		resources.is_dodging = false
		if not was_grounded:
			animator.play_section(&"body/jump", JUMP_DESCENT, JUMP_CONTACT, 0.1)
	if not resources.is_dodging and was_grounded and dodge_edge:
		_start_dodge_roll(dodge_direction)
	if resources.is_dodging:
		_move_dodge_roll(delta, was_grounded)
		return

	var move_input := movement_input()
	var speed := move_speed
	if (network_speed_mode == 2 if use_network else Input.is_action_pressed(&"sprint")):
		speed = sprint_speed
	elif (network_speed_mode == 1 if use_network else Input.is_action_pressed(&"walk")):
		speed = walk_speed

	var movement_basis := camera_yaw.global_basis if steer_held else facing.global_basis
	var movement := movement_basis * Vector3(move_input.x, 0.0, move_input.y) \
		* movement_speed.effective_speed(speed)
	velocity.x = movement.x
	velocity.z = movement.z

	var jumped := was_grounded and jump_edge
	if jumped:
		velocity.y = jump_speed
	elif not was_grounded:
		velocity += get_gravity() * delta

	displacement.move_character(delta)
	_animate_movement(delta, move_input, movement.length(), was_grounded, jumped)


func movement_input() -> Vector2:
	if control_role == ControlRole.HOST_BODY:
		return network_move
	return Input.get_vector(&"strafe_left", &"strafe_right", &"move_forward", &"move_backward")


func _process(_delta: float) -> void:
	_set_interaction_target(null if resources.is_dead() else _nearest_interaction())


func _nearest_interaction() -> NpcInteraction:
	var nearest: NpcInteraction
	var nearest_distance := INF
	for interaction: NpcInteraction in get_tree().get_nodes_in_group(NpcInteraction.GROUP):
		if not interaction.is_available_to(self):
			continue
		var distance := global_position.distance_squared_to(interaction.global_position)
		if distance < nearest_distance:
			nearest = interaction
			nearest_distance = distance
	return nearest


func _set_interaction_target(target: NpcInteraction) -> void:
	if target == _interaction_target:
		return
	if is_instance_valid(_interaction_target):
		_interaction_target.set_prompt_visible(false)
	_interaction_target = target
	if target != null:
		target.set_prompt_visible(true)


func _start_dodge_roll(direction := Vector3.ZERO) -> void:
	if not resources.try_spend(PlayerResources.Pool.STAMINA, dodge_stamina_cost):
		return

	_dodge_roll_direction = (dodge_aim_direction() if direction.is_zero_approx() else direction).normalized()
	_dodge_roll_time = 0.0
	resources.is_dodging = true
	animator.speed_scale = 1.0
	animator.play(&"body/dodge_roll", 0.05, DODGE_ROLL_PLAYBACK_RATE)


func dodge_aim_direction() -> Vector3:
	var viewport := get_viewport()
	var cursor := viewport.get_mouse_position()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cursor = viewport.get_visible_rect().get_center()
	var ray := camera.project_ray_normal(cursor)
	var ground := Plane(Vector3.UP, global_position.y)
	var aim_point: Variant = ground.intersects_ray(camera.project_ray_origin(cursor), ray)
	var direction: Vector3 = ray if aim_point == null else aim_point - global_position
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		direction = -camera_yaw.global_basis.z

	return direction.normalized()


func _move_dodge_roll(delta: float, was_grounded: bool) -> void:
	var duration := _dodge_roll_source.length
	var next_time := minf(_dodge_roll_time + delta * DODGE_ROLL_PLAYBACK_RATE, duration)
	var start := _dodge_roll_source.position_track_interpolate(
		_dodge_roll_hips_track, _dodge_roll_time
	)
	var finish := _dodge_roll_source.position_track_interpolate(_dodge_roll_hips_track, next_time)
	var roll_velocity := _dodge_roll_direction * ((finish.z - start.z) * model.scale.z / delta)
	velocity.x = roll_velocity.x
	velocity.z = roll_velocity.z
	if not was_grounded:
		velocity += get_gravity() * delta
	visual.rotation.y = _visual_heading_for(_dodge_roll_direction)
	displacement.move_character(delta)

	_dodge_roll_time = next_time


func _visual_heading_for(direction: Vector3) -> float:
	var local_direction := facing.global_basis.inverse() * direction
	return atan2(-local_direction.x, -local_direction.z)


func _animate_movement(
	delta: float, move_input: Vector2, intended_speed: float, was_grounded: bool, jumped: bool
) -> void:
	var is_facing_cast := skills.active_skill != null and _face_cast_target()
	if not is_facing_cast and (not move_input.is_zero_approx() or steer_held or network_steering):
		visual.rotation.y = rotate_toward(visual.rotation.y, 0.0, 16.0 * delta)

	var skill_animation_ended := not _skill_animation.is_empty()
	if skill_animation_ended and animator.current_animation == _skill_animation:
		return
	_skill_animation = &""
	if jumped:
		# Fit the airborne section to a jump that lands at the takeoff height.
		var airtime := 2.0 * jump_speed / maxf(-get_gravity().y, 0.01)
		animator.speed_scale = 1.0
		animator.play_section(
			&"body/jump", JUMP_TAKEOFF, JUMP_CONTACT, 0.08,
			(JUMP_CONTACT - JUMP_TAKEOFF) / maxf(airtime, delta)
		)
	elif not is_on_floor():
		if was_grounded or skill_animation_ended:
			animator.speed_scale = 1.0
			animator.play_section(&"body/jump", JUMP_DESCENT, JUMP_CONTACT, 0.1)
	elif animator.assigned_animation == &"body/jump":
		animator.play_section(&"body/land", JUMP_CONTACT, -1.0, 0.05, 2.5)
	elif animator.current_animation != &"body/land":
		animator.update_ground_movement(self, intended_speed, move_input)


func _prepare_body_animations() -> void:
	var jump := JUMP_LIBRARY.get_animation(&"mixamo_com").duplicate() as Animation
	var hips_track := jump.find_track(LocomotionAnimation.HIP_POSITION, Animation.TYPE_POSITION_3D)
	# The collision body supplies the jump arc. Keep the crouch and landing compression.
	var takeoff_height := jump.position_track_interpolate(hips_track, JUMP_TAKEOFF).y
	var contact_height := jump.position_track_interpolate(hips_track, JUMP_CONTACT).y
	for key in jump.track_get_key_count(hips_track):
		var time := jump.track_get_key_time(hips_track, key)
		if time > JUMP_TAKEOFF and time < JUMP_CONTACT:
			var position: Vector3 = jump.track_get_key_value(hips_track, key)
			var progress := inverse_lerp(JUMP_TAKEOFF, JUMP_CONTACT, time)
			position.y = lerpf(takeoff_height, contact_height, progress)
			jump.track_set_key_value(hips_track, key, position)

	var idle := Animation.new()
	idle.length = 0.1
	idle.loop_mode = Animation.LOOP_LINEAR
	for track in jump.get_track_count():
		var pose_track := idle.add_track(jump.track_get_type(track))
		idle.track_set_path(pose_track, jump.track_get_path(track))
		idle.track_insert_key(pose_track, 0.0, jump.track_get_key_value(track, 0))

	var body_animations := AnimationLibrary.new()
	body_animations.add_animation(&"idle", idle)
	body_animations.add_animation(&"jump", jump)
	body_animations.add_animation(&"land", jump)
	body_animations.add_animation(&"dodge_roll", _prepare_dodge_roll_animation())
	LocomotionAnimation.add_weapon_animations(body_animations)
	LocomotionAnimation.add_magic_cast_animation(body_animations)
	animator.add_animation_library(&"body", body_animations)


func _on_cast_started(skill: SkillDefinition) -> void:
	var animation := skill.get_cast_animation()
	_cast_target = aim.selected_target if not animation.is_empty() else null
	_cast_ground_point = skills.active_ground_point
	_face_cast_target()
	if resources.is_dodging or animation.is_empty() or not animator.has_animation(animation):
		return
	_skill_animation = animation
	var release_fraction := skill.cast_time / maxf(skill.cast_time + skill.after_cast, 0.01)
	animator.play_cast(animation, skills.active_action_duration, release_fraction)
	animator.advance(0.0)


func _on_skill_leap_started(duration: float) -> void:
	_skill_animation = &"body/jump"
	animator.speed_scale = 1.0
	animator.play_section(
		_skill_animation, JUMP_TAKEOFF, JUMP_CONTACT, 0.08,
		(JUMP_CONTACT - JUMP_TAKEOFF) / duration
	)


func _face_cast_target() -> bool:
	var point := _cast_ground_point
	if not point.is_finite():
		if not is_instance_valid(_cast_target) or not _cast_target.is_inside_tree() \
				or not _cast_target.is_damageable():
			return false
		point = _cast_target.global_position
	var direction := point - global_position
	direction.y = 0.0
	if direction.is_zero_approx():
		return false
	visual.rotation.y = _visual_heading_for(direction)
	return true


func _on_cast_interrupted(skill: SkillDefinition) -> void:
	var animation := skill.get_cast_animation()
	if not animation.is_empty() and animator.current_animation == animation:
		animator.stop()


func _on_died() -> void:
	if control_role in [ControlRole.REPLICA, ControlRole.LOCAL_VIEW]:
		return
	velocity = Vector3.ZERO
	resources.is_dodging = false
	resources.is_traversal_dodging = false
	set_deferred(&"collision_layer", 0)
	set_process(false)
	set_process_unhandled_input(false)
	skills.set_process_unhandled_input(false)
	_set_interaction_target(null)
	aim.select_target(null)
	_release_camera_drag()
	animator.speed_scale = 1.0
	animator.play(DEATH_ANIMATION, 0.1)


func _prepare_dodge_roll_animation() -> Animation:
	_dodge_roll_source = DODGE_ROLL_LIBRARY.get_animation(&"mixamo_com")
	_dodge_roll_hips_track = _dodge_roll_source.find_track(LocomotionAnimation.HIP_POSITION, Animation.TYPE_POSITION_3D)
	var roll := _dodge_roll_source.duplicate() as Animation
	# Move the collision body with the clip's forward travel while keeping the roll pose intact.
	var start_z := roll.position_track_interpolate(_dodge_roll_hips_track, 0.0).z
	for key in roll.track_get_key_count(_dodge_roll_hips_track):
		var position: Vector3 = roll.track_get_key_value(_dodge_roll_hips_track, key)
		position.z = start_z
		roll.track_set_key_value(_dodge_roll_hips_track, key, position)
	return roll


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"interact"):
		var target := _nearest_interaction()
		if target != null:
			if control_role == ControlRole.LOCAL_VIEW:
				interaction_requested.emit()
			else:
				target.interact(self)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed and not steer_held:
					_orbit_click_position = event.position
					_orbit_mouse_motion = 0.0
				elif not event.pressed:
					if orbit_held and _orbit_click_position.is_finite():
						aim.request_target_pick(_orbit_click_position)
					_orbit_click_position = Vector2.INF
				orbit_held = event.pressed
			MOUSE_BUTTON_RIGHT:
				steer_held = event.pressed
				if steer_held:
					_orbit_click_position = Vector2.INF
					facing.rotation.y = camera_yaw.rotation.y
			_:
				return
		Input.mouse_mode = (
			Input.MOUSE_MODE_CAPTURED if orbit_held or steer_held else Input.MOUSE_MODE_VISIBLE
		)
	elif event is InputEventMouseMotion and (orbit_held or steer_held):
		if _orbit_click_position.is_finite():
			_orbit_mouse_motion += event.screen_relative.length()
			if _orbit_mouse_motion <= ORBIT_DRAG_THRESHOLD:
				return
			_orbit_click_position = Vector2.INF
		var look_delta: Vector2 = event.screen_relative * mouse_sensitivity
		camera_yaw.rotation.y = wrapf(camera_yaw.rotation.y - look_delta.x, -PI, PI)
		camera_pitch.rotation.x = clampf(camera_pitch.rotation.x - look_delta.y, MIN_PITCH, MAX_PITCH)
		if steer_held:
			facing.rotation.y = camera_yaw.rotation.y


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_camera_drag()


func _release_camera_drag() -> void:
	if orbit_held or steer_held:
		orbit_held = false
		steer_held = false
		_orbit_click_position = Vector2.INF
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
