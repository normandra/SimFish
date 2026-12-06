shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec3 cloud_lit : source_color = vec3(1.0, 0.97, 0.92);
uniform vec3 cloud_shadow : source_color = vec3(0.62, 0.70, 0.88);

void fragment() {
	ALBEDO = cloud_lit;
	ROUGHNESS = 0.95;
	SPECULAR = 0.08;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float ramp = smoothstep(-0.20, 0.35, ndl);
	vec3 c = mix(cloud_shadow, cloud_lit, ramp);
	DIFFUSE_LIGHT += c * LIGHT_COLOR * ATTENUATION * mix(0.45, 1.0, ramp);
}
