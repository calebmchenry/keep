shader_type spatial;

varying vec3 rock_position;
varying vec3 view_position;

vec3 cell_hash(vec3 cell) {
	vec3 seeds = vec3(
		dot(cell, vec3(127.1, 311.7, 74.7)),
		dot(cell, vec3(269.5, 183.3, 246.1)),
		dot(cell, vec3(113.5, 271.9, 124.6))
	);
	return fract(sin(seeds) * 43758.5453);
}

void vertex() {
	rock_position = VERTEX;
	vec3 direction = normalize(VERTEX);
	float shape = 1.0 + 0.14 * sin(dot(direction, vec3(4.0, 7.0, 5.0)));
	VERTEX *= shape * vec3(0.86, 0.97, 1.18);
	view_position = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 p = rock_position * 10.0;
	vec3 cell = floor(p);
	vec3 local = fract(p);
	float nearest = 10.0;
	float second = 10.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			for (int z = -1; z <= 1; z++) {
				vec3 neighbor = vec3(float(x), float(y), float(z));
				vec3 offset = neighbor + mix(vec3(0.16), vec3(0.84), cell_hash(cell + neighbor)) - local;
				float squared_distance = dot(offset, offset);
				second = min(second, max(nearest, squared_distance));
				nearest = min(nearest, squared_distance);
			}
		}
	}
	float seam = second - nearest;
	float hot = 1.0 - smoothstep(0.02, 0.105, seam);
	float edge_glow = 1.0 - smoothstep(0.04, 0.22, seam);
	vec3 facet = normalize(cross(dFdx(view_position), dFdy(view_position)));
	NORMAL = facet * sign(dot(facet, NORMAL));
	ALBEDO = mix(vec3(0.075, 0.043, 0.065), vec3(0.55, 0.10, 0.025), edge_glow);
	EMISSION = vec3(1.0, 0.22, 0.035) * (hot * 1.7 + edge_glow * 0.13);
	ROUGHNESS = 0.9;
}
