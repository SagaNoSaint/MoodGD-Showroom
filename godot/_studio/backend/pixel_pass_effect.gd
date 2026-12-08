extends CompositorEffect

const SOURCE := """#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D depth_texture;
layout(push_constant, std430) uniform Params {
	ivec2 size;
	int px;
	int pad;
} params;

bool is_geometry(ivec2 p) {
	return texelFetch(depth_texture, p, 0).r > 0.0;
}

void main() {
	ivec2 origin = ivec2(gl_GlobalInvocationID.xy) * params.px;
	if (any(greaterThanEqual(origin, params.size))) {
		return;
	}
	ivec2 block_end = min(origin + ivec2(params.px), params.size);
	ivec2 center = min(origin + ivec2(params.px / 2), block_end - ivec2(1));
	vec4 c = imageLoad(color_image, center);
	bool center_solid = is_geometry(center);
	for (int y = origin.y; y < block_end.y; y++) {
		for (int x = origin.x; x < block_end.x; x++) {
			ivec2 p = ivec2(x, y);
			if (center_solid || is_geometry(p)) {
				imageStore(color_image, p, c);
			}
		}
	}
}
"""

var pixel_size: int = 1:
	set(v):
		_mutex.lock()
		pixel_size = clampi(v, 1, 8)
		_mutex.unlock()
var compile_error: String = ""
var _device: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID
var _mutex := Mutex.new()

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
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
		push_error("Pixel pass shader: " + compile_error)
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
	var px := pixel_size
	_mutex.unlock()
	if px <= 1:
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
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
	var push := PackedInt32Array([size.x, size.y, px, 0]).to_byte_array()
	var groups := Vector2i(ceili(ceilf(float(size.x) / px) / 8.0), ceili(ceilf(float(size.y) / px) / 8.0))
	for view: int in buffers.get_view_count():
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
