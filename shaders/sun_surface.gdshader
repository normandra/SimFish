shader_type spatial;
render_mode unshaded, cull_back;

varying vec3 local_dir;

void vertex() {
	local_dir = normalize(VERTEX);
}

void fragment() {
	vec3 p = local_dir * 4.2;
	float t = TIME * 0.45;
	float g1 = sin(p.x * 3.1 + t) * cos(p.y * 2.9 - t * 0.7) * sin(p.z * 3.4 + t * 0.5);
	float g2 = sin(p.y * 6.3 - t * 1.1) * cos(p.z * 5.8 + t * 0.9) * sin(p.x * 6.1 - t * 0.6);
	float turb = clamp(0.5 + g1 * 0.35 + g2 * 0.22, 0.0, 1.0);

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float core_f = smoothstep(0.15, 0.92, ndotv);

	vec3 hot_core = vec3(2.4, 2.0, 1.2);
	vec3 fiery_limb = vec3(2.0, 0.85, 0.22);
	vec3 plasma = mix(fiery_limb, hot_core, clamp(core_f * 0.75 + turb * 0.35, 0.0, 1.0));
	ALBEDO = plasma;
}
