shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

global uniform vec3 sun_world_dir;
global uniform float fog_density;

uniform sampler2D atlas_tex : source_color, filter_linear_mipmap;
uniform sampler2D moisture_map : filter_linear, repeat_enable;
uniform bool use_moisture_map = false;
uniform vec3 rim_tint : source_color = vec3(0.95, 0.88, 0.70);

varying vec3 world_pos;
varying vec3 sun_view_dir;
varying vec3 planet_up_v;
varying float vert_ao;

float tex_luma(vec2 uv) {
	vec3 c = texture(atlas_tex, uv).rgb;
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	sun_view_dir = normalize((VIEW_MATRIX * vec4(sun_world_dir, 0.0)).xyz);
	planet_up_v = normalize((VIEW_MATRIX * vec4(normalize(world_pos), 0.0)).xyz);
	vert_ao = mix(0.42, 1.0, COLOR.a);
}

void fragment() {
	vec4 tex_col = texture(atlas_tex, UV);
	float luma = dot(tex_col.rgb, vec3(0.299, 0.587, 0.114));
	vec3 base_col = mix(vec3(luma), tex_col.rgb, 0.82) * COLOR.rgb;

	// Subtle procedural micro-bump from atlas luminance gradients
	float du = 1.0 / 512.0;
	float dv = 1.0 / 512.0;
	float gx = tex_luma(UV + vec2(du, 0.0)) - tex_luma(UV - vec2(du, 0.0));
	float gy = tex_luma(UV + vec2(0.0, dv)) - tex_luma(UV - vec2(0.0, dv));
	NORMAL = normalize(NORMAL + vec3(-gx * 1.45, -gy * 1.45, 0.0));

	ALBEDO = base_col;
	float wet_f = 0.0;
	if (use_moisture_map) {
		vec3 wn = normalize(world_pos);
		vec2 m_uv = vec2(atan(wn.z, wn.x) / 6.2831853 + 0.5, asin(clamp(wn.y, -1.0, 1.0)) / 3.14159265 + 0.5);
		vec4 ms = texture(moisture_map, m_uv);
		float dry_t = smoothstep(0.46, 0.12, ms.r);
		float green_mask = smoothstep(0.02, 0.14, base_col.g - base_col.r * 0.88);
		vec3 dry_savanna = vec3(0.76, 0.65, 0.38);
		vec3 arid_dune = vec3(0.84, 0.73, 0.50);
		vec3 arid_target = mix(dry_savanna, arid_dune, smoothstep(0.28, 0.08, ms.r));
		ALBEDO = mix(ALBEDO, arid_target, dry_t * green_mask * 0.88);
		wet_f = clamp(ms.g, 0.0, 1.0);
		ALBEDO *= mix(1.0, 0.76, wet_f);
	}
	AO = mix(0.45, 1.0, COLOR.a);
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = mix(0.88, 0.38, wet_f);
	SPECULAR = mix(0.28, 0.55, wet_f);
	METALLIC = 0.0;

	// Spherical planetary aerial perspective fog (horizon limb + view distance)
	float p_sun_f = dot(normalize(world_pos), normalize(sun_world_dir));
	float day_f = smoothstep(-0.18, 0.22, p_sun_f);
	float twi_f = exp(-pow((p_sun_f - 0.02) / 0.22, 2.0));
	vec3 fog_col = mix(vec3(0.06, 0.10, 0.22), vec3(0.56, 0.78, 0.96), day_f);
	fog_col = mix(fog_col, vec3(0.95, 0.56, 0.34), twi_f * 0.75);
	float limb_graz = pow(1.0 - clamp(abs(dot(normalize(planet_up_v), normalize(VIEW))), 0.0, 1.0), 2.4);
	float view_dist_f = smoothstep(26.0, 96.0, length(VERTEX));
	float fog_amt = clamp((limb_graz * 0.52 + view_dist_f * 0.62) * fog_density * 1.45, 0.0, 0.58);
	ALBEDO = mix(ALBEDO, fog_col, fog_amt * 0.68);
	EMISSION += fog_col * fog_amt * (0.18 + 0.14 * day_f);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (LIGHT_IS_DIRECTIONAL) {
		float is_sun = smoothstep(0.88, 0.98, dot(LIGHT, normalize(sun_view_dir)));
		float planet_sun = dot(normalize(world_pos), normalize(sun_world_dir));
		float horizon_mask = smoothstep(-0.14, 0.08, planet_sun);
		float soft_att = smoothstep(0.04, 0.96, ATTENUATION);
		float lambert = max(ndl, 0.0);
		float wrap_ndl = smoothstep(-0.20, 0.72, ndl);
		float direct_n = mix(lambert, wrap_ndl, 0.42) * soft_att * horizon_mask;
		float twilight = exp(-pow((planet_sun - 0.02) / 0.20, 2.0));

		// Daytime Hemispheric Sky GI + 1-Bounce Terrain Radiosity
		float sky_fac = clamp(dot(NORMAL, normalize(planet_up_v)) * 0.55 + 0.45, 0.0, 1.0);
		vec3 sky_tint = mix(vec3(0.40, 0.58, 0.92), vec3(0.56, 0.44, 0.74), twilight);
		vec3 sky_gi = sky_tint * sky_fac * horizon_mask * vert_ao * 0.36;

		float bounce_fac = (1.0 - sky_fac * 0.55) * horizon_mask * vert_ao;
		float dry_b = 0.0;
		if (use_moisture_map) {
			vec3 wn_l = normalize(world_pos);
			vec2 m_uv_l = vec2(atan(wn_l.z, wn_l.x) / 6.2831853 + 0.5, asin(clamp(wn_l.y, -1.0, 1.0)) / 3.14159265 + 0.5);
			dry_b = smoothstep(0.46, 0.12, texture(moisture_map, m_uv_l).r);
		}
		vec3 biome_ground = mix(vec3(0.44, 0.66, 0.34), vec3(0.84, 0.66, 0.32), dry_b);
		vec3 bounce_tint = mix(biome_ground, vec3(0.92, 0.48, 0.22), twilight);
		vec3 bounce_gi = bounce_tint * bounce_fac * (0.20 + 0.14 * soft_att);

		vec3 sun_contrib = LIGHT_COLOR * (direct_n + vec3(1.0, 0.44, 0.16) * twilight * smoothstep(-0.15, 0.25, ndl) * soft_att * 0.28) + sky_gi + bounce_gi;

		float fill_band = smoothstep(-0.25, 0.70, ndl) * 0.65;
		vec3 fill_contrib = LIGHT_COLOR * fill_band;

		DIFFUSE_LIGHT += ALBEDO * mix(fill_contrib, sun_contrib, is_sun);

		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 0.999), 3.2);
		float sun_mask = smoothstep(-0.1, 0.5, ndl) * soft_att * horizon_mask * is_sun;
		SPECULAR_LIGHT += rim_tint * LIGHT_COLOR * fresnel * sun_mask * 0.16;
	} else {
		float p_lit = max(ndl * 0.78 + 0.22, 0.0) * ATTENUATION;
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * p_lit;
	}
}
