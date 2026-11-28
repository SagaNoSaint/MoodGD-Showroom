shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float blur_lod = 3.0;
uniform float darken = 0.52;
uniform vec4 milk : source_color = vec4(0.86, 0.89, 0.95, 0.09);
uniform float sheen = 0.02;
uniform float saturation = 1.12;
uniform vec2 panel_size = vec2(200.0, 400.0);
uniform float radius = 16.0;
uniform float rim_width = 2.0;
uniform float rim_strength = 0.85;
uniform float dispersion_px = 9.0;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

vec3 spectrum(float h) {
	return clamp(0.5 + 0.5 * cos(6.2831853 * (h + vec3(0.0, 0.33, 0.67))), 0.0, 1.0);
}

void fragment() {
	vec2 step_uv = SCREEN_PIXEL_SIZE * exp2(blur_lod) * 1.25 * (4.0 / 3.0);
	vec3 acc = vec3(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 uv = clamp(SCREEN_UV + vec2(float(x), float(y)) * step_uv, vec2(0.0), vec2(1.0));
			acc += textureLod(screen_tex, uv, blur_lod).rgb;
		}
	}
	vec3 blurred = acc / 9.0;
	float luma = dot(blurred, vec3(0.299, 0.587, 0.114));
	blurred = max(mix(vec3(luma), blurred, saturation), vec3(0.0));
	vec3 col = blurred * darken + milk.rgb * milk.a;
	vec2 sz = max(panel_size, vec2(2.0));
	float t = clamp(local_pos.y / sz.y, 0.0, 1.0);
	col += vec3(sheen) * (1.0 - smoothstep(0.0, 0.4, t));

	vec2 p = local_pos - sz * 0.5;
	float r = min(radius, min(sz.x, sz.y) * 0.5);
	vec2 q = abs(p) - (sz * 0.5 - vec2(r));
	float sdf = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
	vec2 side = step(vec2(0.0), p) * 2.0 - 1.0;
	vec2 n = vec2(0.0, side.y);
	if (q.x > 0.0 && q.y > 0.0) {
		n = normalize(max(q, vec2(1e-4))) * side;
	} else if (q.x > q.y) {
		n = vec2(side.x, 0.0);
	}
	float inside = max(-sdf, 0.0);
	float rim = 1.0 - smoothstep(0.0, rim_width, inside);
	float glow = (1.0 - smoothstep(0.0, rim_width * 5.0, inside)) * 0.35;
	float edge = clamp(rim + glow, 0.0, 1.0);
	if (edge > 0.001) {
		vec2 d = n * dispersion_px * SCREEN_PIXEL_SIZE;
		vec2 base_uv = clamp(SCREEN_UV, vec2(0.0), vec2(1.0));
		float pr = textureLod(screen_tex, clamp(base_uv + d * 1.0, vec2(0.0), vec2(1.0)), 1.0).r;
		float pg = textureLod(screen_tex, clamp(base_uv + d * 0.45, vec2(0.0), vec2(1.0)), 1.0).g;
		float pb = textureLod(screen_tex, clamp(base_uv - d * 0.2, vec2(0.0), vec2(1.0)), 1.0).b;
		vec3 prism = vec3(pr, pg, pb);
		float pl = dot(prism, vec3(0.299, 0.587, 0.114));
		prism = max(mix(vec3(pl), prism, 1.9), vec3(0.0)) * 1.7 + vec3(0.05);
		float ang = atan(n.y, n.x + 1e-6) / 6.2831853;
		vec3 spec = spectrum(ang + dot(SCREEN_UV, vec2(0.55, 0.35)));
		vec3 rim_col = mix(prism, spec * (0.55 + pl * 1.4), 0.45);
		col = mix(col, rim_col, edge * rim_strength * (0.55 + 0.45 * rim));
	}
	COLOR = vec4(col, COLOR.a);
}
