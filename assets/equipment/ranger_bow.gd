class_name RangerBow
extends Node3D

class GripPose extends SkeletonModifier3D:
	var _animator: AnimationPlayer
	var _hand: int
	var _dodge_wrist_turn: Quaternion
	var _finger_rotations: Dictionary[int, Quaternion] = {}

	func _init(skeleton: Skeleton3D, animator: AnimationPlayer, carry_basis: Basis) -> void:
		name = "BowGrip"
		_animator = animator
		_hand = skeleton.find_bone(LEFT_HAND)
		_dodge_wrist_turn = Quaternion(carry_basis.x, deg_to_rad(30.0)) \
			* Quaternion(carry_basis.z, deg_to_rad(10.0))
		# Use the closed grip just before release on the carrying animations too.
		var clip := animator.get_animation(BOW_SHOT)
		var hand_prefix := String(LEFT_HAND)
		var sample_time := LocomotionAnimation.BOW_SHOT_RELEASE - 2.0 / 30.0
		for bone in skeleton.get_bone_count():
			var joint := String(skeleton.get_bone_name(bone))
			if joint == hand_prefix or not joint.begins_with(hand_prefix):
				continue
			var track := clip.find_track(NodePath("Skeleton3D:" + joint), Animation.TYPE_ROTATION_3D)
			if track >= 0:
				_finger_rotations[bone] = clip.rotation_track_interpolate(track, sample_time)

	func _process_modification_with_delta(_delta: float) -> void:
		var skeleton := get_skeleton()
		for bone in _finger_rotations:
			skeleton.set_bone_pose_rotation(bone, _finger_rotations[bone])
		if _animator.current_animation == &"body/dodge_roll":
			# Tuck the longbow as the Ranger plants the hand and passes over it.
			var time := _animator.current_animation_position
			var tuck := smoothstep(0.07, 0.27, time) * (1.0 - smoothstep(0.94, 1.2, time))
			var wrist := skeleton.get_bone_pose_rotation(_hand)
			skeleton.set_bone_pose_rotation(_hand, wrist * Quaternion.IDENTITY.slerp(_dodge_wrist_turn, tuck))


const LEFT_HAND := &"mixamorig_LeftHand"
const DRAW_FINGER := &"mixamorig_RightHandIndex1"
const BOW_SHOT := &"body/bow_shot"
const DRAW_CONTACT := 62.0 / 30.0
const STRING_RETURN := 98.0 / 30.0
const CARRY_ROLL := deg_to_rad(-88.0)
const TURN_SPEED := 22.0

@onready var _upper_string: MeshInstance3D = $UpperString
@onready var _lower_string: MeshInstance3D = $LowerString
# Each string mesh has a unit length. Its scene transform defines the resting pose.
@onready var _upper_tip := _upper_string.transform * (Vector3.UP * 0.5)
@onready var _lower_tip := _lower_string.transform * (Vector3.DOWN * 0.5)
@onready var _rest_nock := _lower_string.transform * (Vector3.UP * 0.5)
@onready var _nock := _rest_nock

var _skeleton: Skeleton3D
var _animator: AnimationPlayer
var _draw_finger: int
var _shooting_basis: Basis
var _roll := CARRY_ROLL


func equip(skeleton: Skeleton3D, animator: AnimationPlayer) -> void:
	_skeleton = skeleton
	_animator = animator
	_draw_finger = skeleton.find_bone(DRAW_FINGER)
	var attachment := BoneAttachment3D.new()
	attachment.name = "BowHand"
	attachment.bone_name = LEFT_HAND
	# Seat the grip in the palm and match the cant in the bow-shot pose.
	var up := Vector3(-0.966, 0.259, 0.0).normalized()
	var rear := Vector3(-0.246, -0.916, 0.318).slide(up).normalized()
	_shooting_basis = Basis(rear, up, rear.cross(up))
	basis = _shooting_basis.rotated(up, _roll)
	position = Vector3(0.006, 0.068, 0.004)
	skeleton.add_child(GripPose.new(skeleton, animator, basis))
	skeleton.add_child(attachment)
	attachment.add_child(self)


func _process(delta: float) -> void:
	if _animator == null or _draw_finger == -1:
		return
	var shooting := _animator.current_animation == BOW_SHOT
	var roll := move_toward(_roll, 0.0 if shooting else CARRY_ROLL, TURN_SPEED * delta)
	if roll != _roll:
		_roll = roll
		basis = _shooting_basis.rotated(_shooting_basis.y, _roll)

	var nock := _rest_nock
	if shooting:
		var time := _animator.current_animation_position
		var draw := smoothstep(LocomotionAnimation.BOW_SHOT_START, DRAW_CONTACT, time) \
			* (1.0 - smoothstep(LocomotionAnimation.BOW_SHOT_RELEASE, STRING_RETURN, time))
		if draw > 0.0:
			var finger := _skeleton.get_bone_global_pose(_draw_finger)
			var contact := to_local(_skeleton.to_global(finger * Vector3(0.0, 0.015, 0.0)))
			contact.x = maxf(contact.x, _rest_nock.x)
			nock = _rest_nock.lerp(contact, draw)
	if nock.is_equal_approx(_nock):
		return
	_nock = nock
	_upper_string.transform = _string_segment(nock, _upper_tip)
	_lower_string.transform = _string_segment(_lower_tip, nock)


func _string_segment(start: Vector3, finish: Vector3) -> Transform3D:
	var segment := finish - start
	var axes := Basis(Quaternion(Vector3.UP, segment.normalized()))
	axes.y *= segment.length()
	return Transform3D(axes, (start + finish) * 0.5)
