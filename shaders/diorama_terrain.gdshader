shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec3 grass_light : source_color = vec3(0.10, 0.24, 0.07);
uniform vec3 grass_dark : source_color = vec3(0.06, 0.15, 0.04);
uniform vec3 dirt_center : source_color = vec3(0.17, 0.10, 0.05);
uniform vec3 dirt_path : source_color = vec3(0.13, 0.08, 0.04);
uniform float clearing_radius = 4.6;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n1 = value_noise(world_pos.xz * 0.22);
	float n2 = value_noise(world_pos.xz * 0.85 + vec2(7.3, 2.1));
	float patch_mix = smoothstep(0.30, 0.72, n1 * 0.7 + n2 * 0.3);

	vec3 grass_col = mix(grass_dark, grass_light, patch_mix);

	// Subtle dirt clearing around the central campfire
	float dist_center = length(world_pos.xz);
	float dirt_mask = 1.0 - smoothstep(clearing_radius - 1.6, clearing_radius + 0.8, dist_center + (n2 - 0.5) * 1.1);

	// Soft worn trails toward pantry (+X, -Z) and bedrolls (-X)
	float trail_pantry = 1.0 - smoothstep(0.6, 1.8, abs(world_pos.z + world_pos.x * 0.55) + max(0.0, -world_pos.x) * 2.0 + max(0.0, world_pos.x - 5.2));
	float trail_beds = 1.0 - smoothstep(0.7, 1.9, abs(world_pos.z + 0.6) + max(0.0, world_pos.x) * 2.0 + max(0.0, -world_pos.x - 6.0));
	float path_mask = clamp(max(trail_pantry, trail_beds) * 0.65, 0.0, 1.0);

	vec3 col = mix(grass_col, dirt_path, path_mask * 0.75);
	col = mix(col, dirt_center, dirt_mask * 0.88);

	// Gentle vignette darkening near the diorama rim
	float edge_dist = max(abs(world_pos.x), abs(world_pos.z));
	float rim_shade = smoothstep(12.2, 14.2, edge_dist);
	col = mix(col, col * 0.78, rim_shade);

	ALBEDO = col;
	ROUGHNESS = mix(0.94, 0.88, dirt_mask);
	METALLIC = 0.0;
}
