shader_type sky;

global uniform vec3 sun_world_dir;

float hash31(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p.zxy, p.yxz + 19.19);
	return fract(p.x * p.y * p.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = mix(vec3(0.015, 0.022, 0.065), vec3(0.045, 0.070, 0.165), smoothstep(-0.8, 0.8, d.y));

	// Subtle cosmic nebula ribbon across deep space
	float band = exp(-pow((d.y * 0.55 + d.x * 0.72 - d.z * 0.42) * 3.0, 2.0));
	col += vec3(0.055, 0.085, 0.19) * band * 0.72;

	// Wide atmospheric-space solar glare around the real 3D Sun (dimming stars right behind the Sun)
	float sun_dot = max(dot(d, normalize(sun_world_dir)), 0.0);
	float sun_glare = pow(sun_dot, 14.0) * 0.28 + pow(sun_dot, 4.0) * 0.05;
	col += vec3(1.0, 0.74, 0.42) * sun_glare;

	// Crisp twinkling deep-space starfield across all directions
	vec3 star_cell = floor(d * 128.0);
	float star_rnd = hash31(star_cell);
	if (star_rnd > 0.985) {
		vec3 cell_center = normalize(star_cell + 0.5);
		float dist = length(d - cell_center) * 128.0;
		float twinkle = 0.65 + 0.35 * sin(TIME * (1.8 + star_rnd * 4.0) + star_rnd * 40.0);
		float star = smoothstep(0.42, 0.04, dist) * twinkle;
		float glare_dim = 1.0 - smoothstep(0.70, 0.96, sun_dot);
		vec3 star_tint = mix(vec3(0.75, 0.88, 1.0), vec3(1.0, 0.90, 0.72), fract(star_rnd * 97.0));
		col += star_tint * star * glare_dim * 1.15;
	}

	COLOR = col;
}
