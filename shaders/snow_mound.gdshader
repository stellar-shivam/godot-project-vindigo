shader_type spatial;
render_mode cull_back, depth_draw_opaque, specular_disabled, fog_disabled;

#include "res://shaders/inc/vindigo_env.gdshaderinc"

// Method 3: Zero-bloat shader for scattered low-poly 3D SnowbankMounds against trees, rocks & cottage.
uniform vec2 palette_uv = vec2(0.2813, 0.5);
uniform float cull_distance : hint_range(20.0, 90.0) = 52.0;
uniform float mist_strength : hint_range(0.0, 1.0) = 0.5;
uniform float mist_top_y = 2.0;
uniform float mist_depth = 3.0;
uniform float mist_patchiness : hint_range(0.0, 1.0) = 0.4;

varying vec3 v_world_p;
varying vec3 v_wn;
varying vec3 v_base_col;
varying vec4 v_fog;
varying float v_view_depth;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 cam_pos_w = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float fend = max(global_fog_color.a, 1.0);
	float eff_end = min(cull_distance, fend + 2.0);
	vec3 rel = origin - cam_pos_w;
	float d2 = dot(rel, rel);

	if (d2 >= eff_end * eff_end) {
		VERTEX = vec3(0.0);
		v_world_p = origin;
		v_wn = vec3(0.0, 1.0, 0.0);
		v_base_col = vec3(0.0);
		v_fog = vec4(0.0, 0.0, 0.0, 1.0);
		v_view_depth = 9999.0;
	} else {
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		v_world_p = wp;
		v_wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
		v_base_col = textureLod(global_albedo_texture, palette_uv, 0.0).rgb;

		float d_w = length(wp - cam_pos_w);
		v_view_depth = d_w;

		float night_v = clamp(global_ambient_color.a, 0.0, 1.0);
		float rtx_v = clamp(global_rtx_strength, 0.0, 1.0);
		float flash_v = max(global_wind.a, 0.0);
		float sl2_v = dot(global_sun_dir.rgb, global_sun_dir.rgb);
		vec3 sun_dir_v = (sl2_v > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2_v)) : vec3(0.4, 0.8, 0.4);
		float sun_glow_v = clamp(global_sun_dir.a, 0.0, 1.0);

		float cull_fade = smoothstep(max(eff_end - 6.0, 8.0), eff_end, d_w);
		float fa_v = max(vindigo_fog_amount(d_w, wp, night_v, mist_strength, mist_top_y, mist_depth, mist_patchiness), cull_fade);
		vec3 vr_v = wp - cam_pos_w;
		vec3 vd_v = vr_v / max(d_w, 0.0001);
		vec3 fc_v = (fa_v > 0.002) ? vindigo_fog_color_eval(vd_v, sun_dir_v, sun_glow_v, rtx_v, flash_v) : global_fog_color.rgb;
		v_fog = vec4(fc_v, fa_v);
	}
}

void fragment() {
	float fa = v_fog.a;
	if (fa >= 0.996) {
		float d_early = vindigo_ign_noise(FRAGCOORD.xy);
		ALBEDO = vec3(0.0);
		EMISSION = max(v_fog.rgb + vec3(d_early * vindigo_dither_amp(v_fog.rgb)), vec3(0.0));
		ROUGHNESS = 0.72;
	} else {
		float night = clamp(global_ambient_color.a, 0.0, 1.0);
		float rtx = clamp(global_rtx_strength, 0.0, 1.0);
		float flash = max(global_wind.a, 0.0);
		float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);
		float overcast = clamp(global_weather.a, 0.0, 1.0);

		vec3 wn = normalize(v_wn);
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
		ROUGHNESS = 0.72;

		mediump vec3 col = v_base_col * 0.58 * mix(vec3(0.72, 0.82, 0.98), vec3(1.02, 1.03, 1.05), smoothstep(0.80, 0.99, wn.y));
		vec4 dyn_probe = vindigo_dyn_probe_world(v_world_p, rtx);
		float openness = (global_dyn_ao_active > 0.5) ? dyn_probe.a : 1.0;
		float ao_occ = (global_dyn_ao_active > 0.5) ? clamp((1.0 - openness) * 0.95, 0.0, 1.0) : 0.0;
		vec3 ao_mult = mix(vec3(1.0), vec3(0.30, 0.43, 0.65), ao_occ * 0.75);
		float gi_sky = mix(1.0, mix(0.76, 1.22, openness), rtx);
		float gi_ind = mix(1.0, mix(0.55, 1.35, openness), rtx);

		float up = wn.y * 0.5 + 0.5;
		float bounce_n = clamp(0.75 - 0.58 * max(wn.y, 0.0), 0.14, 1.0);
		float day = 1.0 - night;
		mediump vec3 sh_amb = vindigo_eval_sh(wn);
		vec3 sky_bounce = sh_amb * (0.50 * (0.34 + 0.74 * up) * gi_sky + 0.14);
		float aerial_k = smoothstep(14.0, 52.0, v_view_depth) * 0.36 * (1.0 - night * 0.5);
		sky_bounce = mix(sky_bounce, sky_bounce * vec3(0.84, 0.96, 1.28) + global_sky_top_color.rgb * (aerial_k * 0.14), aerial_k);

		vec3 gi_bounce_col = mix(vec3(0.32, 0.42, 0.58), vec3(0.46, 0.54, 0.66), smoothstep(0.35, 0.95, openness));
		vec3 ground_bounce = mix(vec3(0.36, 0.46, 0.62), gi_bounce_col, rtx) * sun_glow * bounce_n * (0.28 * rtx * gi_ind) * (1.0 - overcast * 0.55);
		vec3 bolt_fill = vec3(0.62, 0.74, 0.95) * (flash * 0.24 * (0.4 + 0.6 * up));
		vec3 flash_gi = (v_view_depth < 16.0) ? vindigo_flashlight_gi(v_world_p, rtx) : vec3(0.0);
		vec3 dyn_l = vindigo_eval_dyn_l(dyn_probe.rgb, v_world_p, wn, rtx);

		float omv_s = clamp(1.0 - max(dot(NORMAL, VIEW), 0.0), 0.0, 1.0);
		vec3 rim = vec3(0.88, 0.94, 1.0) * (omv_s * omv_s * sqrt(omv_s) * 0.14 * (0.35 + 0.65 * day));

		vec3 em_base = col * ao_mult * (sky_bounce + ground_bounce + bolt_fill + flash_gi + dyn_l) + rim * ao_mult;
		em_base = em_base / (1.0 + em_base * (0.28 * rtx));

		float omf = 1.0 - fa;
		vec3 fc = v_fog.rgb;
		float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
		mediump vec3 alb_out = col * ao_mult * omf;
		mediump vec3 em_out = em_base * omf + fc * fa;
		ALBEDO = max(alb_out + vec3(d_noise * omf * vindigo_dither_amp(alb_out)), vec3(0.0));
		EMISSION = max(em_out + vec3(d_noise * vindigo_dither_amp(em_out)), vec3(0.0));
	}
}

void light() {
	float atten = ATTENUATION;
	if (atten > 0.005 && v_view_depth < max(global_fog_color.a, 1.0)) {
		float wrap = clamp((dot(NORMAL, LIGHT) + 0.24) / 1.24, 0.0, 1.0);
		wrap = mix(wrap * wrap, wrap, 0.50);
		DIFFUSE_LIGHT += LIGHT_COLOR * atten * vec3(wrap) / PI;
	}
}
