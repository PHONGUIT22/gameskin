shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform vec2 target_resolution = vec2(1280.0, 720.0);
uniform float color_levels = 56.0;
uniform float dither_strength = 0.16;
uniform float scanline_strength = 0.02;
uniform float grain_strength = 0.020;
uniform float vignette_strength = 0.30;

float bayer4x4(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int idx = y * 4 + x;
	float m[16] = float[16](
		 0.0,  8.0,  2.0, 10.0,
		12.0,  4.0, 14.0,  6.0,
		 3.0, 11.0,  1.0,  9.0,
		15.0,  7.0, 13.0,  5.0
	);
	return (m[idx] / 16.0) - 0.5;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 pix_coord = floor(SCREEN_UV * target_resolution);
	vec2 snapped_uv = (pix_coord + 0.5) / target_resolution;
	vec3 col = texture(screen_texture, snapped_uv).rgb;

	// Subtle PS1 Bayer dithering + color quantization
	float d = bayer4x4(pix_coord) * (dither_strength / color_levels);
	col = floor((col + d) * color_levels + 0.5) / color_levels;

	// Subtle CRT scanline
	float scan = sin(pix_coord.y * 3.14159) * 0.5 + 0.5;
	col *= 1.0 - scanline_strength * (1.0 - scan);

	// Animated faint film grain
	float g = (hash12(pix_coord + fract(TIME * 17.3)) - 0.5) * grain_strength;
	col += g;

	// Dark oppressive PSX vignette
	vec2 centered = SCREEN_UV - vec2(0.5);
	float vig = 1.0 - dot(centered, centered) * vignette_strength * 2.2;
	col *= clamp(vig, 0.25, 1.0);

	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
