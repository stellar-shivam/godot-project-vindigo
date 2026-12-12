shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, fog_disabled;

uniform highp float depth_near = 1.0;
uniform highp float depth_inv_span = 0.0083333333; // 1.0 / 120.0

varying highp float v_view_z;

void vertex() {
	highp vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v_view_z = -vp.z;
}

void fragment() {
	// Linear orthographic depth packed across R (high) and G (low) in [68..252] ->
	// 33,485 monotonic levels above the gl_compatibility <64 framebuffer quantization knee.
	// Background clears to white (255,255) which decodes >1.0 (unshadowed).
	highp float d = clamp((v_view_z - depth_near) * depth_inv_span, 0.0, 1.0);
	highp float total = d * 33484.0;
	highp float hi_idx = floor(total / 185.0);
	highp float lo_idx = floor(total - hi_idx * 185.0 + 0.5);
	if (lo_idx >= 185.0) {
		lo_idx = 0.0;
		hi_idx += 1.0;
	}
	hi_idx = clamp(hi_idx, 0.0, 180.0);
	ALBEDO = vec3((68.0 + hi_idx) / 255.0, (68.0 + lo_idx) / 255.0, 0.0);
}
