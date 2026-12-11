class_name ProjectileAim
extends Marker3D

signal target_changed

const WORLD_LAYER := 1
const AIM_DISTANCE := 80.0
const GROUND_CLAMP_STEPS := 12
const GROUND_PROBE_LIFT := 1.0
const GROUND_PROBE_MARGIN := 0.02
# The preview ring extends to 0.4 UV units on a 1.3 m plane.
const GROUND_MARKER_RING_RADIUS := 0.52

@export var resources: PlayerResources
@export var camera: Camera3D
@export var target_marker: Label3D
@export var ground_marker: MeshInstance3D
@export var target_allies := false

var selected_target: CombatHitbox:
	get:
		if is_instance_valid(_selected_target) and _selected_target.is_inside_tree() \
				and not _selected_target.is_queued_for_deletion() and _can_target(_selected_target):
			return _selected_target
		return null

var ground_point := Vector3.INF
var _ground_normal := Vector3.UP
var _selected_target: CombatHitbox
var _target_pick := Vector2.INF


func _ready() -> void:
	set_physics_process(camera != null)
	set_process_unhandled_input(camera != null)
	set_process(target_marker != null)


func select_target(target: CombatHitbox) -> void:
	if _selected_target == target:
		return
	_selected_target = target
	target_changed.emit()


func _can_target(target: CombatHitbox) -> bool:
	if target_allies:
		return target.can_be_helped_by(resources)
	return target.can_be_hit_by(resources.get_instance_id(), resources.team)


func can_see(target: CombatHitbox) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(global_position, target.global_position, WORLD_LAYER)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"select_target") and not resources.is_dead():
		select_next_target()
		get_viewport().set_input_as_handled()


func request_target_pick(cursor: Vector2) -> void:
	if not resources.is_dead():
		_target_pick = cursor


func _physics_process(_delta: float) -> void:
	var viewport := get_viewport()
	var bounds := viewport.get_visible_rect()
	if _target_pick.is_finite():
		if not resources.is_dead() and bounds.has_point(_target_pick):
			select_target(_pick_target(_target_pick))
		_target_pick = Vector2.INF
	var hit := intersect_ground(ground_cursor_ray())
	ground_point = hit.get("position", Vector3.INF)
	_ground_normal = hit.get("normal", Vector3.UP)


func ground_cursor_ray() -> PhysicsRayQueryParameters3D:
	var viewport := get_viewport()
	var bounds := viewport.get_visible_rect()
	var cursor := viewport.get_mouse_position()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cursor = bounds.get_center()
	elif not bounds.has_point(cursor):
		return null
	var origin := camera.project_ray_origin(cursor)
	var endpoint := origin + camera.project_ray_normal(cursor) * AIM_DISTANCE
	return PhysicsRayQueryParameters3D.create(origin, endpoint, WORLD_LAYER)


func intersect_ground(query: PhysicsRayQueryParameters3D) -> Dictionary:
	if query == null:
		return {}
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit if not hit.is_empty() and hit.normal.y >= 0.5 else {}


func resolve_ground_target(skill: SkillDefinition, point: Vector3, normal := Vector3.UP) -> Dictionary:
	if not point.is_finite():
		return {}
	if skill.is_ground_point_in_range(self, point):
		return {"position": point, "normal": normal}
	var reach := skill.get_ground_range()
	if reach <= 0.0:
		return {}

	# Keep the cursor's bearing and find a surface below the clamped position.
	var feet := get_parent_node_3d().global_position
	var origin := skill.get_ground_origin(self)
	var offset := point - feet
	var horizontal_distance := Vector2(offset.x, offset.z).length()
	var far := minf(horizontal_distance, reach)
	var near := 0.0
	var distance := far
	var best := {}
	for attempt in GROUND_CLAMP_STEPS:
		var along := distance / horizontal_distance if horizontal_distance > 0.0 else 0.0
		var sample := feet.lerp(point, along)
		var hit := _ground_surface(sample, origin, reach)
		if not hit.is_empty() and skill.is_ground_point_in_range(self, hit.position):
			if attempt == 0:
				return hit
			best = hit
			near = distance
		else:
			far = distance
		distance = (near + far) * 0.5
	return best


func _ground_surface(sample: Vector3, origin: Vector3, reach: float) -> Dictionary:
	var horizontal := Vector2(sample.x - origin.x, sample.z - origin.z)
	var height := sqrt(maxf(reach * reach - horizontal.length_squared(), 0.0))
	var top := origin.y + height + GROUND_PROBE_MARGIN
	# Sample near the click's elevation first so a hillside doesn't snap to a lower floor.
	var start := sample + Vector3.UP * GROUND_PROBE_LIFT
	var bottom := Vector3(sample.x, minf(start.y, origin.y - height) - GROUND_PROBE_MARGIN, sample.z)
	var ray := PhysicsRayQueryParameters3D.create(start, bottom, WORLD_LAYER)
	var hit := intersect_ground(ray)
	if hit.is_empty() and start.y < top:
		ray.from.y = top
		return intersect_ground(ray)
	return hit


func update_ground_marker(skill: SkillDefinition) -> void:
	var target := resolve_ground_target(skill, ground_point, _ground_normal) if skill != null else {}
	ground_marker.visible = not target.is_empty()
	if not ground_marker.visible:
		return
	var point: Vector3 = target.position
	var normal: Vector3 = target.normal
	var surface_basis := Basis(Quaternion(Vector3.UP, normal))
	var radius := skill.get_ground_radius()
	if radius > 0.0:
		var scale_factor := radius / GROUND_MARKER_RING_RADIUS
		surface_basis = surface_basis.scaled_local(Vector3(scale_factor, 1.0, scale_factor))
	ground_marker.global_transform = Transform3D(surface_basis, point + normal * 0.02)
	ground_marker.set_instance_shader_parameter(&"in_range", skill.is_ground_point_valid(self, point))


func _pick_target(cursor: Vector2) -> CombatHitbox:
	var origin := camera.project_ray_origin(cursor)
	var endpoint := origin + camera.project_ray_normal(cursor) * AIM_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(origin, endpoint, WORLD_LAYER | CombatHitbox.LAYER)
	query.collide_with_areas = true
	query.hit_from_inside = true
	var space := get_world_3d().direct_space_state
	var exclusions: Array[RID] = []
	while true:
		var hit := space.intersect_ray(query)
		var hitbox := hit.get("collider") as CombatHitbox
		if hitbox == null:
			return null
		if _can_target(hitbox) and not hitbox.is_queued_for_deletion():
			return hitbox
		exclusions.append(hit.rid)
		query.exclude = exclusions
	return null


func _process(_delta: float) -> void:
	var target := selected_target
	if target == null or resources.is_dead():
		select_target(null)
		target_marker.hide()
		return
	target_marker.global_position = target.global_position + Vector3.UP * 1.1
	target_marker.show()


func select_next_target() -> void:
	if camera == null or resources.is_dead():
		return
	_target_pick = Vector2.INF
	var candidates: Array[CombatHitbox] = []
	for hitbox: CombatHitbox in get_tree().get_nodes_in_group(CombatHitbox.GROUP):
		if hitbox.is_queued_for_deletion() or not _can_target(hitbox):
			continue
		if global_position.distance_to(hitbox.global_position) <= AIM_DISTANCE \
				and camera.is_position_in_frustum(hitbox.global_position):
			candidates.append(hitbox)
	if candidates.is_empty():
		select_target(null)
		return
	# Group order stays stable as targets move so cycling visits each visible target.
	var selected_index := candidates.find(selected_target)
	if selected_index == -1:
		candidates.sort_custom(func(a: CombatHitbox, b: CombatHitbox) -> bool:
			return global_position.distance_squared_to(a.global_position) \
				< global_position.distance_squared_to(b.global_position)
		)
	select_target(candidates[(selected_index + 1) % candidates.size()])
