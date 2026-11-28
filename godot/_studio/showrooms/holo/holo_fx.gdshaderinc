uniform float uSheen = 1.0;
uniform float uSheenPos = 0.0;
uniform vec3 uSheenDir = vec3(0.8, 0.25, 0.55);
uniform float uRipple = 1.0;
uniform float uWaveSpeed = 4.0;
uniform vec4 uRipples[4];

const float SHEEN_BAND = 1.6;
const float WAVE_MAX_RADIUS = 34.0;

vec2 sheen_at(vec3 rel) {
	vec3 n = normalize(uSheenDir + vec3(0.0001, 0.0, 0.0));
	float d = (dot(rel, n) - uSheenPos) / SHEEN_BAND;
	float w = exp(-d * d) * uSheen;
	return vec2(w, 0.5 + d * 0.3);
}

vec2 ripple_at(vec3 world) {
	float best = 0.0;
	float hue = 0.0;
	for (int i = 0; i < 4; i++) {
		float r = (uTime - uRipples[i].w) * uWaveSpeed;
		if (r > 0.0 && r < WAVE_MAX_RADIUS) {
			float d = (length(world - uRipples[i].xyz) - r) / SHEEN_BAND;
			float f = r / WAVE_MAX_RADIUS;
			float w = exp(-d * d) * smoothstep(0.0, 0.08, f) * (1.0 - smoothstep(0.7, 1.0, f));
			if (w > best) {
				best = w;
				hue = 0.5 + d * 0.3;
			}
		}
	}
	return vec2(best * uRipple, hue);
}

float fx_hue(float hue, vec2 sheen, vec2 ripple) {
	float h = mix(hue, sheen.y, clamp(sheen.x * 1.6, 0.0, 1.0));
	return mix(h, ripple.y, clamp(ripple.x * 1.6, 0.0, 1.0));
}
