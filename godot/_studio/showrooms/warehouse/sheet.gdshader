shader_type spatial;

uniform vec4 tint : source_color = vec4(0.4, 0.42, 0.44, 1.0);
uniform vec3 along = vec3(1.0, 0.0, 0.0);
uniform float pitch = 0.2;
uniform float set_scale = 1.0;
uniform float metallic = 0.5;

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
	float safe_pitch = max(pitch, 0.01);
	vec3 p = world / safe_scale;
	float u = dot(p, along) / safe_pitch * 6.28318;
	float streak = fbm3(vec3(dot(p, along) * 3.0, p.y * 0.25, 0.0), 3);
	float dirt = (1.0 - smoothstep(0.0, 2.4, p.y)) * 0.35;
	ALBEDO = tint.rgb * (0.7 + 0.5 * streak) * (1.0 - dirt);
	METALLIC = metallic;
	ROUGHNESS = clamp(0.55 + 0.3 * streak, 0.0, 1.0);
	vec3 slope = along * sin(u) * 0.45;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(slope, 0.0)).xyz);
}
