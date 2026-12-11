shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

instance uniform float progress : hint_range(0.0, 1.0) = 0.0;
instance uniform float radius = 1.0;
varying vec3 ground_offset;

void vertex() {
	ground_offset = VERTEX;
}

void fragment() {
	float distance_to_center = length(ground_offset) / radius;
	float edge = max(fwidth(distance_to_center), 0.005);
	float rim_distance = abs(distance_to_center - 1.0);
	float outline = 1.0 - smoothstep(0.05 - edge, 0.05 + edge, rim_distance);
	float rim = 1.0 - smoothstep(0.021 - edge, 0.021 + edge, rim_distance);
	float disk = 1.0 - smoothstep(1.0 - edge, 1.0 + edge, distance_to_center);
	float fill = (1.0 - smoothstep(progress - edge, progress + edge, distance_to_center)) * disk;
	float wave = (1.0 - smoothstep(0.012 - edge, 0.012 + edge, abs(distance_to_center - progress))) * disk;
	vec2 cross_offset = abs(ground_offset.xz) / radius;
	float cross_extent = max(cross_offset.x, cross_offset.y);
	float cross_width = min(cross_offset.x, cross_offset.y);
	float crosshair = (1.0 - smoothstep(0.10, 0.11, cross_extent)) *
		(1.0 - smoothstep(0.009, 0.02, cross_width));
	vec3 ember = vec3(1.0, 0.26, 0.07);
	vec3 hot = vec3(1.0, 0.73, 0.32);
	float highlight = max(max(rim, wave), crosshair);
	ALBEDO = mix(mix(ember, vec3(0.22, 0.026, 0.025), outline), mix(ember, hot, progress), highlight);
	ALPHA = max(highlight * 0.95, max(outline * 0.9, disk * 0.20 + fill * 0.28));
}
