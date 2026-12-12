shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled;

#include "res://shaders/inc/vindigo_env.gdshaderinc"

uniform float shadow_alpha : hint_range(0.0, 1.0) = 0.72;

varying vec3 v_world_p;

void vertex() {
	v_world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r2 = dot(p, p);
	if (r2 >= 1.0) {
		discard;
	}
	float core = smoothstep(0.58, 0.0, r2);
	float halo = smoothstep(1.0, 0.08, r2);
	float radial = halo * 0.52 + core * 0.48;

	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float flash = max(global_wind.a, 0.0);
	float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
	vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);
	float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);

	vec3 view_rel = v_world_p - INV_VIEW_MATRIX[3].xyz;
	float dist2_w = dot(view_rel, view_rel);
	float inv_dw = inversesqrt(max(dist2_w, 0.0001));
	float dist_w = dist2_w * inv_dw;
	float fa = vindigo_fog_amount(dist_w, v_world_p, night, 0.5, 2.0, 3.0, 0.4);
	float vis = radial * shadow_alpha * mix(1.0, 0.68, night) * (1.0 - fa * 0.92);
	if (vis < 0.01) {
		discard;
	}

	vec3 view_dir_w = view_rel * inv_dw;
	vec3 fc = (fa > 0.002) ? vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash) : global_fog_color.rgb;
	ALBEDO = mix(vec3(0.015, 0.022, 0.016), fc, fa * 0.80);
	ALPHA = clamp(vis, 0.0, 0.85);
}
