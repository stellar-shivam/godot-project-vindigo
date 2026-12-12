shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded, fog_disabled;

#include "res://shaders/inc/vindigo_env.gdshaderinc"

uniform vec3 core_color : source_color = vec3(1.0, 0.62, 0.22);
uniform vec3 outer_color : source_color = vec3(0.88, 0.34, 0.08);
uniform float base_brightness : hint_range(0.2, 4.0) = 1.45;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float flash = max(global_wind.a, 0.0);
	float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);
	float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
	vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);

	float flicker = 0.82 + 0.18 * sin(TIME * 9.7 + world_pos.x * 3.1) * sin(TIME * 15.3 + world_pos.z * 2.7);
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 ember = mix(core_color, outer_color, fres * 0.72) * (base_brightness * mix(0.38, 1.35, night) * flicker);

	vec3 view_rel = world_pos - INV_VIEW_MATRIX[3].xyz;
	float dist2_w = dot(view_rel, view_rel);
	float inv_dw = inversesqrt(max(dist2_w, 0.0001));
	float dist_w = dist2_w * inv_dw;
	vec3 view_dir_w = view_rel * inv_dw;

	float fa = vindigo_fog_amount(dist_w, world_pos, night, 0.5, 2.0, 3.0, 0.4);
	// Lantern amber penetrates mist much further than unlit objects for horror/cozy readability
	float fog_pen = fa * mix(0.88, 0.56, night);
	vec3 fc = vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash);
	vec3 out_col = mix(ember, fc, fog_pen);
	out_col += vec3(vindigo_ign_noise(FRAGCOORD.xy) * vindigo_dither_amp(out_col));
	ALBEDO = max(out_col, vec3(0.0));
}

