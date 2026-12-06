shader_type spatial;
render_mode blend_add, cull_disabled, depth_draw_never, unshaded;

uniform vec3 track_color : source_color = vec3(0.58, 0.72, 0.96);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float planet_fade = smoothstep(18.0, 34.0, length(world_pos));
	ALBEDO = track_color;
	ALPHA = clamp(planet_fade * 0.20, 0.0, 0.22);
}
