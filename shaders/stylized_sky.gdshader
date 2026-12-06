shader_type sky;

uniform vec3 sun_dir = vec3(0.5, 0.6, 0.5);
uniform vec3 moon_dir = vec3(-0.5, 0.5, -0.5);
uniform float day_factor = 1.0;
uniform float sunset_factor = 0.0;
uniform vec3 sky_top : source_color = vec3(0.14, 0.38, 0.78);
uniform vec3 sky_horizon : source_color = vec3(0.58, 0.78, 0.96);
uniform vec3 sky_bottom : source_color = vec3(0.18, 0.34, 0.58);

float hash31(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p.zxy, p.yxz + 19.19);
	return fract(p.x * p.y * p.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up_grad = smoothstep(-0.35, 0.75, d.y);
	vec3 col = mix(sky_bottom, sky_horizon, smoothstep(-0.6, 0.08, d.y));
	col = mix(col, sky_top, up_grad);

	// Sun disc + warm solar corona
	float sun_dot = max(dot(d, normalize(sun_dir)), 0.0);
	float sun_disc = smoothstep(0.9965, 0.9985, sun_dot);
	float sun_halo = pow(sun_dot, 10.0) * (0.38 + sunset_factor * 0.48);
	vec3 sun_col = mix(vec3(1.0, 0.94, 0.78), vec3(1.0, 0.55, 0.24), sunset_factor);
	col += sun_col * (sun_halo + sun_disc * 2.2) * clamp(day_factor + sunset_factor * 0.8, 0.0, 1.0);

	// Soft Moon disc + cool silver halo
	float moon_dot = max(dot(d, normalize(moon_dir)), 0.0);
	float moon_disc = smoothstep(0.9975, 0.9988, moon_dot);
	float moon_halo = pow(moon_dot, 24.0) * 0.28;
	float night_vis = clamp(1.0 - day_factor * 1.15, 0.0, 1.0);
	col += vec3(0.76, 0.86, 1.0) * (moon_disc * 1.4 + moon_halo) * night_vis;

	// Twinkling procedural starfield & faint nebula band emerging at dusk & night
	float star_vis = smoothstep(0.55, 0.0, day_factor);
	vec3 star_cell = floor(d * 115.0);
	float star_rnd = hash31(star_cell);
	if (star_rnd > 0.986 && star_vis > 0.01) {
		vec3 cell_center = normalize(star_cell + 0.5);
		float dist = length(d - cell_center) * 115.0;
		float twinkle = 0.65 + 0.35 * sin(TIME * (1.8 + star_rnd * 4.0) + star_rnd * 40.0);
		float star = smoothstep(0.45, 0.05, dist) * twinkle;
		vec3 star_tint = mix(vec3(0.75, 0.88, 1.0), vec3(1.0, 0.90, 0.72), fract(star_rnd * 97.0));
		col += star_tint * star * star_vis * 1.1;
	}

	// Subtle cosmic dust ribbon
	float band = exp(-pow((d.y * 0.6 + d.x * 0.8) * 3.2, 2.0));
	col += vec3(0.08, 0.12, 0.24) * band * night_vis * 0.55;

	COLOR = col;
}
