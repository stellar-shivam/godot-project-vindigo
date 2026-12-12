shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled;

global uniform vec4 global_ambient_color; // rgb = sky fill | a = night (0..1)
global uniform vec4 global_fog_color;     // rgb = fog color | a = fog_end (m)
global uniform float global_rtx_strength;

uniform vec3 core_color : source_color = vec3(1.00, 0.98, 0.66);
uniform vec3 halo_color : source_color = vec3(0.95, 0.82, 0.24);
uniform float halo_scale = 3.8;
uniform float firefly_opt_mode = 1.0; // 1.0 = optimized octagon + tighter halo, 0.0 = legacy quad

varying float v_alpha;
varying vec3 v_core;
varying vec3 v_halo;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	if (origin.y < -5000.0) {
		VERTEX = vec3(0.0);
		v_alpha = 0.0;
		v_core = vec3(0.0);
		v_halo = vec3(0.0);
	} else {
		float night = clamp(global_ambient_color.a, 0.0, 1.0);
		float rtx = clamp(global_rtx_strength, 0.0, 1.0);

		float phase = origin.x * 1.37 + origin.z * 2.13;
		float pulse = 0.72 + 0.28 * sin(TIME * 2.4 + phase);
		float bob = sin(TIME * 1.9 + phase) * 0.12;

		vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
		vec3 view_rel = origin - cam_pos;
		float dist2 = dot(view_rel, view_rel);
		float inv_d = inversesqrt(max(dist2, 0.0001));
		float dist = dist2 * inv_d;

		float far_end = max(global_fog_color.a * mix(1.15, 0.85, firefly_opt_mode), 20.0);
		float dist_fade = 1.0 - smoothstep(far_end * 0.60, far_end * 1.10, dist);
		if (dist_fade <= 0.002) {
			VERTEX = vec3(0.0);
			v_alpha = 0.0;
			v_core = vec3(0.0);
			v_halo = vec3(0.0);
		} else {
			// Camera-facing spherical billboard scaled smoothly for a soft bloom halo (zero square edges)
			vec3 cam_right = vec3(VIEW_MATRIX[0][0], VIEW_MATRIX[1][0], VIEW_MATRIX[2][0]);
			vec3 cam_up = vec3(VIEW_MATRIX[0][1], VIEW_MATRIX[1][1], VIEW_MATRIX[2][1]);
			float dist_boost = clamp(dist * 0.05, 0.85, 1.65);
			float eff_halo = halo_scale * mix(1.0, 0.72, firefly_opt_mode);
			float sz = mix(1.0, eff_halo, rtx) * dist_boost * mix(0.92, 1.08, pulse);
			VERTEX = vec3(0.0, bob, 0.0) + cam_right * (VERTEX.x * sz) + cam_up * (VERTEX.y * sz);

			v_alpha = dist_fade * pulse * mix(0.95, 1.55, night);

			v_core = mix(core_color, vec3(1.0, 1.0, 0.78), night * 0.45);
			v_halo = mix(halo_color, vec3(0.82, 1.00, 0.34), night * 0.55) * mix(0.35, 1.0, rtx);
		}
	}
}

void fragment() {
	if (v_alpha <= 0.002) {
		discard;
	}
	vec2 p = UV * 2.0 - 1.0;
	float r2 = dot(p, p);
	if (r2 >= 1.0) {
		discard;
	}
	float soft = 1.0 - r2;
	float soft2 = soft * soft;
	float soft4 = soft2 * soft2;
	float soft8 = soft4 * soft4;
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float core = soft8 * soft4 * soft2 * 1.45;
	float halo = (soft4 * soft) * (0.78 * rtx);
	float weight = core + halo;
	vec3 col = (weight > 0.0001) ? ((v_core * core + v_halo * halo) / weight) : v_halo;
	float a = clamp((core * 1.25 + halo * 0.85) * v_alpha, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = a;
}

