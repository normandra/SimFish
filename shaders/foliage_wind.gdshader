shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform bool use_texture = false;
uniform float sway_strength = 0.045;
uniform float sway_speed = 1.65;
uniform float min_sway_height = 0.25;

uniform sampler2D gi_bounce_tex : filter_linear;
uniform sampler2D gi_local_tex : filter_linear;
uniform vec3 gi_sky_color : source_color = vec3(0.45, 0.62, 0.92);
uniform vec3 gi_ground_color : source_color = vec3(0.24, 0.30, 0.22);
uniform float gi_sky_energy = 0.52;
uniform float gi_bounce_energy = 0.58;
uniform float gi_fire_energy = 0.45;
uniform float gi_lantern_energy = 0.0;

void sample_voxel_gi(vec3 wpos, vec3 wnrm, out vec4 out_bs, out vec4 out_lc) {
	vec3 p = wpos + wnrm * 0.42;
	float u_cell = clamp((p.x + 14.0) / 28.0, 0.5 / 28.0, 27.5 / 28.0);
	float v_cell = clamp((p.z + 14.0) / 28.0, 0.5 / 28.0, 27.5 / 28.0);
	float sf = clamp((p.y + 3.0) * 2.0 - 0.5, 0.0, 13.0);
	float s0 = floor(sf);
	float s1 = min(s0 + 1.0, 13.0);
	float f = fract(sf);
	vec2 uv0 = vec2((s0 + u_cell) / 14.0, v_cell);
	vec2 uv1 = vec2((s1 + u_cell) / 14.0, v_cell);
	out_bs = mix(texture(gi_bounce_tex, uv0), texture(gi_bounce_tex, uv1), f);
	out_lc = mix(texture(gi_local_tex, uv0), texture(gi_local_tex, uv1), f);
}

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float height_factor = clamp((VERTEX.y - min_sway_height) * 1.4, 0.0, 1.0);
	float phase = TIME * sway_speed + world_origin.x * 0.73 + world_origin.z * 0.51;
	VERTEX.x += sin(phase) * sway_strength * height_factor;
	VERTEX.z += cos(phase * 0.83) * sway_strength * 0.7 * height_factor;
}

void fragment() {
	vec4 tex_col = use_texture ? texture(albedo_tex, UV) : vec4(1.0);
	vec3 base_albedo = albedo_color.rgb * tex_col.rgb;

	vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wnrm = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec4 bs;
	vec4 lc;
	sample_voxel_gi(wpos, wnrm, bs, lc);

	float hemi = wnrm.y * 0.5 + 0.5;
	vec3 sky_ind = mix(gi_ground_color, gi_sky_color, hemi) * bs.a * gi_sky_energy;
	vec3 bounce_ind = bs.rgb * gi_bounce_energy * (1.0 - wnrm.y * 0.25);
	vec3 fire_ind = vec3(1.0, 0.48, 0.16) * lc.r * gi_fire_energy + vec3(1.0, 0.72, 0.34) * lc.g * gi_lantern_energy;

	ALBEDO = base_albedo;
	EMISSION = base_albedo * (sky_ind + bounce_ind + fire_ind);
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
}
