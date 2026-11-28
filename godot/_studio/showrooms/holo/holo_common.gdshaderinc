uniform float uTime = 0.0;
uniform vec3 uKeyDir = vec3(0.45, 0.8, 0.35);
uniform float uHue = 0.0;
uniform float uHueSpread = 1.0;
uniform float uSaturation = 1.0;

const vec3 PAL[9] = vec3[](
	vec3(0.22, 1.00, 0.32),
	vec3(0.55, 1.00, 0.22),
	vec3(1.00, 0.86, 0.24),
	vec3(1.00, 0.56, 0.14),
	vec3(1.00, 0.20, 0.16),
	vec3(1.00, 0.32, 0.30),
	vec3(0.30, 0.92, 1.00),
	vec3(0.18, 1.00, 0.66),
	vec3(0.22, 1.00, 0.32)
);
const float PAL_AT[9] = float[](0.0, 0.36, 0.48, 0.58, 0.66, 0.70, 0.78, 0.90, 1.0);

vec3 holo_palette(float h) {
	float x = fract(h);
	vec3 c = PAL[0];
	for (int i = 0; i < 8; i++) {
		if (x >= PAL_AT[i] && x <= PAL_AT[i + 1]) {
			float span = max(PAL_AT[i + 1] - PAL_AT[i], 0.0001);
			c = mix(PAL[i], PAL[i + 1], (x - PAL_AT[i]) / span);
		}
	}
	return c;
}

vec3 hue_rotate(vec3 c) {
	float a = uHue * TAU;
	vec3 k = vec3(0.57735);
	float ca = cos(a);
	return max(c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca), vec3(0.0));
}

vec3 holo_color(float h) {
	vec3 c = hue_rotate(holo_palette(h));
	float luma = dot(c, vec3(0.299, 0.587, 0.114));
	return max(mix(vec3(luma), c, uSaturation), vec3(0.0));
}

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}
