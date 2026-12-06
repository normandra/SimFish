shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

global uniform vec3 sun_world_dir;

uniform float storm_darkness : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;
varying vec3 sun_view_dir;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	sun_view_dir = normalize((VIEW_MATRIX * vec4(sun_world_dir, 0.0)).xyz);
}

void fragment() {
	float planet_sun = dot(normalize(world_pos), normalize(sun_world_dir));
	float day_w = smoothstep(-0.14, 0.28, planet_sun);
	float twilight = exp(-pow((planet_sun - 0.02) / 0.24, 2.0));
	vec3 day_col = vec3(1.0, 0.97, 0.92);
	vec3 night_col = vec3(0.18, 0.24, 0.44);
	vec3 col = mix(night_col, day_col, day_w);
	col = mix(col, vec3(1.0, 0.66, 0.46), twilight * 0.72 * (1.0 - storm_darkness * 0.65));
	vec3 storm_col = mix(vec3(0.12, 0.16, 0.24), vec3(0.32, 0.37, 0.46), day_w);
	col = mix(col, storm_col, storm_darkness);
	ALBEDO = col;
	ROUGHNESS = 0.95;
	SPECULAR = 0.08;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (LIGHT_IS_DIRECTIONAL) {
		float is_sun = smoothstep(0.88, 0.98, dot(LIGHT, normalize(sun_view_dir)));
		float planet_sun = dot(normalize(world_pos), normalize(sun_world_dir));
		float horizon_mask = smoothstep(-0.14, 0.10, planet_sun);
		float ramp = smoothstep(-0.20, 0.35, ndl) * horizon_mask;
		vec3 sun_contrib = LIGHT_COLOR * mix(0.25, 1.0, ramp);
		vec3 fill_contrib = LIGHT_COLOR * smoothstep(-0.30, 0.75, ndl) * 0.70;
		DIFFUSE_LIGHT += ALBEDO * mix(fill_contrib, sun_contrib, is_sun);
	}
}
