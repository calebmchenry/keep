class_name DisplacementEffect
extends Node3D

enum Scope { TARGET, AREA }
enum Direction { OUTWARD, INWARD, VECTOR }
enum Timing { BURST, SUSTAINED }

@export var scope := Scope.AREA
@export var timing := Timing.BURST
@export var direction := Direction.OUTWARD
## World-space direction used in VECTOR mode. Its length does not affect strength.
@export var world_direction := Vector3.FORWARD
## Flatten the direction onto the ground plane while keeping a spherical area.
@export var horizontal_only := false
## Velocity change in m/s for a burst, acceleration in m/s² for a sustained effect.
@export_range(0.0, 100.0, 0.1, "or_greater") var strength := 8.0
## Sustained lifetime in seconds. Zero runs until stopped or removed from the scene.
@export_range(0.0, 60.0, 0.1, "or_greater", "suffix:s") var duration := 0.0

@export var target: DisplacementReceiver
## Area range from this node's position to the receiver's position.
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:m") var radius := 5.0
@export var linear_falloff := false
## Scale strength from zero at the center to full strength at the edge.
@export var ramp_up_from_center := false
@export var excluded: Array[DisplacementReceiver] = []
## A burst can carry a movement stun. The delay lets the burst move the target first.
@export_range(0.0, 10.0, 0.05, "suffix:s") var stun_duration := 0.0
@export_range(0.0, 2.0, 0.05, "suffix:s") var stun_delay := 0.0

@export var auto_start := true
@export var free_on_finish := true

var _remaining := 0.0
var _source_id := 0
var _source_team := PlayerResources.Team.NEUTRAL


func _ready() -> void:
	# Sample and apply before the characters integrate their movement.
	process_physics_priority = -10
	set_physics_process(false)
	if auto_start:
		start()


## Begin on the next physics tick. Call again to restart the lifetime.
func start() -> void:
	_remaining = duration if duration > 0.0 else INF
	set_physics_process(true)


func stop() -> void:
	set_physics_process(false)
	if free_on_finish:
		queue_free()


func restrict_to_hostiles_of(source: PlayerResources) -> void:
	_source_id = source.get_instance_id()
	_source_team = source.team


func _physics_process(delta: float) -> void:
	var tick_strength := strength
	if timing == Timing.SUSTAINED:
		tick_strength *= minf(_remaining, delta) / delta
		_remaining -= delta

	if scope == Scope.TARGET:
		if not is_instance_valid(target) or not target.can_receive():
			stop()
			return
		_apply_to(target, tick_strength, delta)
	else:
		for receiver: DisplacementReceiver in get_tree().get_nodes_in_group(DisplacementReceiver.GROUP):
			_apply_to(receiver, tick_strength, delta)

	if timing == Timing.BURST or _remaining <= 0.0:
		stop()


func _apply_to(receiver: DisplacementReceiver, magnitude: float, delta: float) -> void:
	if receiver in excluded or not receiver.can_receive() or receiver.get_world_3d() != get_world_3d():
		return
	if _source_id != 0 and (not is_instance_valid(receiver.resources) \
			or not receiver.resources.is_hostile_to(_source_id, _source_team)):
		return
	var offset := receiver.global_position - global_position
	if scope == Scope.AREA:
		var distance := offset.length()
		if distance > radius or radius <= 0.0:
			return
		if linear_falloff:
			magnitude *= 1.0 - distance / radius
		if ramp_up_from_center:
			magnitude *= distance / radius

	var heading := offset
	match direction:
		Direction.INWARD:
			heading = -offset
		Direction.VECTOR:
			heading = world_direction
	if horizontal_only:
		heading.y = 0.0

	if timing == Timing.BURST:
		if not heading.is_zero_approx():
			receiver.add_velocity(heading.normalized() * magnitude)
		if stun_duration > 0.0:
			receiver.stun(stun_duration, stun_delay)
	elif not heading.is_zero_approx():
		receiver.accelerate(heading.normalized() * magnitude, delta)
