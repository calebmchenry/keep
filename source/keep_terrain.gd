@tool
extends StaticBody3D

const HALF_WIDTH := 118
const BACK_EDGE := -132
const FRONT_EDGE := 168
const GRID_WIDTH := HALF_WIDTH * 2 + 1
const GRID_DEPTH := FRONT_EDGE - BACK_EDGE + 1

# Summit x/z, radius, and rise above the connecting ridge, in meters.
const SUMMITS: Array[Vector4] = [
	Vector4(-88, 96, 34, 22),
	Vector4(-69, 58, 29, 23),
	Vector4(-63, -1, 32, 26),
	Vector4(-58, -48, 33, 29),
	Vector4(-31, -90, 38, 31),
	Vector4(6, -83, 28, 19),
	Vector4(43, -96, 38, 38),
	Vector4(64, -52, 30, 24),
	Vector4(67, 0, 28, 21),
	Vector4(74, 54, 32, 26),
	Vector4(96, 96, 33, 22),
]

@export var foundation_half_size := Vector2(10.0, 6.5)
@export var gate_positions_x := PackedFloat32Array([0.0])
@export var gate_front_z := 7.0
@export var gate_sill_height := 0.015


func _ready() -> void:
	var hills := FastNoiseLite.new()
	hills.seed = 426
	hills.frequency = 0.032
	hills.fractal_octaves = 3

	var patches := FastNoiseLite.new()
	patches.seed = 157
	patches.frequency = 0.17
	patches.fractal_octaves = 3

	var crags := FastNoiseLite.new()
	crags.seed = 819
	crags.frequency = 0.095
	crags.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	crags.fractal_octaves = 4

	var heights := PackedFloat32Array()
	heights.resize(GRID_WIDTH * GRID_DEPTH)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	for row in range(GRID_DEPTH):
		var z := float(row + BACK_EDGE)
		var gate_depth := z - gate_front_z
		var bend := sin(maxf(gate_depth - 32.0, 0.0) * 0.09) * 7.0
		var path_width := lerpf(1.2, 2.2, smoothstep(0.0, 16.0, gate_depth))

		for column in range(GRID_WIDTH):
			var x := float(column - HALF_WIDTH)
			var patch := patches.get_noise_2d(x, z)
			var path_distance := _nearest_gate_distance(x - bend) + patch * 1.05
			var path := 1.0 - smoothstep(path_width - 0.4, path_width + 1.0, path_distance)
			path *= smoothstep(-1.0, 0.0, gate_depth)
			var gate_paving := path * (1.0 - smoothstep(1.5, 8.0, gate_depth + patch * 2.0))
			var point := Vector2(x, z)
			var hills_noise := hills.get_noise_2dv(point)
			var height := _valley_height(point, hills_noise, path, gate_depth)
			height += _mountain_height(point, hills_noise, crags.get_noise_2dv(point))

			heights[row * GRID_WIDTH + column] = height
			surface.set_uv(point)
			surface.set_color(Color(path, gate_paving, patch * 0.5 + 0.5))
			surface.add_vertex(Vector3(x, height, z))

	for row in range(GRID_DEPTH - 1):
		for column in range(GRID_WIDTH - 1):
			var corner := row * GRID_WIDTH + column
			surface.add_index(corner)
			surface.add_index(corner + 1)
			surface.add_index(corner + GRID_WIDTH)
			surface.add_index(corner + 1)
			surface.add_index(corner + GRID_WIDTH + 1)
			surface.add_index(corner + GRID_WIDTH)

	surface.generate_normals()
	$Mesh.mesh = surface.commit()

	var heightmap := HeightMapShape3D.new()
	heightmap.map_width = GRID_WIDTH
	heightmap.map_depth = GRID_DEPTH
	heightmap.map_data = heights
	$Collision.position.z = (BACK_EDGE + FRONT_EDGE) * 0.5
	$Collision.shape = heightmap


func _nearest_gate_distance(x: float) -> float:
	var distance := INF
	for gate_x in gate_positions_x:
		distance = minf(distance, absf(x - gate_x))
	return distance


func _valley_height(point: Vector2, noise: float, path: float, gate_depth: float) -> float:
	var outside := point.abs() - foundation_half_size
	var from_foundation := maxf(outside.x, outside.y)
	var blend := smoothstep(0.0, 13.0, from_foundation)
	var rolling_ground := noise * 3.5 - 0.35
	var height := lerpf(-0.13, rolling_ground * (1.0 - path * 0.35), blend)

	# Meet the courtyard floor at both sills.
	var gate := 0.0
	if gate_depth > -1.2 and gate_depth < 4.0:
		gate = 1.0 - smoothstep(1.15, 2.25, _nearest_gate_distance(point.x))
		gate *= smoothstep(-1.2, 0.0, gate_depth) * (1.0 - smoothstep(1.0, 4.0, gate_depth))
	return lerpf(height, gate_sill_height, gate)


func _mountain_height(point: Vector2, noise: float, crags: float) -> float:
	var gate_depth := point.y - gate_front_z
	var flare := maxf(gate_depth - 1.0, 0.0)
	# The cliff feet meet the front corners, then diverge down the valley.
	var shoulder := 1.0 - smoothstep(1.0, 6.0, absf(gate_depth + 2.0))
	var side_foot := foundation_half_size.x + 4.8
	var west_foot := lerpf(side_foot + noise * 4.0, side_foot - 3.3, shoulder) + flare * 0.46
	var east_foot := lerpf(side_foot + 0.8 - noise * 4.0, side_foot - 3.3, shoulder) + flare * 0.55
	var rear_foot := foundation_half_size.y + 5.5 + noise * 4.0 + sin(point.x * 0.24) * 0.8
	var side_depth := maxf(-point.x - west_foot, point.x - east_foot)
	var cliff_depth := maxf(side_depth, -point.y - rear_foot)

	# Keep a continuous steep face below the individual summits.
	var cliff := 18.0 * smoothstep(-0.5, 8.0, cliff_depth)
	cliff += crags * 2.0 * smoothstep(0.5, 7.0, cliff_depth)
	var summit_height := 0.0
	for summit in SUMMITS:
		var distance := point.distance_to(Vector2(summit.x, summit.y))
		var profile := maxf(1.0 - distance / summit.z + noise * 0.27, 0.0)
		summit_height = maxf(summit_height, profile * profile * summit.w)
	var upper_slope := smoothstep(3.0, 15.0, cliff_depth)
	var fractured_rock := crags * 3.0 + noise * 5.0
	var mountains := cliff + upper_slope * (summit_height + fractured_rock)

	var map_edge := minf(HALF_WIDTH - absf(point.x), minf(point.y - BACK_EDGE, FRONT_EDGE - point.y))
	var outer_rise := (1.0 - smoothstep(0.0, 12.0, map_edge)) * (11.0 + noise * 4.0)
	return mountains + outer_rise
