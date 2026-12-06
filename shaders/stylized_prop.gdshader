shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

global uniform vec3 sun_world_dir;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_texture = false;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform vec3 rim_tint : source_color = vec3(1.0, 0.90, 0.72);

varying vec3 world_pos;
varying vec3 sun_view_dir;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	sun_view_dir = normalize((VIEW_MATRIX * vec4(sun_world_dir, 0.0)).xyz);
}

void fragment() {
	vec4 tex_col = use_texture ? texture(albedo_tex, UV) : vec4(1.0);
	ALBEDO = albedo_color.rgb * tex_col.rgb;
	EMISSION = emission_color * emission_energy;
	ROUGHNESS = 0.82;
	SPECULAR = 0.30;
	METALLIC = 0.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (LIGHT_IS_DIRECTIONAL) {
		float is_sun = smoothstep(0.88, 0.98, dot(LIGHT, normalize(sun_view_dir)));
		float planet_sun = dot(normalize(world_pos), normalize(sun_world_dir));
		float horizon_mask = smoothstep(-0.14, 0.08, planet_sun);
		float band = smoothstep(-0.08, 0.24, ndl) * ATTENUATION * horizon_mask;
		float twilight = exp(-pow((planet_sun - 0.02) / 0.20, 2.0)) * smoothstep(-0.15, 0.25, ndl) * ATTENUATION;
		vec3 sun_contrib = LIGHT_COLOR * (band + vec3(1.0, 0.44, 0.16) * twilight * 0.32);

		float fill_band = smoothstep(-0.25, 0.70, ndl) * 0.65;
		vec3 fill_contrib = LIGHT_COLOR * fill_band;

		DIFFUSE_LIGHT += ALBEDO * mix(fill_contrib, sun_contrib, is_sun);

		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		float sun_mask = smoothstep(-0.15, 0.45, ndl) * ATTENUATION * horizon_mask * is_sun;
		SPECULAR_LIGHT += rim_tint * LIGHT_COLOR * fresnel * sun_mask * 0.24;
	} else {
		float p_lit = max(ndl, 0.0) * ATTENUATION;
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * p_lit;
	}
}
