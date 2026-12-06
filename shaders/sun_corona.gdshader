shader_type spatial;
render_mode blend_add, cull_front, depth_draw_never, unshaded;

uniform vec3 corona_color : source_color = vec3(1.0, 0.68, 0.28);

void fragment() {
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float halo = pow(ndotv, 3.2) * 0.85;
	ALBEDO = corona_color * 1.35;
	ALPHA = clamp(halo, 0.0, 0.78);
}
