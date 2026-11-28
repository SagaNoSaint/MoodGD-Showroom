shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform vec4 minor_color : source_color = vec4(0.24, 0.24, 0.24, 0.45);
uniform vec4 major_color : source_color = vec4(0.36, 0.36, 0.36, 0.65);
uniform vec4 axis_x_color : source_color = vec4(0.90, 0.38, 0.48, 0.72);
uniform vec4 axis_z_color : source_color = vec4(0.45, 0.74, 1.00, 0.72);
uniform float cell_size = 1.0;
uniform float fade_radius = 28.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float safe_cell = max(cell_size, 0.05);
	vec2 coord = world_pos.xz / safe_cell;
	vec2 grid_f = abs(fract(coord - 0.5) - 0.5) / max(fwidth(coord), vec2(0.0005));
	float minor_line = 1.0 - min(min(grid_f.x, grid_f.y), 1.0);

	vec2 major_coord = coord * 0.2;
	vec2 major_f = abs(fract(major_coord - 0.5) - 0.5) / max(fwidth(major_coord), vec2(0.0005));
	float major_line = 1.0 - min(min(major_f.x, major_f.y), 1.0);

	vec2 fw_xz = max(fwidth(world_pos.xz), vec2(0.001));
	float ax_x = 1.0 - clamp(abs(world_pos.z) / (fw_xz.y * 1.25), 0.0, 1.0);
	float ax_z = 1.0 - clamp(abs(world_pos.x) / (fw_xz.x * 1.25), 0.0, 1.0);

	float dist = length(world_pos.xz);
	float safe_radius = max(fade_radius, 1.0);
	float fade = 1.0 - smoothstep(safe_radius * 0.25, safe_radius, dist);

	vec3 col = minor_color.rgb;
	float alpha = minor_line * minor_color.a;
	if (major_line > 0.01) {
		col = mix(col, major_color.rgb, major_line);
		alpha = max(alpha, major_line * major_color.a);
	}
	if (ax_x > 0.01) {
		col = mix(col, axis_x_color.rgb, ax_x);
		alpha = max(alpha, ax_x * axis_x_color.a);
	}
	if (ax_z > 0.01) {
		col = mix(col, axis_z_color.rgb, ax_z);
		alpha = max(alpha, ax_z * axis_z_color.a);
	}

	alpha *= fade;
	if (alpha < 0.005) {
		discard;
	}
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
