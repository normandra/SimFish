shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform sampler2D atlas_tex : source_color, filter_linear_mipmap;
uniform vec3 shadow_tint : source_color = vec3(0.24, 0.28, 0.48);
uniform vec3 rim_tint : source_color = vec3(0.95, 0.88, 0.70);

float tex_luma(vec2 uv) {
	vec3 c = texture(atlas_tex, uv).rgb;
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void fragment() {
	vec4 tex_col = texture(atlas_tex, UV);
	float luma = dot(tex_col.rgb, vec3(0.299, 0.587, 0.114));
	vec3 base_col = mix(vec3(luma), tex_col.rgb, 0.82) * COLOR.rgb;

	// Subtle procedural micro-bump from atlas luminance gradients
	float du = 1.0 / 512.0;
	float dv = 1.0 / 384.0;
	float gx = tex_luma(UV + vec2(du, 0.0)) - tex_luma(UV - vec2(du, 0.0));
	float gy = tex_luma(UV + vec2(0.0, dv)) - tex_luma(UV - vec2(0.0, dv));
	NORMAL = normalize(NORMAL + vec3(-gx * 1.45, -gy * 1.45, 0.0));

	ALBEDO = base_col;
	AO = mix(0.45, 1.0, COLOR.a);
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = 0.88;
	SPECULAR = 0.28;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// Painterly stepped diffuse with luminous chromatic indigo shadow ramp
	float band = smoothstep(-0.08, 0.28, ndl);
	float lit_strength = mix(0.22, 1.0, band);
	vec3 tinted_shadow = mix(shadow_tint, vec3(1.0), band);
	DIFFUSE_LIGHT += ALBEDO * tinted_shadow * LIGHT_COLOR * ATTENUATION * lit_strength;

	// Subtle warm Fresnel rim along sunlit horizon & cliff ledges
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.2);
	float sun_mask = smoothstep(-0.1, 0.5, ndl);
	SPECULAR_LIGHT += rim_tint * LIGHT_COLOR * fresnel * sun_mask * ATTENUATION * 0.22;
}
