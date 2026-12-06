shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

global uniform vec3 sun_world_dir;

uniform sampler2D water_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_col : source_color = vec3(0.18, 0.64, 0.78);
uniform vec3 deep_col : source_color = vec3(0.08, 0.28, 0.54);

varying vec3 world_pos;
varying vec3 sun_view_dir;

void vertex() {
	vec3 world_dir = normalize(VERTEX);
	float wave = sin(TIME * 2.1 + VERTEX.x * 1.4 + VERTEX.z * 1.2) * cos(TIME * 1.6 + VERTEX.y * 1.3);
	VERTEX += world_dir * wave * 0.045;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	sun_view_dir = normalize((VIEW_MATRIX * vec4(sun_world_dir, 0.0)).xyz);
}

void fragment() {
	vec2 uv1 = UV * 10.0 + vec2(TIME * 0.015, TIME * 0.010);
	vec2 uv2 = UV * 14.0 - vec2(TIME * 0.012, -TIME * 0.014);
	float tex_a = texture(water_tex, uv1).r;
	float tex_b = texture(water_tex, uv2).r;
	float ripple = (tex_a + tex_b) * 0.5;

	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.5);
	vec3 base = mix(deep_col, shallow_col, clamp(ripple * 0.75 + fresnel * 0.45, 0.0, 1.0));
	float crest = smoothstep(0.68, 0.84, ripple);
	base = mix(base, vec3(0.86, 0.96, 1.0), crest * 0.38);

	ALBEDO = base;
	ALPHA = mix(0.84, 0.96, fresnel);
	ROUGHNESS = 0.14;
	SPECULAR = 0.85;
	METALLIC = 0.05;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (LIGHT_IS_DIRECTIONAL) {
		float is_sun = smoothstep(0.88, 0.98, dot(LIGHT, normalize(sun_view_dir)));
		float planet_sun = dot(normalize(world_pos), normalize(sun_world_dir));
		float horizon_mask = smoothstep(-0.14, 0.08, planet_sun);
		float ramp = smoothstep(-0.08, 0.25, ndl) * ATTENUATION * horizon_mask;
		float twilight = exp(-pow((planet_sun - 0.02) / 0.20, 2.0)) * smoothstep(-0.15, 0.25, ndl) * ATTENUATION;
		vec3 sun_contrib = LIGHT_COLOR * (ramp + vec3(1.0, 0.44, 0.16) * twilight * 0.36);

		float fill_band = smoothstep(-0.25, 0.70, ndl) * 0.65;
		vec3 fill_contrib = LIGHT_COLOR * fill_band;

		DIFFUSE_LIGHT += ALBEDO * mix(fill_contrib, sun_contrib, is_sun) * 0.95;

		vec3 h = normalize(LIGHT + VIEW);
		float spec = pow(max(dot(NORMAL, h), 0.0), 48.0) * ATTENUATION * horizon_mask * is_sun;
		vec3 glint_col = mix(LIGHT_COLOR, vec3(1.0, 0.58, 0.28), clamp(twilight * 1.4, 0.0, 0.75));
		SPECULAR_LIGHT += glint_col * spec * 0.90;
	} else {
		float p_lit = max(ndl, 0.0) * ATTENUATION;
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * p_lit * 0.85;
		vec3 h = normalize(LIGHT + VIEW);
		float spec = pow(max(dot(NORMAL, h), 0.0), 32.0) * ATTENUATION;
		SPECULAR_LIGHT += LIGHT_COLOR * spec * 0.45;
	}
}
