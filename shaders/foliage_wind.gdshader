shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_texture = false;
uniform float sway_strength = 0.045;
uniform float sway_speed = 1.65;
uniform float min_sway_height = 0.25;
uniform vec3 shadow_tint : source_color = vec3(0.22, 0.28, 0.48);

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float height_factor = clamp((VERTEX.y - min_sway_height) * 1.4, 0.0, 1.0);
	float phase = TIME * sway_speed + world_origin.x * 0.73 + world_origin.y * 0.41 + world_origin.z * 0.51;
	VERTEX.x += sin(phase) * sway_strength * height_factor;
	VERTEX.z += cos(phase * 0.83) * sway_strength * 0.7 * height_factor;
}

void fragment() {
	vec4 tex_col = use_texture ? texture(albedo_tex, UV) : vec4(1.0);
	ALBEDO = albedo_color.rgb * tex_col.rgb;
	BACKLIGHT = vec3(0.24, 0.30, 0.10);
	ROUGHNESS = 0.86;
	SPECULAR = 0.25;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float band = smoothstep(-0.10, 0.26, ndl);
	float lit_strength = mix(0.24, 1.0, band);
	vec3 tinted = mix(shadow_tint, vec3(1.0), band);
	DIFFUSE_LIGHT += ALBEDO * tinted * LIGHT_COLOR * ATTENUATION * lit_strength;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float sun_mask = smoothstep(-0.1, 0.5, ndl);
	SPECULAR_LIGHT += vec3(0.86, 0.96, 0.65) * LIGHT_COLOR * fresnel * sun_mask * ATTENUATION * 0.20;
}
