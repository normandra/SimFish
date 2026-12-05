shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D atlas_tex : source_color, filter_linear_mipmap;

void fragment() {
	vec4 tex_col = texture(atlas_tex, UV);
	ALBEDO = tex_col.rgb * COLOR.rgb;
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
}
