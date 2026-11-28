shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform bool keep_alpha = false;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec4 center_s = textureLod(screen_tex, uv, 0.0);
	if (keep_alpha && center_s.a < 0.01) {
		discard;
	}
	if (strength <= 0.0005) {
		COLOR = vec4(center_s.rgb, 1.0);
	} else {
		vec2 centered = uv - 0.5;
		float r2 = dot(centered, centered);
		float r = sqrt(r2);
		vec2 dir = centered * (0.45 + 1.85 * r + 1.2 * r2);
		float curve = strength * (0.35 + 0.65 * strength);
		vec2 delta = dir * (curve * 0.095);

		vec3 acc = vec3(0.0);
		for (int i = -5; i <= 5; i++) {
			float t = float(i) * 0.2;
			vec2 suv = clamp(uv + delta * t, vec2(0.0), vec2(1.0));
			vec3 s = (i == 0) ? center_s.rgb : textureLod(screen_tex, suv, 0.0).rgb;
			float wr = max(0.0, t + 0.1);
			float wg = max(0.0, 1.0 - abs(t) * 2.2);
			float wb = max(0.0, -t + 0.1);
			acc += vec3(s.r * wr, s.g * wg, s.b * wb);
		}
		COLOR = vec4(acc * vec3(0.27777778, 0.42372881, 0.27777778), 1.0);
	}
}
