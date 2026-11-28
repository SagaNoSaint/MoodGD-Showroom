shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 bend_origin = vec3(0.0, 0.0, 0.0);
uniform vec3 bend_forward = vec3(0.0, 0.0, -1.0);
uniform vec3 bend_params = vec3(1.0, 16.0, 3.0);
uniform bool _cf_enabled = false;
uniform vec3 _cf_cam_pos = vec3(0.0, 0.0, 0.0);
uniform vec3 _cf_target = vec3(0.0, 0.0, 0.0);
uniform vec4 _cf_params = vec4(0.85, 2.6, 0.0, 0.0);

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.45;
uniform bool use_vertex_color = false;
uniform bool vertex_color_is_srgb = false;
uniform bool use_albedo_texture = false;
uniform bool use_normal_texture = false;
uniform float normal_scale = 1.0;
uniform bool use_roughness_texture = false;
uniform bool use_metallic_texture = false;
uniform bool emission_enabled = false;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy = 1.0;
uniform bool use_emission_texture = false;
uniform int emission_operator = 0;
uniform bool triplanar = false;
uniform float triplanar_scale = 0.5;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform bool nearest_filter = false;
uniform bool use_alpha_scissor = false;
uniform float alpha_scissor_threshold = 0.5;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D albedo_texture_nearest : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metallic_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D emission_texture : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D emission_texture_nearest : source_color, hint_default_black, filter_nearest_mipmap, repeat_enable;

varying vec3 flat_position;
varying vec3 flat_normal;
varying vec3 _cf_wpos;
varying vec3 _cf_wnorm;

float _cf_visibility(vec3 _cf_p, vec3 _cf_n) {
	if (!_cf_enabled) {
		return 1.0;
	}
	float _cf_seg_len = length(_cf_target - _cf_cam_pos);
	float _cf_cam_dist = length(_cf_p - _cf_cam_pos);
	float _cf_near_max = min(_cf_params.y, max(_cf_seg_len * 0.72, 0.65));
	float _cf_near_min = min(_cf_params.x, _cf_near_max * 0.42);
	float _cf_n_len = length(_cf_n);
	bool _cf_cam_above = _cf_cam_pos.y > _cf_params.w + 0.12;
	bool _cf_is_floor = _cf_cam_above && _cf_n.y > 0.72 * _cf_n_len && abs(_cf_p.y - _cf_params.w) < 0.45;
	float _cf_prox_min = _cf_is_floor ? 0.15 : _cf_near_min;
	float _cf_prox_max = _cf_is_floor ? 0.40 : _cf_near_max;
	return smoothstep(_cf_prox_min, _cf_prox_max, _cf_cam_dist);
}

float _cf_ign(vec2 _cf_px) {
	return fract(52.9829189 * fract(dot(_cf_px, vec2(0.06711056, 0.00583715))));
}

vec3 bend_rotate(vec3 v, vec3 axis, float s, float c) {
	return v * c + cross(axis, v) * s + axis * dot(axis, v) * (1.0 - c);
}

void world_bend(inout vec3 p, inout vec3 n) {
	float amount = bend_params.x;
	if (amount < 0.0005) {
		return;
	}
	float radius = max(bend_params.y, 1.0) / amount;
	vec2 fwd = bend_forward.xz;
	float fwd_len = length(fwd);
	fwd = fwd_len > 0.0001 ? fwd / fwd_len : vec2(0.0, -1.0);
	vec2 right = vec2(-fwd.y, fwd.x);
	vec2 rel = p.xz - bend_origin.xz;
	float depth = dot(rel, fwd);
	float side = dot(rel, right);
	float dist = abs(depth);
	float flat_radius = max(bend_params.z, 0.0);
	if (dist <= flat_radius + 0.0001) {
		return;
	}
	vec2 dir = depth > 0.0 ? fwd : -fwd;
	float theta = min((dist - flat_radius) / radius, 3.0);
	float s = sin(theta);
	float c = cos(theta);
	float h = p.y - bend_origin.y;
	p.xz = bend_origin.xz + right * side + dir * (flat_radius + (radius + h) * s);
	p.y = bend_origin.y + (radius + h) * c - radius;
	vec3 axis = vec3(dir.y, 0.0, -dir.x);
	n = normalize(bend_rotate(n, axis, s, c));
}

void vertex() {
	flat_position = VERTEX;
	flat_normal = NORMAL;
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	world_bend(p, n);
	VERTEX = p;
	NORMAL = n;
	_cf_wpos = p;
	_cf_wnorm = n;
}

void fragment() {
	vec2 uv = UV * uv_scale + uv_offset;
	vec4 color = albedo_color;
	if (use_vertex_color) {
		vec3 vc = vertex_color_is_srgb ? pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2)) : COLOR.rgb;
		color *= vec4(vc, COLOR.a);
	}
	if (use_albedo_texture) {
		if (triplanar) {
			vec3 w = abs(flat_normal);
			w = w / max(w.x + w.y + w.z, 0.0001);
			vec3 q = flat_position * triplanar_scale;
			if (nearest_filter) {
				color *= texture(albedo_texture_nearest, q.zy) * w.x + texture(albedo_texture_nearest, q.xz) * w.y + texture(albedo_texture_nearest, q.xy) * w.z;
			} else {
				color *= texture(albedo_texture, q.zy) * w.x + texture(albedo_texture, q.xz) * w.y + texture(albedo_texture, q.xy) * w.z;
			}
		} else {
			color *= nearest_filter ? texture(albedo_texture_nearest, uv) : texture(albedo_texture, uv);
		}
	}
	if (use_alpha_scissor && color.a < alpha_scissor_threshold) {
		discard;
	}
	ALBEDO = color.rgb;
	float r_val = roughness;
	if (use_roughness_texture) {
		r_val *= texture(roughness_texture, uv).r;
	}
	float m_val = metallic;
	if (use_metallic_texture) {
		m_val *= texture(metallic_texture, uv).r;
	}
	ROUGHNESS = clamp(r_val, 0.04, 1.0);
	METALLIC = clamp(m_val, 0.0, 1.0);
	SPECULAR = specular;
	if (use_normal_texture) {
		NORMAL_MAP = texture(normal_texture, uv).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	if (emission_enabled) {
		vec3 em = emission_color.rgb;
		if (use_emission_texture) {
			vec3 em_tex = (nearest_filter ? texture(emission_texture_nearest, uv) : texture(emission_texture, uv)).rgb;
			em = (emission_operator == 1) ? (em * em_tex) : (em + em_tex);
		}
		EMISSION = em * emission_energy;
	}
	if (_cf_enabled) {
		float _cf_v = _cf_visibility(_cf_wpos, _cf_wnorm);
		if (_cf_v < 0.999 && _cf_v <= _cf_ign(FRAGCOORD.xy)) {
			discard;
		}
	}
}
