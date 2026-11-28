shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

#include "res://_studio/showrooms/holo/holo_common.gdshaderinc"
#include "res://_studio/showrooms/holo/holo_fx.gdshaderinc"

uniform float uDensity = 1.0;
uniform float uPixel = 2.0;
uniform float uFieldSize = 30.0;
uniform float uFog = 1.0;
uniform float uSharp = 60.0;
uniform float uFlash = 1.0;
uniform float uTwinkle = 1.0;
uniform float uDim = 1.0;
uniform float uGrating = 1.6;
uniform float uGain = 1.0;
uniform float uHalo = 1.0;
uniform float uGrid = 1.0;

varying vec3 v_col;
varying flat int v_shape;
varying flat int v_cells;
varying flat float v_pitch;
varying flat float v_seed;
varying flat float v_pad;
varying flat float v_halo;

const int SHAPE_SQUARE = 0;
const int SHAPE_PLUS = 1;
const int SHAPE_GRID = 2;

void vertex() {
	float seed = CUSTOM0.x;
	float shape_rand = CUSTOM0.y;
	float hue_seed = CUSTOM0.z;
	float phase = CUSTOM0.w;
	v_col = vec3(0.0);
	v_shape = SHAPE_SQUARE;
	v_cells = 1;
	v_pitch = 1.0;
	v_seed = seed;
	v_pad = 0.0;
	v_halo = 0.0;
	POINT_SIZE = 1.0;
	POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	if (seed <= uDensity) {
		vec3 cam = INV_VIEW_MATRIX[3].xyz;
		float field = max(uFieldSize, 1.0);
		vec3 rel = mod(VERTEX - cam + 0.5 * field, field) - 0.5 * field;
		vec3 world = cam + rel;
		vec3 facet = normalize(NORMAL + vec3(0.0, 0.0001, 0.0));
		vec3 tang = normalize(cross(facet, vec3(0.0, 1.0, 0.0)) + vec3(0.0001, 0.0, 0.0));
		float dist = max(length(rel), 0.001);
		vec3 V = -rel / dist;
		float far = 0.5 * field;
		float near_fog = far * mix(0.9, 0.1, clamp(uFog * 0.5, 0.0, 1.0));
		float fade = (1.0 - smoothstep(near_fog, far, dist)) * smoothstep(0.25, 0.9, dist);
		vec3 L1 = normalize(uKeyDir);
		vec3 L2 = normalize(V + 0.35 * INV_VIEW_MATRIX[1].xyz - 0.22 * INV_VIEW_MATRIX[0].xyz);
		vec3 H1 = normalize(L1 + V + vec3(0.0, 0.0001, 0.0));
		vec3 H2 = normalize(L2 + V + vec3(0.0, 0.0001, 0.0));
		float sharp = clamp(uSharp, 1.0, 1000.0);
		float f1 = pow(max(abs(dot(facet, H1)), 0.0), sharp);
		float f2 = pow(max(abs(dot(facet, H2)), 0.0), sharp * 1.4);
		float flash = max(f1, f2) * uFlash;

		float rate = 0.7 + 2.3 * hash11(seed * 313.0);
		float s = max(sin(uTime * rate + phase * TAU), 0.0);
		float s2 = s * s;
		float s4 = s2 * s2;
		float s12 = s4 * s4 * s4;
		float twinkle = s12 * s12 * uTwinkle;
		vec2 sheen = sheen_at(rel);
		vec2 ripple = ripple_at(world);
		float catch_rate = 0.3 + 0.7 * hash11(seed * 91.0);
		float fx = clamp(sheen.x + ripple.x, 0.0, 1.0) * catch_rate;
		float lit = clamp(flash + twinkle + fx, 0.0, 1.0);

		float grating = dot(tang, L1) + dot(tang, V);
		float hue = hue_seed * uHueSpread + uGrating * grating * 0.25 * uHueSpread + 0.03 * sin(uTime * 0.4 + phase * TAU);
		hue = fx_hue(hue, sheen, ripple);
		vec3 col = holo_color(hue);
		float base = (0.015 + 0.12 * hash11(seed * 57.0)) * uDim;
		float energy;

		if (shape_rand > 0.975) {
			v_shape = SHAPE_SQUARE;
			v_cells = lit > 0.3 ? 6 : 4;
			energy = base * 3.0 + lit * 3.5;
			col = mix(col, vec3(1.0, 0.95, 0.75), 0.35);
		} else if (shape_rand > 0.80 && shape_rand < 0.80 + 0.006 * uGrid) {
			v_shape = SHAPE_GRID;
			v_cells = 9 + 2 * int(floor(hash11(seed * 71.0) * 3.0));
			v_pitch = 1.0;
			energy = 0.2 + base * 1.5 + lit * 0.25;
			col = mix(col, vec3(0.75, 0.85, 0.9), 0.4);
		} else if (shape_rand > 0.76) {
			v_shape = SHAPE_PLUS;
			v_cells = lit > 0.35 ? 5 : 3;
			energy = base + lit * 1.2;
		} else if (shape_rand > 0.52) {
			v_shape = SHAPE_SQUARE;
			v_cells = lit > 0.35 ? 5 : 3;
			energy = base + lit * 1.3;
		} else {
			v_shape = SHAPE_SQUARE;
			v_cells = lit > 0.35 ? 4 : (base > 0.05 ? 2 : 1);
			energy = base + lit * 1.15;
		}
		energy *= fade * uGain;
		float whiten = clamp(lit * 0.12, 0.0, 0.15);
		v_col = mix(col, vec3(1.0, 0.97, 0.88), whiten) * energy;

		float near_scale = clamp(7.0 / dist, 0.55, 2.6);
		if (v_shape != SHAPE_GRID) {
			v_cells = max(int(floor(float(v_cells) * near_scale + 0.5)), 1);
		} else {
			v_cells = max(int(floor(float(v_cells) * clamp(near_scale, 0.7, 1.6) * 0.5)) * 2 + 1, 5);
		}
		float px = max(floor(uPixel + 0.5), 1.0);
		float pitch = px;
		if (v_shape == SHAPE_GRID) {
			pitch = floor(px * 1.5 + 0.5) + 1.0;
		}
		v_pitch = pitch;
		if (v_shape == SHAPE_SQUARE && lit > 0.4 && uHalo > 0.0) {
			v_pad = floor(float(v_cells) * px * 0.9 + 0.5);
			v_halo = smoothstep(0.4, 0.9, lit);
		}
		float size = float(v_cells) * pitch + 2.0 * v_pad;
		vec4 clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
		if (clip.w > 0.05) {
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
	float size = n * v_pitch + 2.0 * v_pad;
	vec2 full = floor(POINT_COORD * size);
	vec2 pix = full - v_pad;
	float core = n * v_pitch;
	float m = 0.0;
	if (v_pad > 0.0 && (pix.x < 0.0 || pix.y < 0.0 || pix.x >= core || pix.y >= core)) {
		vec2 d = max(max(-pix - 0.5, pix + 0.5 - core), 0.0);
		float g = max(1.0 - length(d) / v_pad, 0.0);
		m = g * g * 0.24 * v_halo * uHalo;
	} else {
		vec2 cell = floor(pix / v_pitch);
		vec2 c = abs(cell - 0.5 * (n - 1.0));
		float edge = 0.5 * (n - 1.0);
		if (v_shape == SHAPE_SQUARE) {
			m = 1.0;
			if (n >= 3.0 && c.x >= edge && c.y >= edge) {
				m = 0.35;
			}
		} else if (v_shape == SHAPE_PLUS) {
			if (c.x < 0.6 || c.y < 0.6) {
				m = (c.x + c.y) < 0.6 ? 1.0 : 0.6;
			}
		} else {
			vec2 sub = pix - cell * v_pitch;
			bool gap = sub.x >= v_pitch - 1.0 || sub.y >= v_pitch - 1.0;
			vec2 a = c / max(edge, 1.0);
			bool inside = (a.x <= 1.0 && a.y <= 0.45) || (a.x <= 0.45 && a.y <= 1.0) || (a.x + a.y <= 1.05);
			float hole = hash11(v_seed * 977.0 + cell.x * 13.0 + cell.y * 41.0);
			if (inside && !gap && hole > 0.12) {
				m = 1.0 - 0.45 * max(a.x, a.y);
			}
		}
	}
	if (m <= 0.0) {
		discard;
	}
	ALBEDO = v_col * m;
}
