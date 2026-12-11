shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

instance uniform bool in_range = true;

void fragment() {
	float radius = length(UV - vec2(0.5));
	float edge = fwidth(radius);
	float rim = 1.0 - smoothstep(0.023 - edge, 0.023 + edge, abs(radius - 0.40));
	float outline = 1.0 - smoothstep(0.044 - edge, 0.044 + edge, abs(radius - 0.40));
	float center_dot = 1.0 - smoothstep(0.034 - edge, 0.034 + edge, radius);
	float fill = 1.0 - smoothstep(0.40 - edge, 0.40 + edge, radius);
	vec3 color = in_range ? vec3(1.0, 0.80, 0.36) : vec3(1.0, 0.38, 0.32);
	float highlight = max(rim, center_dot);
	ALBEDO = mix(color * 0.18, color, max(highlight, 1.0 - outline));
	ALPHA = max(highlight, max(outline * 0.68, fill * 0.16));
}
