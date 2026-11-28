shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float vignette : hint_range(0.0, 1.0) = 0.34;
uniform float split_tone : hint_range(0.0, 1.0) = 0.65;
uniform vec3 shadow_tone : source_color = vec3(0.91, 0.92, 1.06);
uniform vec3 light_tone : source_color = vec3(1.04, 1.00, 0.94);
uniform vec3 vignette_tint : source_color = vec3(0.04, 0.03, 0.06);

void fragment() {
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 tone = mix(shadow_tone, light_tone, smoothstep(0.12, 0.72, lum));
	col *= mix(vec3(1.0), tone, clamp(split_tone, 0.0, 1.0));
	vec2 c = (SCREEN_UV - vec2(0.5)) * vec2(1.42, 1.0);
	float edge = smoothstep(0.42, 1.12, length(c));
	col = mix(col, vignette_tint, clamp(edge * vignette, 0.0, 0.85));
	COLOR = vec4(col, 1.0);
}
