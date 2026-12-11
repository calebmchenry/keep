class_name LocomotionAnimation
extends AnimationPlayer

const IDLE_THRESHOLD := 0.05
const HIP_POSITION := ^"Skeleton3D:mixamorig_Hips"
const GREATSWORD_SWING_LIBRARY := preload("res://assets/characters/animations/two_handed_sword_swing.fbx")
const BOW_SHOT_LIBRARY := preload("res://assets/characters/animations/bow_shot.fbx")
const MAGIC_CAST_LIBRARY := preload("res://assets/characters/animations/magic_cast.fbx")
const BOW_SHOT_START := 49.0 / 30.0
const BOW_SHOT_RELEASE := 94.0 / 30.0

@export var idle_animation := &"body/idle"
@export var walk_animation := &"walk/mixamo_com"
@export var run_animation := &"run/mixamo_com"
@export var sprint_animation := &"sprint/mixamo_com"
@export var strafe_left_animation := &"strafe_left/mixamo_com"
@export var strafe_right_animation := &"strafe_right/mixamo_com"

## Ground speeds estimated from planted-foot travel in the current clips at model scale.
@export_range(0.01, 20.0, 0.01, "or_greater", "suffix:m/s") var walk_reference_speed := 1.0
@export_range(0.01, 20.0, 0.01, "or_greater", "suffix:m/s") var run_reference_speed := 2.6
@export_range(0.01, 20.0, 0.01, "or_greater", "suffix:m/s") var sprint_reference_speed := 6.0

@export_range(0.1, 20.0, 0.1, "or_greater", "suffix:m/s") var run_threshold := 2.4
@export_range(0.1, 20.0, 0.1, "or_greater", "suffix:m/s") var sprint_threshold := 6.7
## Keep the faster gait slightly below its threshold to absorb small speed changes.
@export_range(0.0, 1.0, 0.01, "suffix:m/s") var gait_hysteresis := 0.15


static func add_weapon_animations(library: AnimationLibrary) -> void:
	var slash := in_place_animation(GREATSWORD_SWING_LIBRARY)
	# Keep the first sweep. Slash hits as it crosses in front at about 0.75 seconds.
	slash.add_marker(&"cast_end", 1.2)
	library.add_animation(&"slash", slash)
	var bow_shot := in_place_animation(BOW_SHOT_LIBRARY)
	# Skip the nock. The drawing fingers open at frame 94.
	bow_shot.add_marker(&"cast_start", BOW_SHOT_START)
	bow_shot.add_marker(&"release", BOW_SHOT_RELEASE)
	bow_shot.add_marker(&"cast_end", 121.0 / 30.0)
	library.add_animation(&"bow_shot", bow_shot)


static func add_magic_cast_animation(library: AnimationLibrary) -> void:
	var magic_cast := in_place_animation(MAGIC_CAST_LIBRARY)
	# Use the first forward push. The hand extends at frame 35, when Blast releases.
	magic_cast.add_marker(&"cast_start", 14.0 / 30.0)
	magic_cast.add_marker(&"cast_end", 44.0 / 30.0)
	library.add_animation(&"magic_cast", magic_cast)


static func in_place_animation(library: AnimationLibrary) -> Animation:
	var clip := library.get_animation(&"mixamo_com").duplicate() as Animation
	var hips_track := clip.find_track(HIP_POSITION, Animation.TYPE_POSITION_3D)
	var start := clip.position_track_interpolate(hips_track, 0.0)
	# The character body supplies horizontal movement.
	for key in clip.track_get_key_count(hips_track):
		var position: Vector3 = clip.track_get_key_value(hips_track, key)
		clip.track_set_key_value(hips_track, key, Vector3(start.x, position.y, start.z))
	return clip


func play_cast(animation: StringName, action_duration: float, release_fraction := 0.0) -> void:
	var clip := get_animation(animation)
	var start := clip.get_marker_time(&"cast_start") if clip.has_marker(&"cast_start") else 0.0
	var end := clip.get_marker_time(&"cast_end") if clip.has_marker(&"cast_end") else clip.length
	if release_fraction > 0.0 and clip.has_marker(&"release"):
		# Fit the draw to activation and use the remaining time for follow-through.
		var release := clip.get_marker_time(&"release")
		end = minf(end, start + (release - start) / release_fraction)
	speed_scale = 1.0
	if current_animation == animation:
		seek(start)
	play_section(animation, start, end, 0.08, (end - start) / maxf(action_duration, 0.01))


## Call after moving the body. Use the measured speed so obstructions slow the
## feet, and bound it by the intended speed so a push alone cannot start a gait.
func update_ground_movement(
	body: CharacterBody3D, intended_speed: float, move_input := Vector2.ZERO
) -> void:
	var relative_motion := body.get_real_velocity() - body.get_platform_velocity()
	var planar_speed := Vector2(relative_motion.x, relative_motion.z).length()
	var speed := minf(planar_speed, intended_speed)
	if speed <= IDLE_THRESHOLD:
		_play_at_rate(idle_animation, 1.0)
		return

	if not is_zero_approx(move_input.x) and absf(move_input.x) >= absf(move_input.y):
		var strafe := strafe_left_animation if move_input.x < 0.0 else strafe_right_animation
		if has_animation(strafe):
			# Match the running cadence at normal movement speed.
			_play_at_rate(strafe, speed / maxf(run_reference_speed, 0.01))
			return

	var playback_speed := -speed if move_input.y > 0.0 else speed
	var sprint_at := maxf(sprint_threshold, run_threshold)
	if _reaches_gait(speed, sprint_at, sprint_animation) and has_animation(sprint_animation):
		_play_at_rate(sprint_animation, playback_speed / maxf(sprint_reference_speed, 0.01))
	elif not _reaches_gait(speed, run_threshold, run_animation) and has_animation(walk_animation):
		_play_at_rate(walk_animation, playback_speed / maxf(walk_reference_speed, 0.01))
	else:
		_play_at_rate(run_animation, playback_speed / maxf(run_reference_speed, 0.01))


func _reaches_gait(speed: float, threshold: float, clip: StringName) -> bool:
	var lower_by := gait_hysteresis if current_animation == clip else 0.0
	return speed >= threshold - lower_by


func _play_at_rate(clip: StringName, rate: float) -> void:
	speed_scale = absf(rate)
	var direction := signf(rate)
	if current_animation != clip or signf(get_playing_speed()) != direction:
		play(clip, -1.0, direction, rate < 0.0)
