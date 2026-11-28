shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

#include "res://_studio/showrooms/holo/holo_common.gdshaderinc"
#include "res://_studio/showrooms/holo/holo_fx.gdshaderinc"

uniform float uRibbons = 1.0;
uniform float uTwistPhase = 0.0;
uniform float uPixel = 2.0;
uniform float uFieldSize = 30.0;
uniform float uFog = 1.0;
uniform float uFlash = 1.0;
uniform float uGain = 1.0;
uniform float uHalo = 1.0;
uniform float uGrating = 1.6;

const float HALF_WIDTH = 0.42;

varying vec3 v_col;
varying flat int v_cells;
varying flat float v_pad;
varying flat float v_halo;

vec3 hash31(float p) {
	return vec3(hash11(p * 1.17 + 3.1), hash11(p * 2.31 + 7.7), hash11(p * 3.73 + 1.3));
}

void vertex() {
	float u = CUSTOM0.x;
	float v = CUSTOM0.y;
	float rs = CUSTOM0.z;
	float ps = CUSTOM0.w;
	v_col = vec3(0.0);
	v_cells = 1;
	v_pad = 0.0;
	v_halo = 0.0;
	POINT_SIZE = 1.0;
	POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	if (uRibbons > 0.001 && hash11(rs * 19.0) <= clamp(uRibbons, 0.0, 1.0) + 0.001) {
		vec3 T = normalize(NORMAL + vec3(0.0, 0.0001, 0.0));
		vec3 N0 = normalize(TANGENT.xyz + vec3(0.0001, 0.0, 0.0));
		vec3 B0 = cross(T, N0);
		float turns = 0.8 + 1.6 * hash11(rs * 37.0);
		float spin = 0.6 + 0.8 * hash11(rs * 53.0);
		float theta = u * turns * TAU + uTwistPhase * spin + rs * TAU;
		vec3 side = cos(theta) * N0 + sin(theta) * B0;
		vec3 surf = cross(T, side);
		vec3 pos = VERTEX + side * v * HALF_WIDTH;

		vec3 cam = INV_VIEW_MATRIX[3].xyz;
		float field = max(uFieldSize, 1.0);
		vec3 rel = mod(pos - cam + 0.5 * field, field) - 0.5 * field;
		vec3 world = cam + rel;
		float dist = max(length(rel), 0.001);
		vec3 V = -rel / dist;
		float far = 0.5 * field;
		float near_fog = far * mix(0.9, 0.1, clamp(uFog * 0.5, 0.0, 1.0));
		float fade = (1.0 - smoothstep(near_fog, far, dist)) * smoothstep(0.25, 0.9, dist);

		vec3 facet = normalize(surf + 0.22 * (hash31(ps * 97.0) - 0.5) + vec3(0.0, 0.0001, 0.0));
		vec3 L1 = normalize(uKeyDir);
		vec3 L2 = normalize(V + 0.35 * INV_VIEW_MATRIX[1].xyz - 0.22 * INV_VIEW_MATRIX[0].xyz);
		vec3 H1 = normalize(L1 + V + vec3(0.0, 0.0001, 0.0));
		vec3 H2 = normalize(L2 + V + vec3(0.0, 0.0001, 0.0));
		float band1 = pow(max(abs(dot(surf, H1)), 0.0), 18.0);
		float band2 = pow(max(abs(dot(surf, H2)), 0.0), 26.0);
		float glint1 = pow(max(abs(dot(facet, H1)), 0.0), 90.0);
		float glint2 = pow(max(abs(dot(facet, H2)), 0.0), 120.0);
		float sheet = max(band1, band2) * uFlash;
		float flash = max(glint1, glint2) * 0.8 * uFlash;
		float face_on = clamp(abs(dot(surf, V)), 0.12, 1.0);
		float length_on = clamp(1.0 - abs(dot(T, V)), 0.12, 1.0);
		float crowd = face_on * length_on;

		vec2 sheen = sheen_at(rel);
		vec2 ripple = ripple_at(world);
		float catch_rate = 0.4 + 0.6 * hash11(ps * 61.0);
		float fx = clamp(sheen.x + ripple.x, 0.0, 1.0) * catch_rate;
		float lit = clamp(flash + fx, 0.0, 1.0);

		float grating = dot(T, L1) + dot(T, V);
		float hue = rs * 3.7 + u * 0.55 * uHueSpread + uGrating * grating * 0.3 * uHueSpread;
		hue = fx_hue(hue, sheen, ripple);
		vec3 col = holo_color(hue);
		float edge = smoothstep(0.82, 0.98, abs(v));
		float base = (0.03 + 0.07 * hash11(ps * 13.0)) * (1.0 + 1.6 * edge) * (0.5 + 2.0 * sheet) * crowd;
		float energy = (base + lit * 1.25 * mix(crowd, 1.0, 0.35)) * fade * uGain * clamp(uRibbons * 2.0, 0.0, 1.0);
		v_col = mix(col, vec3(1.0, 0.97, 0.88), clamp(lit * 0.12, 0.0, 0.15)) * energy;

		v_cells = lit > 0.55 ? 4 : (lit > 0.25 ? 3 : (base > 0.08 ? 2 : 1));
		float near_scale = clamp(7.0 / dist, 0.55, 2.4);
		v_cells = max(int(floor(float(v_cells) * near_scale + 0.5)), 1);
		float px = max(floor(uPixel + 0.5), 1.0);
		if (lit > 0.5 && uHalo > 0.0) {
			v_pad = floor(float(v_cells) * px * 0.9 + 0.5);
			v_halo = smoothstep(0.5, 0.95, lit);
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
		m = g * g * 0.24 * v_halo * uHalo;
	} else {
		vec2 cell = floor(pix / px);
		vec2 c = abs(cell - 0.5 * (n - 1.0));
		float edge = 0.5 * (n - 1.0);
		m = 1.0;
		if (n >= 3.0 && c.x >= edge && c.y >= edge) {
			m = 0.35;
		}
	}
	if (m <= 0.0) {
		discard;
	}
	ALBEDO = v_col * m;
}
