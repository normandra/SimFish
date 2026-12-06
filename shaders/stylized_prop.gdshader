shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_texture = false;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform vec3 shadow_tint : source_color = vec3(0.26, 0.30, 0.50);
uniform vec3 rim_tint : source_color = vec3(1.0, 0.90, 0.72);

void fragment() {
	vec4 tex_col = use_texture ? texture(albedo_tex, UV) : vec4(1.0);
	ALBEDO = albedo_color.rgb * tex_col.rgb;
	EMISSION = emission_color * emission_energy;
	ROUGHNESS = 0.82;
	SPECULAR = 0.30;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float band = smoothstep(-0.12, 0.24, ndl);
	float lit_strength = mix(0.26, 1.0, band);
	vec3 tinted = mix(shadow_tint, vec3(1.0), band);
	DIFFUSE_LIGHT += ALBEDO * tinted * LIGHT_COLOR * ATTENUATION * lit_strength;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float sun_mask = smoothstep(-0.15, 0.45, ndl);
	SPECULAR_LIGHT += rim_tint * LIGHT_COLOR * fresnel * sun_mask * ATTENUATION * 0.25;
}
