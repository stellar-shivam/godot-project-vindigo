#include "res://shaders/inc/vindigo_env.gdshaderinc"

uniform float leaf_range = 22.0;
uniform float sway_amount = 0.10;
uniform float sway_speed = 0.90;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.62;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_shadow_scale : hint_range(0.2, 3.0) = 1.0;
uniform float cloud_shadow_speed = 0.355;
uniform float mist_strength : hint_range(0.0, 1.0) = 0.5;
uniform float mist_top_y = 2.0;
uniform float mist_depth = 3.0;
uniform float mist_patchiness : hint_range(0.0, 1.0) = 0.4;

varying vec3 v_base_col;
varying vec4 v_fog;
varying vec3 v_lit_env;
varying vec3 v_lit_sun;
varying vec2 v_leaf_uv;
varying float v_view_dist;
varying float v_crown_h;
varying float v_spray_uv_y;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 cam_pos_w = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float fend = max(global_fog_color.a, 1.0);
	float eff_end = clamp(min(leaf_range, fend + 0.5), 10.0, 32.0);
	float fade_start = max(eff_end - 5.5, 4.0);

	vec3 inst_rel = origin - cam_pos_w;
	float inst_d2 = dot(inst_rel, inst_rel);
	float inst_d = inst_d2 * inversesqrt(max(inst_d2, 0.0001));
	float scale_fade = 1.0 - smoothstep(fade_start, eff_end, inst_d);

	if (scale_fade <= 0.01) {
		VERTEX = vec3(0.0);
		v_base_col = vec3(0.0);
		v_fog = vec4(0.0, 0.0, 0.0, 1.0);
		v_lit_env = vec3(0.0);
		v_lit_sun = vec3(0.0);
		v_leaf_uv = vec2(0.0);
		v_view_dist = 999.0;
		v_crown_h = 0.5;
		v_spray_uv_y = 0.5;
	} else {
		VERTEX *= scale_fade;

		float wl2 = dot(global_wind.rg, global_wind.rg);
		vec2 wdir = (wl2 > 0.01) ? (global_wind.rg * inversesqrt(wl2)) : vec2(0.86, 0.51);
		float wind_s = max(global_weather.b, 0.0);
		float g_tree = clamp(INSTANCE_CUSTOM.a, 0.0, 1.0);
		float t = (global_wind.b > 0.0001) ? (global_wind.b * 7.8 * (sway_speed / 0.9)) : (TIME * sway_speed);
		// Synced with vindigo_max.gdshader canopy sway + subtle high-frequency leaf flutter
		float wave_dist = dot(origin.xz, wdir) * 0.16 - t * 0.85;
		float gust = sin(wave_dist) + sin(wave_dist * 2.3 + 0.4) * 0.28;
		float push = gust * 0.70 + 0.30 * clamp(wind_s - 0.20, 0.0, 1.5);
		vec2 ortho_dir = vec2(-wdir.y, wdir.x);
		float flex = sin(wave_dist * 1.4 + 1.1) * 0.16;
		float flutter = sin(TIME * 3.8 + dot(origin.xyz, vec3(2.3, 1.7, 2.9))) * 0.035 * (1.0 - UV.y);
		vec3 wind = vec3(
			wdir.x * push + ortho_dir.x * flex,
			flutter * (0.4 + wind_s),
			wdir.y * push + ortho_dir.y * flex
		);
		float s2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 0.0001);
		float wind_mult = mix(0.65, 2.8, clamp(wind_s / 1.65, 0.0, 1.35));
		vec3 local_wind = vec3(
			dot(MODEL_MATRIX[0].xyz, wind),
			dot(MODEL_MATRIX[1].xyz, wind),
			dot(MODEL_MATRIX[2].xyz, wind)
		) / s2;
		VERTEX += local_wind * (sway_amount * wind_mult * g_tree * g_tree);

		vec3 world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 view_rel = world_p - cam_pos_w;
		float dist2_w = dot(view_rel, view_rel);
		float inv_dw = inversesqrt(max(dist2_w, 0.0001));
		float dist_w = dist2_w * inv_dw;
		vec3 view_dir_w = view_rel * inv_dw;
		vec3 wn = normalize(mat3(MODEL_MATRIX) * NORMAL);

		float night = clamp(global_ambient_color.a, 0.0, 1.0);
		float rtx = clamp(global_rtx_strength, 0.0, 1.0);
		float overcast = clamp(global_weather.a, 0.0, 1.0);
		float flash = max(global_wind.a, 0.0);
		float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
		vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);
		float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);

		float fa = vindigo_fog_amount(dist_w, world_p, night, mist_strength, mist_top_y, mist_depth, mist_patchiness);
		vec3 fc = (fa > 0.002) ? vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash) : global_fog_color.rgb;
		v_fog = vec4(fc, fa);
		v_view_dist = dist_w;
		v_crown_h = clamp(INSTANCE_CUSTOM.z, 0.0, 1.0);
		v_spray_uv_y = UV.y;

		// Sample parent tree's exact conifer swatch + top snow dusting on upper boughs
		vec3 pal = textureLod(global_albedo_texture, INSTANCE_CUSTOM.xy, 0.0).rgb;
		float clump_rnd = fract(sin(dot(origin.xz, vec2(12.9898, 78.233)) + origin.y * 19.1) * 43758.5453);
		vec3 tint_var = mix(vec3(0.92, 0.98, 0.95), vec3(1.06, 1.08, 1.02), clump_rnd);
		float crown_shade = mix(0.84, 1.16, v_crown_h);
		float center_ao = mix(1.08, 0.86, UV.y); // bright outer leaf tips, gentle sprig center
		float snow_dust = smoothstep(0.24, 0.72, wn.y + (clump_rnd - 0.5) * 0.25);
		v_base_col = mix(pal * tint_var, vec3(0.76, 0.83, 0.91), snow_dust * 0.78) * crown_shade * center_ao;

		// Cloud shadows + SH + sun wrap + warm backlit SSS translucency
		vec2 cloud_move = (global_cloud_uv.w > 0.5) ? (global_cloud_uv.xy * 1.8) : (wdir * (TIME * cloud_shadow_speed * 0.32));
		vec2 cuv = (origin.xz + vec2(12.0, -10.0)) * (0.026 * cloud_shadow_scale) + cloud_move;
		float cl_sh = vindigo_cloud_shadow_lut(cuv, 1.0 - night, cloud_shadow_strength, cloud_shadow_coverage);

		float ndl = dot(wn, sun_dir);
		float two_sided = abs(ndl) * 0.45 + ndl * 0.55;
		float sun_wrap = clamp(two_sided * 0.48 + 0.52, 0.0, 1.0);
		sun_wrap = mix(0.36, 1.10, sun_wrap * sun_wrap);
		float b_trans = clamp(-dot(view_dir_w, sun_dir), 0.0, 1.0);
		vec3 trans_glow = vec3(1.08, 1.12, 0.56) * ((b_trans * b_trans * b_trans) * 0.42 * sun_glow * (0.35 + 0.65 * v_crown_h));

		v_lit_sun = global_sun_color.rgb * (global_sun_color.a * cl_sh * (vec3(sun_wrap) + trans_glow));

		vec4 dyn_probe = vindigo_dyn_probe_world(origin, rtx);
		vec3 dyn_l = vindigo_eval_dyn_l(dyn_probe.rgb, world_p, wn, rtx);
		vec3 sh_amb = vindigo_eval_sh(wn) * mix(0.75, 1.05, v_crown_h);
		vec3 bolt_fill = vec3(0.62, 0.74, 0.95) * (flash * 0.24);
		v_lit_env = sh_amb * (0.72 + 0.25 * (1.0 - overcast)) + dyn_l + bolt_fill;

		v_leaf_uv = world_p.xz * 0.85 + vec2(world_p.y * 0.45, 0.0);
	}
}

void fragment() {
	if (v_fog.a >= 0.996) {
		mediump float d_early = vindigo_ign_noise(FRAGCOORD.xy);
		ALBEDO = max(v_fog.rgb + vec3(d_early * vindigo_dither_amp(v_fog.rgb)), vec3(0.0));
	} else {
		mediump float night = clamp(global_ambient_color.a, 0.0, 1.0);
		mediump float rtx = clamp(global_rtx_strength, 0.0, 1.0);
		mediump vec3 col = v_base_col;

		// Match parent tree's botanical leaf normal/AO atlas detail across full render distance
#if !defined(TRIXEL_MODE)
		vec2 leaf_dx = dFdx(v_leaf_uv);
		vec2 leaf_dy = dFdy(v_leaf_uv);
#endif
		float max_l_pbr = (global_tmu_opt.z > 0.5) ? global_tmu_opt.z : 999.0;
		if (global_normal_mapping_active > 0.5 && v_view_dist < max_l_pbr) {
			mediump float pbr_fade = (max_l_pbr < 900.0) ? (1.0 - smoothstep(max(max_l_pbr - 6.0, 4.0), max(max_l_pbr, 5.0), v_view_dist)) : 1.0;
#if defined(TRIXEL_MODE)
			mediump vec4 leaf_data = vindigo_sample_trixel_atlas(global_models_normal_height, vec2(0.0, 0.5), v_leaf_uv, 14.0);
			mediump float ao_dark = clamp((0.50 - leaf_data.r) * 2.0, 0.0, 1.0);
			mediump vec2 leaf_nxy = leaf_data.ba * 2.0 - 1.0;
			mediump float facet_lit = clamp(1.0 + (leaf_nxy.x * global_sun_dir.x + leaf_nxy.y * global_sun_dir.z) * 0.24, 0.78, 1.24);
			col *= mix(1.0, (1.0 - ao_dark * 0.52) * facet_lit, pbr_fade);
#else
			mediump float leaf_ao = vindigo_sample_pbr_atlas(global_models_normal_height, vec2(0.0, 0.5), v_leaf_uv, leaf_dx, leaf_dy).r;
			mediump float ao_dark = clamp((0.50 - leaf_ao) * 2.0, 0.0, 1.0);
			col *= mix(1.0, 1.0 - ao_dark * 0.48, pbr_fade);
#endif
		}

		mediump float luma = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(luma), col, mix(1.18, 0.60, night));

		mediump vec3 lit_col = col * (v_lit_env + v_lit_sun);
		lit_col = lit_col / (1.0 + lit_col * (0.28 * rtx));

		mediump vec3 final_col = mix(lit_col, v_fog.rgb, v_fog.a);
		mediump float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
		ALBEDO = max(final_col + vec3(d_noise * vindigo_dither_amp(final_col)), vec3(0.0));
	}
}
