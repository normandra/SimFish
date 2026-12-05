shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 ring_color : source_color = vec4(1.0, 0.82, 0.25, 0.92);
uniform float inner_radius = 0.36;
uniform float outer_radius = 0.47;
uniform float segments = 12.0;
uniform float spin_speed = 1.1;

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float r = length(centered);
	float angle = atan(centered.y, centered.x) + TIME * spin_speed;
	float ring_mask = smoothstep(inner_radius - 0.025, inner_radius + 0.015, r)
		* (1.0 - smoothstep(outer_radius - 0.015, outer_radius + 0.025, r));
	float dash = smoothstep(0.15, 0.55, sin(angle * segments) * 0.5 + 0.5);
	float pulse = 0.82 + 0.18 * sin(TIME * 3.6);
	float alpha = ring_mask * mix(0.45, 1.0, dash) * ring_color.a * pulse;
	ALBEDO = ring_color.rgb;
	ALPHA = alpha;
}
