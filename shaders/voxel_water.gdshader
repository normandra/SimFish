shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D water_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 shallow_tint : source_color = vec4(0.18, 0.56, 0.72, 0.78);

void vertex() {
	VERTEX.y += sin(TIME * 2.1 + VERTEX.x * 1.9 + VERTEX.z * 1.4) * 0.025;
}

void fragment() {
	vec2 uv1 = UV * 2.0 + vec2(TIME * 0.04, TIME * 0.025);
	vec2 uv2 = UV * 2.0 - vec2(TIME * 0.03, -TIME * 0.035);
	vec3 tex_a = texture(water_tex, uv1).rgb;
	vec3 tex_b = texture(water_tex, uv2).rgb;
	vec3 col = mix(tex_a, tex_b, 0.5) * shallow_tint.rgb * 1.35;
	ALBEDO = col;
	ALPHA = shallow_tint.a;
	ROUGHNESS = 0.16;
	SPECULAR = 0.75;
	METALLIC = 0.05;
}
