shader_type canvas_item;

uniform vec2 rect_size = vec2(800.0, 520.0);
uniform float corner_radius = 12.0;
uniform float border_width = 1.0;
uniform vec4 outer_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform vec4 border_color : source_color = vec4(0.137, 0.137, 0.137, 1.0);

void fragment() {
	vec2 sz = max(rect_size, vec2(4.0));
	vec2 p = (UV - vec2(0.5)) * sz;
	float r = min(corner_radius, min(sz.x, sz.y) * 0.45);
	vec2 b = sz * 0.5 - vec2(r);
	vec2 q = abs(p) - b;
	float dist = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
	float outer_mask = smoothstep(-0.75, 0.75, dist);
	float border_mask = smoothstep(-border_width - 0.65, -border_width + 0.65, dist) * (1.0 - outer_mask);
	vec3 col = mix(border_color.rgb, outer_color.rgb, outer_mask);
	float alpha = clamp(outer_mask + border_mask, 0.0, 1.0);
	COLOR = vec4(col, alpha);
}
