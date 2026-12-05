shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_texture = false;
uniform float sway_strength = 0.045;
uniform float sway_speed = 1.65;
uniform float min_sway_height = 0.25;

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float height_factor = clamp((VERTEX.y - min_sway_height) * 1.4, 0.0, 1.0);
	float phase = TIME * sway_speed + world_origin.x * 0.73 + world_origin.z * 0.51;
	VERTEX.x += sin(phase) * sway_strength * height_factor;
	VERTEX.z += cos(phase * 0.83) * sway_strength * 0.7 * height_factor;
}

void fragment() {
	vec4 tex_col = use_texture ? texture(albedo_tex, UV) : vec4(1.0);
	ALBEDO = albedo_color.rgb * tex_col.rgb;
	BACKLIGHT = vec3(0.22, 0.28, 0.10);
	ROUGHNESS = 0.86;
	SPECULAR = 0.28;
	METALLIC = 0.0;
}
