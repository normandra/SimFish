shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D atlas_tex : source_color, filter_linear_mipmap;

varying vec3 world_pos;
varying vec3 world_nrm;

float tex_luma(vec2 uv) {
	vec3 c = texture(atlas_tex, uv).rgb;
	return dot(c, vec3(0.299, 0.587, 0.114));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 tex_col = texture(atlas_tex, UV);
	float luma = dot(tex_col.rgb, vec3(0.299, 0.587, 0.114));

	// Tame neon saturation cleanly while keeping warm earthy painted voxel look
	vec3 base_col = mix(vec3(luma), tex_col.rgb, 0.80) * COLOR.rgb;

	// Voxel edge bevel darkening & normal bevel tilt along block seams
	vec3 fpos = fract(world_pos);
	vec2 edge2 = abs(world_nrm.y) > 0.5
		? min(fpos.xz, 1.0 - fpos.xz)
		: min(vec2(abs(world_nrm.x) > 0.5 ? fpos.z : fpos.x, fract(world_pos.y * 2.0)), 1.0 - vec2(abs(world_nrm.x) > 0.5 ? fpos.z : fpos.x, fract(world_pos.y * 2.0)));
	float edge_dist = min(edge2.x, edge2.y);
	float bevel_mask = smoothstep(0.0, 0.075, edge_dist);
	base_col *= mix(0.86, 1.0, bevel_mask);

	// Procedural micro-bump from atlas tile luminance gradients
	float du = 1.0 / 512.0;
	float dv = 1.0 / 384.0;
	float gx = tex_luma(UV + vec2(du, 0.0)) - tex_luma(UV - vec2(du, 0.0));
	float gy = tex_luma(UV + vec2(0.0, dv)) - tex_luma(UV - vec2(0.0, dv));
	NORMAL = normalize(NORMAL + vec3(-gx * 1.35, -gy * 1.35, 0.0));

	// Feed baked 4-neighbor Voxel AO directly into PBR AO channel (no flat EMISSION washout)
	ALBEDO = base_col;
	AO = mix(0.45, 1.0, COLOR.a);
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = 0.88;
	SPECULAR = 0.35;
	METALLIC = 0.0;
}
