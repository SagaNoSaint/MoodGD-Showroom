shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

#include "res://_studio/showrooms/holo/holo_common.gdshaderinc"

uniform float uComets = 1.0;
uniform float uCometTime = 0.0;
uniform float uPixel = 2.0;
uniform float uFieldSize = 30.0;
uniform float uFog = 1.0;
uniform float uGain = 1.0;
uniform float uHalo = 1.0;

const float FLIGHT = 3.0;
const float TRAIL_LENGTH = 4.2;

varying vec3 v_col;
varying flat int v_cells;
varying flat int v_plus;
varying flat float v_pad;
varying flat float v_halo;

vec3 hash31(float p) {
	return vec3(hash11(p * 1.17 + 3.1), hash11(p * 2.31 + 7.7), hash11(p * 3.73 + 1.3));
}

void vertex() {
	float seed = CUSTOM0.x;
	float k = CUSTOM0.y;
	v_col = vec3(0.0);
	v_cells = 1;
	v_plus = 0;
	v_pad = 0.0;
	v_halo = 0.0;
	POINT_SIZE = 1.0;
	POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	float period = 4.0 + 6.0 * hash11(seed * 211.0);
	float t = uCometTime + seed * period * 7.0;
	float cycle = floor(t / period);
	float local = t - cycle * period;
	if (seed < clamp(uComets, 0.0, 1.0) && local < FLIGHT) {
		float field = max(uFieldSize, 1.0);
		float cs = seed * 131.0 + cycle * 17.31;
		vec3 start = hash31(cs) * field;
		vec3 dir = normalize(hash31(cs + 5.5) - 0.5 + vec3(0.0001, 0.0, 0.0));
		float speed = 7.0 + 7.0 * hash11(cs * 3.0);
		float travelled = local * speed;
		float back = k * TRAIL_LENGTH * (0.7 + 0.6 * hash11(cs * 7.0));
		if (back <= travelled) {
			vec3 pos = start + dir * (travelled - back);
			vec3 cam = INV_VIEW_MATRIX[3].xyz;
			vec3 rel = mod(pos - cam + 0.5 * field, field) - 0.5 * field;
			vec3 world = cam + rel;
			float dist = max(length(rel), 0.001);
			float far = 0.5 * field;
			float near_fog = far * mix(0.9, 0.1, clamp(uFog * 0.5, 0.0, 1.0));
			float fade = (1.0 - smoothstep(near_fog, far, dist)) * smoothstep(0.4, 1.2, dist);
			float env = smoothstep(0.0, 0.25, local) * (1.0 - smoothstep(FLIGHT - 0.6, FLIGHT, local));
			float tail = 1.0 - k;
			float energy;
			vec3 col = holo_color(seed * 5.3 + k * 0.85 * uHueSpread + 0.2 * local);
			if (k < 0.001) {
				v_cells = 4;
				energy = 3.2;
				col = mix(col, vec3(1.0, 0.96, 0.84), 0.55);
				v_halo = 1.0;
			} else {
				float sparkle = hash11(seed * 71.0 + k * 977.0 + floor(local * 14.0));
				v_cells = tail > 0.7 ? 3 : (tail > 0.35 ? 2 : 1);
				v_plus = (sparkle > 0.82 && v_cells >= 2) ? 1 : 0;
				energy = (0.25 + 1.6 * tail * tail) * (0.55 + 0.9 * sparkle);
			}
			energy *= env * fade * uGain;
			v_col = col * energy;
			float near_scale = clamp(7.0 / dist, 0.6, 2.4);
			v_cells = max(int(floor(float(v_cells) * near_scale + 0.5)), 1);
			if (v_plus == 1) {
				v_cells = max(v_cells, 3);
			}
			float px = max(floor(uPixel + 0.5), 1.0);
			if (v_halo > 0.0 && uHalo > 0.0) {
				v_pad = floor(float(v_cells) * px * 1.1 + 0.5);
			}
			float size = float(v_cells) * px + 2.0 * v_pad;
			vec4 clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
			if (clip.w > 0.05 && energy > 0.0005) {
				vec2 ndc = clip.xy / clip.w;
				vec2 pix = (ndc * 0.5 + 0.5) * VIEWPORT_SIZE;
				vec2 left = floor((pix - 0.5 * size) / px + 0.5) * px;
				vec2 snapped = left + 0.5 * size;
				clip.xy = ((snapped / VIEWPORT_SIZE) * 2.0 - 1.0) * clip.w;
				POSITION = clip;
				POINT_SIZE = size;
			}
		}
	}
}

void fragment() {
	float n = float(v_cells);
	float px = max(floor(uPixel + 0.5), 1.0);
	float core = n * px;
	float size = core + 2.0 * v_pad;
	vec2 pix = floor(POINT_COORD * size) - v_pad;
	float m = 0.0;
	if (v_pad > 0.0 && (pix.x < 0.0 || pix.y < 0.0 || pix.x >= core || pix.y >= core)) {
		vec2 d = max(max(-pix - 0.5, pix + 0.5 - core), 0.0);
		float g = max(1.0 - length(d) / v_pad, 0.0);
		m = g * g * 0.3 * v_halo * uHalo;
	} else {
		vec2 cell = floor(pix / px);
		vec2 c = abs(cell - 0.5 * (n - 1.0));
		float edge = 0.5 * (n - 1.0);
		if (v_plus == 1) {
			if (c.x < 0.6 || c.y < 0.6) {
				m = (c.x + c.y) < 0.6 ? 1.0 : 0.6;
			}
		} else {
			m = 1.0;
			if (n >= 3.0 && c.x >= edge && c.y >= edge) {
				m = 0.35;
			}
		}
	}
	if (m <= 0.0) {
		discard;
	}
	ALBEDO = v_col * m;
}
