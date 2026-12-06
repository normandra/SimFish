shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float vignette_strength = 0.22;

void fragment() {
	vec3 col = max(texture(screen_tex, SCREEN_UV).rgb, vec3(0.0));

	// Subtle cinematic split-toning: cool sky-lit shadows, warm sunlit highlights
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 shadow_col = col * vec3(0.95, 0.98, 1.06);
	vec3 hi_col = col * vec3(1.03, 1.00, 0.95);
	col = mix(shadow_col, hi_col, smoothstep(0.16, 0.78, luma));

	// Soft S-curve preserving velvety shadow penumbra gradients
	col = clamp(mix(col, col * col * (3.0 - 2.0 * col), 0.08), 0.0, 1.0);

	// Soft framing vignette
	vec2 centered = SCREEN_UV - vec2(0.5);
	float vig = 1.0 - dot(centered, centered) * vignette_strength;
	col *= clamp(vig, 0.72, 1.0);

	COLOR = vec4(col, 1.0);
}
