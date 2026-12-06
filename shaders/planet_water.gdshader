shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform sampler2D water_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_col : source_color = vec3(0.18, 0.64, 0.78);
uniform vec3 deep_col : source_color = vec3(0.08, 0.28, 0.54);
uniform vec3 shadow_tint : source_color = vec3(0.16, 0.22, 0.44);

varying vec3 world_dir;

void vertex() {
	world_dir = normalize(VERTEX);
	float wave = sin(TIME * 2.1 + VERTEX.x * 1.4 + VERTEX.z * 1.2) * cos(TIME * 1.6 + VERTEX.y * 1.3);
	VERTEX += world_dir * wave * 0.045;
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
	float ramp = smoothstep(-0.10, 0.25, ndl);
	vec3 diff = mix(ALBEDO * shadow_tint * 0.55, ALBEDO, ramp);
	DIFFUSE_LIGHT += diff * LIGHT_COLOR * ATTENUATION * 0.95;

	vec3 h = normalize(LIGHT + VIEW);
	float spec = pow(max(dot(NORMAL, h), 0.0), 48.0) * ATTENUATION;
	SPECULAR_LIGHT += LIGHT_COLOR * spec * 0.85;
}
