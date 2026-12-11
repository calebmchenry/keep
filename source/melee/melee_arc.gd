class_name MeleeArc
extends Resource

const MAX_CONVEX_ARC := 180.0
const ARC_STEP := 5.0
const QUERY_BATCH_SIZE := 32
const DEBUG_HITBOX_DURATION := 0.4

## Horizontal distance from the swing origin, in metres.
@export_range(0.1, 20.0, 0.1, "or_greater", "suffix:m") var reach := 2.0
## Total angle centred on the origin's forward direction.
@export_range(1.0, 360.0, 1.0, "degrees") var arc_degrees := 90.0
## Vertical thickness of the hitbox, centred on the origin's height.
@export_range(0.1, 10.0, 0.1, "or_greater", "suffix:m") var height := 1.5
## Zero lets the swing hit every enemy in the arc.
@export_range(0, 20, 1, "or_greater") var max_targets := 0


func is_configured() -> bool:
	return is_finite(reach) and reach > 0.0 and is_finite(height) and height > 0.0 \
		and arc_degrees > 0.0 and arc_degrees <= 360.0


## Sample the swing once on a physics tick. An actor can overlap it with several shapes.
func collect_targets(
	origin: Node3D, source: PlayerResources, preferred: CombatHitbox = null, show_debug_hitbox := false
) -> Array[PlayerResources]:
	var targets: Array[PlayerResources] = []
	if not is_configured():
		return targets

	var forward := -origin.global_basis.z
	forward.y = 0.0
	if forward.is_zero_approx():
		forward = Vector3.FORWARD
	var center := origin.global_position
	var query := PhysicsShapeQueryParameters3D.new()
	query.transform = Transform3D(Basis.looking_at(forward), center)
	query.collision_mask = CombatHitbox.LAYER
	query.collide_with_bodies = false
	query.collide_with_areas = true

	var space := origin.get_world_3d().direct_space_state
	var distances: Dictionary[PlayerResources, float] = {}
	var preferred_resources := preferred.resources if is_instance_valid(preferred) else null
	var source_id := source.get_instance_id()
	var excluded: Array[RID] = []
	# Wide sectors need multiple convex shapes. Keep exclusions across all slices.
	var slices := ceili(arc_degrees / MAX_CONVEX_ARC)
	var slice_width := arc_degrees / slices
	for slice in slices:
		var start_angle := -arc_degrees * 0.5 + slice * slice_width
		var shape := _make_slice(start_angle, slice_width)
		query.shape = shape
		if show_debug_hitbox:
			_show_debug_slice(origin, shape, query.transform)
		while true:
			var hits := space.intersect_shape(query, QUERY_BATCH_SIZE)
			for hit in hits:
				excluded.append(hit.rid)
				var hitbox := hit.collider as CombatHitbox
				if is_instance_valid(hitbox) and hitbox.can_be_hit_by(source_id, source.team) \
						and not distances.has(hitbox.resources):
					var distance := center.distance_squared_to(hitbox.global_position)
					# Reserve the first slot for the selected target if it overlaps the arc.
					distances[hitbox.resources] = -1.0 if hitbox.resources == preferred_resources else distance
					targets.append(hitbox.resources)
			query.exclude = excluded
			if hits.size() < QUERY_BATCH_SIZE:
				break
	if max_targets > 0 and targets.size() > max_targets:
		targets.sort_custom(func(first: PlayerResources, second: PlayerResources) -> bool:
			return distances[first] < distances[second]
		)
		targets.resize(max_targets)
	return targets


func _show_debug_slice(origin: Node3D, shape: ConvexPolygonShape3D, pose: Transform3D) -> void:
	var mesh := shape.get_debug_mesh().duplicate() as ArrayMesh
	var outline := StandardMaterial3D.new()
	outline.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline.albedo_color = Color.CYAN
	var fill := outline.duplicate() as StandardMaterial3D
	fill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill.albedo_color = Color(0.0, 1.0, 1.0, 0.16)
	for surface in mesh.get_surface_count():
		var material := fill if mesh.surface_get_primitive_type(surface) == Mesh.PRIMITIVE_TRIANGLES else outline
		mesh.surface_set_material(surface, material)

	var preview := MeshInstance3D.new()
	preview.name = "MeleeHitboxPreview"
	preview.mesh = mesh
	preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	preview.top_level = true
	origin.add_child(preview)
	preview.global_transform = pose
	preview.create_tween().tween_callback(preview.queue_free).set_delay(DEBUG_HITBOX_DURATION)


func _make_slice(start_angle: float, width: float) -> ConvexPolygonShape3D:
	var top := Vector3.UP * height * 0.5
	var points := PackedVector3Array([top, -top])
	var steps := ceili(width / ARC_STEP)
	for step in range(steps + 1):
		var angle := deg_to_rad(start_angle + width * float(step) / steps)
		var edge := Vector3(sin(angle), 0.0, -cos(angle)) * reach
		points.append(edge + top)
		points.append(edge - top)
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape
