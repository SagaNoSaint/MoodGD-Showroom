shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D palette_lab : filter_nearest, repeat_disable;
uniform sampler2D palette_rgb : filter_nearest, repeat_disable;
uniform int palette_size = 0;
uniform int color_mode = 0;
uniform bool dither = false;
uniform int block = 1;
uniform bool crt = false;
uniform bool keep_alpha = false;

const int BAYER[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);

float bayer4(ivec2 p) {
	ivec2 q = ivec2(p.x & 3, p.y & 3);
	return (float(BAYER[q.y * 4 + q.x]) + 0.5) / 16.0;
}

vec3 srgb_to_linear(vec3 c) {
	vec3 lo = c / 12.92;
	vec3 hi = pow(max((c + 0.055) / 1.055, vec3(0.0)), vec3(2.4));
	return mix(hi, lo, step(c, vec3(0.04045)));
}

vec3 linear_to_oklab(vec3 c) {
	float l = 0.4122214708 * c.r + 0.5363325363 * c.g + 0.0514459929 * c.b;
	float m = 0.2119034982 * c.r + 0.6806995451 * c.g + 0.1073969566 * c.b;
	float s = 0.0883024619 * c.r + 0.2817188376 * c.g + 0.6299787005 * c.b;
	vec3 lms = vec3(l, m, s);
	lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
	return vec3(
		0.2104542553 * lms.x + 0.7936177850 * lms.y - 0.0040720468 * lms.z,
		1.9779984951 * lms.x - 2.4285922050 * lms.y + 0.4505937099 * lms.z,
		0.0259040371 * lms.x + 0.7827717662 * lms.y - 0.8086757660 * lms.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	bool outside = false;
	if (crt) {
		vec2 cc = uv * 2.0 - 1.0;
		cc *= 1.0 + 0.035 * dot(cc, cc);
		uv = cc * 0.5 + 0.5;
		outside = any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)));
	}
	vec4 sampled = textureLod(screen_tex, clamp(uv, vec2(0.0), vec2(1.0)), 0.0);
	vec3 c = sampled.rgb;
	ivec2 cell = ivec2(FRAGCOORD.xy) / max(block, 1);
	float b = dither ? bayer4(cell) : 0.5;
	if (color_mode == 2) {
		c = round(floor(clamp(c, 0.0, 1.0) * 31.0 + b) * (255.0 / 31.0)) / 255.0;
	} else if (color_mode == 1 && palette_size > 0) {
		vec3 q = clamp(c + (dither ? (b - 0.5) * 0.14 : 0.0), 0.0, 1.0);
		vec3 lab = linear_to_oklab(srgb_to_linear(q));
		int best = 0;
		float best_d = 1e9;
		for (int i = 0; i < palette_size; i++) {
			vec3 d = texelFetch(palette_lab, ivec2(i, 0), 0).rgb - lab;
			float dd = dot(d, d);
			if (dd < best_d) {
				best_d = dd;
				best = i;
			}
		}
		c = texelFetch(palette_rgb, ivec2(best, 0), 0).rgb;
	}
	if (crt) {
		float row = mod(FRAGCOORD.y, 3.0);
		float scan = row < 1.0 ? 0.68 : 1.0;
		int col = int(mod(FRAGCOORD.x, 3.0));
		vec3 mask = col == 0 ? vec3(1.08, 0.9, 0.9) : (col == 1 ? vec3(0.9, 1.08, 0.9) : vec3(0.9, 0.9, 1.08));
		vec2 v = SCREEN_UV - 0.5;
		float vig = clamp(1.0 - dot(v, v) * 0.9, 0.0, 1.0);
		c *= scan * mask * vig;
		if (outside) {
			c = vec3(0.0);
		}
	}
	if (keep_alpha && sampled.a < 0.01) {
		discard;
	}
	COLOR = vec4(c, 1.0);
}
