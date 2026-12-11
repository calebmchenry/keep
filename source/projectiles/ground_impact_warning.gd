class_name GroundImpactWarning
extends MeshInstance3D

const WARNING_SHADER := preload("res://source/projectiles/ground_impact_warning.gdshader")
const GRID_STEPS := 20
const SURFACE_LIFT := 0.055


static func create(parent: Node3D, point: Vector3, radius: float) -> GroundImpactWarning:
	var warning := GroundImpactWarning.new()
	warning.name = "GroundImpactWarning"
	warning.top_level = true
	warning.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	warning.mesh = _project_onto_ground(parent.get_world_3d().direct_space_state, point, radius)
	parent.add_child(warning)
	warning.global_position = point + Vector3.UP * SURFACE_LIFT
	warning.set_instance_shader_parameter(&"radius", radius)
	return warning


func set_progress(progress: float) -> void:
	set_instance_shader_parameter(&"progress", progress)


static func _project_onto_ground(space: PhysicsDirectSpaceState3D, point: Vector3, radius: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var valid := PackedByteArray()
	var stride := GRID_STEPS + 1
	var step := radius * 2.2 / GRID_STEPS
	var ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, ProjectileAim.WORLD_LAYER)
	for row in stride:
		for column in stride:
			var offset := Vector3(column - GRID_STEPS / 2.0, 0.0, row - GRID_STEPS / 2.0) * step
			ray.from = point + offset + Vector3.UP * radius
			ray.to = point + offset - Vector3.UP * radius
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < 0.5:
				vertices.append(offset)
				valid.append(0)
			else:
				vertices.append(hit.position - point)
				valid.append(1)

	var indices := PackedInt32Array()
	for row in GRID_STEPS:
		for column in GRID_STEPS:
			var a := row * stride + column
			var b := a + 1
			var c := a + stride
			var d := c + 1
			if valid[a] == 0 or valid[b] == 0 or valid[c] == 0 or valid[d] == 0:
				continue
			var low := minf(minf(vertices[a].y, vertices[b].y), minf(vertices[c].y, vertices[d].y))
			var high := maxf(maxf(vertices[a].y, vertices[b].y), maxf(vertices[c].y, vertices[d].y))
			# Skip gaps and ledges so the overlay stays on the sampled surfaces.
			if high - low <= maxf(0.26, step * 1.8):
				indices.append_array(PackedInt32Array([a, b, c, b, d, c]))

	var mesh := ArrayMesh.new()
	if not indices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := ShaderMaterial.new()
		material.shader = WARNING_SHADER
		mesh.surface_set_material(0, material)
	return mesh
