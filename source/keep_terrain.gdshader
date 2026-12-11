shader_type spatial;

uniform sampler2D grass : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D dirt : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D moss : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D paving : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rock : source_color, repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 terrain_position;
varying vec3 terrain_normal;

void vertex() {
	terrain_position = VERTEX;
	terrain_normal = NORMAL;
}

vec3 cliff_color(vec3 position, vec3 normal) {
	vec3 weights = pow(abs(normal), vec3(4.0));
	weights /= dot(weights, vec3(1.0));
	vec3 across_x = texture(rock, position.zy * vec2(0.17, 0.26)).rgb;
	vec3 across_y = texture(rock, position.xz * 0.17).rgb;
	vec3 across_z = texture(rock, position.xy * vec2(0.17, 0.26)).rgb;
	vec2 layer_uv = vec2(position.x + position.z * 0.6, position.y + position.x * 0.14);
	float weathering = texture(rock, layer_uv * vec2(0.045, 0.15)).r;
	return (across_x * weights.x + across_y * weights.y + across_z * weights.z)
		* vec3(0.42, 0.46, 0.48) * mix(0.62, 1.12, weathering);
}

void fragment() {
	vec3 grass_color = texture(grass, UV * 0.32).rgb;
	vec3 dirt_color = texture(dirt, UV * 0.31).rgb;
	vec3 moss_color = texture(moss, UV * 0.23).rgb;
	vec3 stone_color = texture(paving, UV * 0.40).rgb;

	float patch = COLOR.b;
	float worn = smoothstep(0.56, 0.77, patch) * 0.72;
	float damp = (1.0 - smoothstep(0.28, 0.47, patch)) * 0.6;
	vec3 meadow = mix(grass_color, moss_color, damp) * vec3(0.85, 0.86, 0.78);
	meadow *= mix(0.88, 1.12, patch);
	meadow = mix(meadow, dirt_color, worn);
	vec3 normal = normalize(terrain_normal);
	float steep = smoothstep(0.13, 0.48, 1.0 - normal.y + (patch - 0.5) * 0.22);
	float high_rock = smoothstep(6.0, 23.0, terrain_position.y + (patch - 0.5) * 10.0);
	meadow = mix(meadow, cliff_color(terrain_position, normal), max(steep, high_rock));

	float grain = dot(dirt_color, vec3(0.30, 0.59, 0.11)) - 0.35;
	float track = smoothstep(0.15, 0.86, COLOR.r + grain * 0.28);
	float stones = smoothstep(0.17, 0.82, COLOR.g + grain * 0.45);
	ALBEDO = mix(meadow, mix(dirt_color, stone_color, stones), track);
	ROUGHNESS = 1.0;
}
