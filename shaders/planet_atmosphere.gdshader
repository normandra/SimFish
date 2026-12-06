shader_type spatial;
render_mode blend_add, cull_front, depth_draw_never, unshaded;

uniform vec3 sun_dir = vec3(-0.77, 0.59, 0.24);
uniform vec3 day_rim_color : source_color = vec3(0.30, 0.68, 1.0);
uniform vec3 sunset_rim_color : source_color = vec3(1.0, 0.46, 0.20);
uniform vec3 night_rim_color : source_color = vec3(0.10, 0.18, 0.44);

varying vec3 world_nrm;

void vertex() {
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	// Softly wisp from 0.0 at outer shell edge up to a gentle horizon glow near planet surface
	float outer_wisp = pow(smoothstep(0.0, 0.60, ndotv), 2.5);
	float inner_fade = 1.0 - smoothstep(0.56, 0.94, ndotv);
	float halo = outer_wisp * inner_fade * 1.45;

	float sun_dot = dot(world_nrm, normalize(sun_dir));
	float day_w = smoothstep(-0.15, 0.45, sun_dot);
	float sunset_w = exp(-pow((sun_dot - 0.02) / 0.24, 2.0));

	vec3 col = mix(night_rim_color, day_rim_color, day_w);
	col = mix(col, sunset_rim_color, clamp(sunset_w * 0.85, 0.0, 1.0));

	ALBEDO = col;
	ALPHA = clamp(halo * mix(0.14, 0.56, clamp(day_w + sunset_w * 0.9, 0.0, 1.0)), 0.0, 0.58);
}
