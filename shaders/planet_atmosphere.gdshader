shader_type spatial;
render_mode blend_add, cull_front, depth_draw_never, unshaded;

uniform vec3 sun_dir = vec3(0.5, 0.6, 0.5);
uniform vec3 day_rim_color : source_color = vec3(0.32, 0.68, 1.0);
uniform vec3 sunset_rim_color : source_color = vec3(1.0, 0.48, 0.24);
uniform vec3 night_rim_color : source_color = vec3(0.18, 0.32, 0.72);
uniform float day_factor = 1.0;
uniform float sunset_factor = 0.0;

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

	float sun_wrap = smoothstep(-0.35, 0.75, dot(world_nrm, normalize(sun_dir)));
	vec3 day_col = mix(day_rim_color * 0.55, day_rim_color, sun_wrap);
	vec3 col = mix(night_rim_color, day_col, day_factor);
	col = mix(col, sunset_rim_color, sunset_factor * (0.45 + 0.55 * sun_wrap));

	ALBEDO = col;
	ALPHA = clamp(halo * (0.28 + 0.32 * day_factor + 0.28 * sunset_factor), 0.0, 0.58);
}
