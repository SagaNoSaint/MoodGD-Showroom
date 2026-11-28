shader_type spatial;

uniform vec4 tint : source_color = vec4(0.46, 0.44, 0.41, 1.0);
uniform float set_scale = 1.0;
uniform float puddles = 1.0;

varying vec3 world;

float hash2(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash2(i), hash2(i + vec2(1.0, 0.0)), u.x),
		mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm2(vec2 p, int octaves) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < octaves; k++) {
		v += a * noise2(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v / max(1.0 - a * 2.0, 0.001) * 0.96875;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float safe_scale = max(set_scale, 0.05);
	vec2 p = world.xz / safe_scale;
	float far = smoothstep(0.01, 0.03, fwidth(p.x));
	float big = fbm2(p * 0.16 + vec2(31.0, 7.0), 3);
	float mid = fbm2(p * 1.1 + vec2(3.0, 17.0), 3);
	float grain = mix(noise2(p * 140.0 + vec2(1.0, 5.0)), 0.5, far);
	float stain = smoothstep(0.56, 0.78, fbm2(p * 0.33 + vec2(4.0, 2.0), 3));
	float tyre = smoothstep(0.62, 0.80, fbm2(vec2(p.x * 0.08, p.y * 1.4) + vec2(13.0, 0.0), 3)) * 0.6;
	vec2 cell = abs(fract(p / 6.0 - 0.5) - 0.5) * 6.0;
	float aa = max(fwidth(p.x), 0.0001) * 1.5;
	float joint = 1.0 - smoothstep(0.004, 0.004 + aa, min(cell.x, cell.y));
	float crackline = abs(fbm2(p * 0.9 + vec2(13.0, 29.0), 4) - 0.5);
	float crack = (1.0 - smoothstep(0.0, 0.006 + fwidth(p.x) * 0.5, crackline)) * smoothstep(0.5, 0.7, fbm2(p * 0.2 + vec2(17.0, 3.0), 2));
	float dust = smoothstep(0.35, 0.8, fbm2(p * 2.6 + vec2(21.0, 11.0), 2));
	vec3 albedo = tint.rgb * (0.66 + 0.5 * big + 0.18 * mid + 0.16 * (grain - 0.5));
	albedo = mix(albedo, albedo * vec3(1.08, 1.02, 0.94), dust * 0.5);
	albedo *= 1.0 - 0.7 * crack;
	albedo *= mix(1.0, 0.6, max(stain, tyre));
	albedo *= 1.0 - 0.6 * joint;
	float wet = smoothstep(0.57, 0.63, fbm2(p * 0.42 + vec2(11.0, 3.0), 3)) * clamp(puddles, 0.0, 1.0);
	albedo *= mix(1.0, 0.55, wet);
	ALBEDO = albedo;
	ROUGHNESS = mix(clamp(mix(0.62, 0.34, stain) - 0.14 * mid + 0.2 * dust + 0.3 * joint, 0.0, 1.0), 0.05, wet);
	SPECULAR = 0.45;
	float h = fbm2(p * 1.6 + vec2(5.0, 23.0), 3) * 0.6 + noise2(p * 38.0 + vec2(2.0, 9.0)) * 0.25 * (1.0 - far);
	vec2 dpx = dFdx(p);
	vec2 dpy = dFdy(p);
	float det = dpx.x * dpy.y - dpx.y * dpy.x;
	vec2 slope = abs(det) > 1e-12 ? vec2(dFdx(h) * dpy.y - dFdy(h) * dpx.y, dpx.x * dFdy(h) - dpy.x * dFdx(h)) / det : vec2(0.0);
	vec3 n = normalize(vec3(-slope.x * 0.018, 1.0, -slope.y * 0.018));
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(n, vec3(0.0, 1.0, 0.0), wet), 0.0)).xyz);
}
