shader_type spatial;

uniform sampler2D wall : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D top : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D moss : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 stone_tint : source_color = vec4(1.0);
uniform float wall_scale = 0.30;
uniform float top_scale = 0.40;
uniform float moss_strength = 0.42;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 weights = pow(abs(normalize(world_normal)), vec3(5.0));
	weights /= weights.x + weights.y + weights.z;
	vec3 side_x = texture(wall, vec2(world_position.z, -world_position.y) * wall_scale).rgb;
	vec3 side_z = texture(wall, vec2(world_position.x, -world_position.y) * wall_scale).rgb;
	vec3 cap = texture(top, world_position.xz * top_scale).rgb;
	vec3 stone = side_x * weights.x + cap * weights.y + side_z * weights.z;

	vec2 moss_uv = vec2(world_position.x + world_position.z * 0.79, -world_position.y);
	vec3 growth = texture(moss, moss_uv * 0.47).rgb;
	float damp_height = 0.38 + 0.28 * sin(world_position.x * 1.4 + world_position.z * 0.8);
	float damp = 1.0 - smoothstep(0.02, 0.97, world_position.y - damp_height);
	float growth_mask = damp * (1.0 - weights.y * 0.85) * moss_strength;

	ALBEDO = mix(stone * stone_tint.rgb, growth, growth_mask);
	ROUGHNESS = 0.94;
}
