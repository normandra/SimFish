shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

global uniform vec3 sun_world_dir;
global uniform float weather_wind;
global uniform float fog_density;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_texture = false;
uniform float sway_strength = 0.045;
uniform float sway_speed = 1.65;
uniform float min_sway_height = 0.25;

varying vec3 world_pos;
varying vec3 sun_view_dir;
varying vec3 planet_up_v;

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float height_factor = clamp((VERTEX.y - min_sway_height) * 1.4, 0.0, 1.0);
	float eff_speed = sway_speed * (1.0 + weather_wind * 0.9);
	float eff_strength = sway_strength * (1.0 + weather_wind * 2.4);
	float phase = TIME * eff_speed + world_origin.x * 0.73 + world_origin.y * 0.41 + world_origin.z * 0.51;
	VERTEX.x += sin(phase) * eff_strength * height_factor;
	VERTEX.z += cos(phase * 0.83) * eff_strength * 0.7 * height_factor;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	sun_view_dir = normalize((VIEW_MATRIX * vec4(sun_world_dir, 0.0)).xyz);
	planet_up_v = normalize((VIEW_MATRIX * vec4(normalize(world_pos), 0.0)).xyz);
}

void fragment() {
	vec4 tex_col = use_texture ? texture(albedo_tex, UV) : vec4(1.0);
	ALBEDO = albedo_color.rgb * tex_col.rgb;
	BACKLIGHT = vec3(0.24, 0.30, 0.10);
	ROUGHNESS = 0.86;
	SPECULAR = 0.25;
	METALLIC = 0.0;

	float p_sun_f = dot(normalize(world_pos), normalize(sun_world_dir));
	float day_f = smoothstep(-0.18, 0.22, p_sun_f);
	float twi_f = exp(-pow((p_sun_f - 0.02) / 0.22, 2.0));
	vec3 fog_col = mix(vec3(0.06, 0.10, 0.22), vec3(0.56, 0.78, 0.96), day_f);
	fog_col = mix(fog_col, vec3(0.95, 0.56, 0.34), twi_f * 0.75);
	float limb_graz = pow(1.0 - clamp(abs(dot(normalize(planet_up_v), normalize(VIEW))), 0.0, 1.0), 2.4);
	float view_dist_f = smoothstep(26.0, 96.0, length(VERTEX));
	float fog_amt = clamp((limb_graz * 0.48 + view_dist_f * 0.58) * fog_density * 1.35, 0.0, 0.52);
	ALBEDO = mix(ALBEDO, fog_col, fog_amt * 0.58);
	EMISSION += fog_col * fog_amt * (0.14 + 0.10 * day_f);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (LIGHT_IS_DIRECTIONAL) {
		float is_sun = smoothstep(0.88, 0.98, dot(LIGHT, normalize(sun_view_dir)));
		float planet_sun = dot(normalize(world_pos), normalize(sun_world_dir));
		float horizon_mask = smoothstep(-0.14, 0.08, planet_sun);
		float soft_att = smoothstep(0.04, 0.96, ATTENUATION);
		float band = smoothstep(-0.28, 0.72, ndl) * soft_att * horizon_mask;
		float twilight = exp(-pow((planet_sun - 0.02) / 0.20, 2.0));

		// Sky Dome GI + Sunlit Grass Upward Bounce + Subsurface Leaf Translucency
		vec3 p_up = normalize(planet_up_v);
		float sky_fac = clamp(dot(NORMAL, p_up) * 0.55 + 0.45, 0.0, 1.0);
		vec3 sky_gi = mix(vec3(0.40, 0.58, 0.92), vec3(0.56, 0.44, 0.74), twilight) * sky_fac * horizon_mask * 0.32;

		float ground_fac = clamp(dot(NORMAL, -p_up) * 0.65 + 0.35, 0.0, 1.0);
		vec3 ground_gi = mix(vec3(0.46, 0.68, 0.32), vec3(0.92, 0.50, 0.24), twilight) * ground_fac * horizon_mask * (0.28 + 0.14 * soft_att);

		float sss = pow(max(dot(VIEW, -LIGHT), 0.0001), 3.0) * horizon_mask * (0.35 + 0.65 * soft_att);
		vec3 sss_col = vec3(0.52, 0.68, 0.18) * LIGHT_COLOR * sss * 0.45;

		vec3 sun_contrib = LIGHT_COLOR * (band + vec3(1.0, 0.44, 0.16) * twilight * smoothstep(-0.15, 0.25, ndl) * soft_att * 0.28) + sky_gi + ground_gi + sss_col;

		float fill_band = smoothstep(-0.25, 0.70, ndl) * 0.65;
		vec3 fill_contrib = LIGHT_COLOR * fill_band;

		DIFFUSE_LIGHT += ALBEDO * mix(fill_contrib, sun_contrib, is_sun);

		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 0.999), 3.0);
		float sun_mask = smoothstep(-0.1, 0.5, ndl) * soft_att * horizon_mask * is_sun;
		SPECULAR_LIGHT += vec3(0.86, 0.96, 0.65) * LIGHT_COLOR * fresnel * sun_mask * 0.16;
	} else {
		float p_lit = max(ndl * 0.76 + 0.24, 0.0) * ATTENUATION;
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * p_lit;
	}
}
