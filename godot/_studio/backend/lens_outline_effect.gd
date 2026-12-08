extends CompositorEffect

const SOURCE := """#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D depth_texture;
layout(push_constant, std430) uniform Params {
	mat4 inv_proj;
	ivec2 size;
	int radius;
	float pad;
} params;

float raw_depth(ivec2 p) {
	return texelFetch(depth_texture, clamp(p, ivec2(0), params.size - ivec2(1)), 0).r;
}

float view_distance(ivec2 p, float d) {
	vec2 uv = (vec2(p) + 0.5) / vec2(params.size);
	vec4 v = params.inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / max(v.w, 1e-6);
}

void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(p, params.size))) {
		return;
	}
	float dc = raw_depth(p);
	if (dc <= 0.0) {
		return;
	}
	float zc = view_distance(p, dc);
	float gap = 0.03 + 0.04 * abs(zc);
	bool edge = false;
	for (int r = 1; r <= params.radius && !edge; r++) {
		ivec2 offs[4] = ivec2[4](ivec2(r, 0), ivec2(-r, 0), ivec2(0, r), ivec2(0, -r));
		for (int i = 0; i < 4; i++) {
			float dn = raw_depth(p + offs[i]);
			if (dn <= 0.0 || view_distance(p + offs[i], dn) - zc > gap) {
				edge = true;
				break;
			}
		}
	}
	if (edge) {
		vec4 c = imageLoad(color_image, p);
		vec3 rgb = max(c.rgb, vec3(0.0));
		vec3 hue = rgb / max(max(rgb.r, max(rgb.g, rgb.b)), 1e-4);
		vec3 ink = min(rgb * vec3(0.12, 0.13, 0.17), hue * vec3(0.010, 0.011, 0.015));
		imageStore(color_image, p, vec4(ink, c.a));
	}
}
"""

var line_width: int = 1:
	set(v):
		_mutex.lock()
		line_width = clampi(v, 1, 8)
		_mutex.unlock()
var compile_error: String = ""
var _device: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID
var _mutex := Mutex.new()

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	enabled = false
	access_resolved_color = true
	access_resolved_depth = true
	_device = RenderingServer.get_rendering_device()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device != null:
		var dev := _device
		var pipe := _pipeline
		var sh := _shader
		var samp := _sampler
		_pipeline = RID()
		_shader = RID()
		_sampler = RID()
		RenderingServer.call_on_render_thread(func() -> void:
			if pipe.is_valid():
				dev.free_rid(pipe)
			if sh.is_valid():
				dev.free_rid(sh)
			if samp.is_valid():
				dev.free_rid(samp)
		)

func _initialize() -> void:
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = SOURCE
	var spirv: RDShaderSPIRV = _device.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		compile_error = spirv.compile_error_compute
		push_error("Outline lens shader: " + compile_error)
		return
	_shader = _device.shader_create_from_spirv(spirv)
	_pipeline = _device.compute_pipeline_create(_shader)
	var st := RDSamplerState.new()
	st.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	st.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	st.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	st.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler = _device.sampler_create(st)

func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if _device == null or callback_type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT:
		return
	_mutex.lock()
	var width := line_width
	_mutex.unlock()
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := render_data.get_render_scene_data()
	if buffers == null or scene == null:
		return
	var size: Vector2i = buffers.get_internal_size()
	if size.x < 1 or size.y < 1:
		return
	if not _shader.is_valid():
		if not compile_error.is_empty():
			return
		_initialize()
		if not _shader.is_valid():
			return
	var groups := Vector2i(ceili(size.x / 8.0), ceili(size.y / 8.0))
	for view: int in buffers.get_view_count():
		var inv := scene.get_view_projection(view).inverse()
		var floats := PackedFloat32Array()
		for col: Vector4 in [inv.x, inv.y, inv.z, inv.w]:
			floats.append_array([col.x, col.y, col.z, col.w])
		var push := floats.to_byte_array()
		push.append_array(PackedInt32Array([size.x, size.y, width]).to_byte_array())
		push.append_array(PackedFloat32Array([0.0]).to_byte_array())
		var img := RDUniform.new()
		img.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		img.binding = 0
		img.add_id(buffers.get_color_layer(view, false))
		var dep := RDUniform.new()
		dep.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		dep.binding = 1
		dep.add_id(_sampler)
		dep.add_id(buffers.get_depth_layer(view, false))
		var uset := UniformSetCacheRD.get_cache(_shader, 0, [img, dep])
		var cl := _device.compute_list_begin()
		_device.compute_list_bind_compute_pipeline(cl, _pipeline)
		_device.compute_list_bind_uniform_set(cl, uset, 0)
		_device.compute_list_set_push_constant(cl, push, push.size())
		_device.compute_list_dispatch(cl, groups.x, groups.y, 1)
		_device.compute_list_end()
