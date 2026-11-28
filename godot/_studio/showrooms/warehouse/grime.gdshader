shader_type spatial;

uniform vec4 tint : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float metallic = 0.0;
uniform float roughness = 0.6;
uniform float wear = 0.3;
uniform float set_scale = 1.0;

varying vec3 world;

float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(
			mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), u.x),
			mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), u.x),
			u.y
		),
		mix(
			mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), u.x),
			mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0, 1.0, 1.0)), u.x),
			u.y
		),
		u.z
	);
}

float fbm3(vec3 p, int octaves) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < octaves; k++) {
		v += a * noise3(p);
		p = p * 2.03 + vec3(1.7, 9.2, 4.1);
		a *= 0.5;
	}
	return v / max(1.0 - a * 2.0, 0.001) * 0.96875;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float safe_scale = max(set_scale, 0.05);
	vec3 p = world / safe_scale;
	float n = fbm3(p * 3.0, 3);
	float fine = noise3(p * 60.0);
	float scuff = smoothstep(0.6, 0.85, fbm3(p * 9.0 + vec3(3.0), 3)) * wear;
	vec3 albedo = tint.rgb * (0.8 + 0.4 * n + 0.08 * (fine - 0.5));
	albedo = mix(albedo, vec3(0.16, 0.14, 0.12), scuff * 0.6);
	albedo *= 1.0 - (1.0 - smoothstep(0.0, 0.5, p.y)) * 0.25 * wear;
	ALBEDO = albedo;
	METALLIC = metallic * (1.0 - scuff * 0.5);
	ROUGHNESS = clamp(roughness + (n - 0.5) * 0.25 + scuff * 0.2, 0.05, 1.0);
}
