#include "res://shaders/inc/vindigo_env.gdshaderinc"

group_uniforms look;
uniform float saturation_day : hint_range(0.5, 1.6) = 1.45;
uniform float saturation_night : hint_range(0.2, 1.2) = 0.6;
uniform float sky_fill : hint_range(0.0, 1.0) = 0.5;
uniform float shade_floor : hint_range(0.0, 1.0) = 0.25;
uniform float macro_variation : hint_range(0.0, 1.0) = 0.5;
uniform float dapple_strength : hint_range(0.0, 1.0) = 0.3;
uniform float base_darkness : hint_range(0.0, 1.0) = 0.55;
uniform vec3 base_tint = vec3(0.45, 0.85, 0.95);
uniform vec3 tip_tint = vec3(1.10, 1.08, 0.80);
uniform float translucency : hint_range(0.0, 2.0) = 0.6;
group_uniforms;

group_uniforms wind;
uniform float blade_height = 0.6;
uniform float sway_amount = 0.12;
uniform float sway_speed = 1.4;
group_uniforms;

group_uniforms mist;
uniform float mist_strength : hint_range(0.0, 1.0) = 0.5;
uniform float mist_top_y = 2.0;
uniform float mist_depth = 3.0;
uniform float mist_patchiness : hint_range(0.0, 1.0) = 0.4;
group_uniforms;

group_uniforms cloud_shadows;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.62;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_shadow_scale : hint_range(0.2, 3.0) = 1.0;
uniform float cloud_shadow_speed = 0.355;
group_uniforms;

group_uniforms ground_match;
uniform sampler2D world_map : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform vec2 world_map_min = vec2(-160.0, -160.0);
uniform vec2 world_map_inv_size = vec2(0.0026041667, 0.0026041667);
group_uniforms;

varying float v_height;
varying vec3 v_base_col;
varying vec3 v_ground_col;
varying vec3 v_ground_ao;
varying vec3 v_tip_col;
varying vec3 v_root_col;
varying vec3 v_macro;
varying vec4 v_fog;
varying vec3 v_env_light;
varying vec3 v_sun_light;
varying float v_breeze_glint;
varying vec3 v_world_p;
varying float v_flash_near;
varying vec2 v_sway_uv;
varying vec3 v_blade_n_w;
varying vec3 v_blade_t_w;
varying vec3 v_view_to_cam_w;
varying float v_view_dist;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 cam_pos_w = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float fend = max(global_fog_color.a, 1.0);
	float cull_end = clamp(min(global_cull_params.y, fend + 0.5), 14.0, 62.0);
	float cull_start = min(max(global_cull_params.x, 10.0), cull_end - 4.0);
	vec3 inst_rel = origin - cam_pos_w;
	float inst_d2 = dot(inst_rel, inst_rel);

	bool culled = (inst_d2 >= cull_end * cull_end);
	if (!culled) {
		float fade_end_s = cull_end - 0.25;
		float fade_start_s = max(cull_start - 1.0, fade_end_s - 8.0);
		if (inst_d2 > fade_start_s * fade_start_s) {
			float inst_d = inst_d2 * inversesqrt(max(inst_d2, 0.0001));
			vec2 hp = fract(origin.xz * vec2(0.1031, 0.1030));
			hp += dot(hp, hp.yx + 33.33);
			float inst_hash = fract((hp.x + hp.y) * hp.x);
			culled = (inst_d >= mix(fade_start_s, fade_end_s, inst_hash));
		}
	}

	if (culled) {
		VERTEX = vec3(0.0);
		v_height = 0.0;
		v_base_col = vec3(0.0);
		v_ground_col = vec3(0.0);
		v_ground_ao = vec3(1.0);
		v_macro = vec3(1.0);
		v_fog = vec4(0.0, 0.0, 0.0, 1.0);
		v_env_light = vec3(0.0);
		v_sun_light = vec3(0.0);
		v_breeze_glint = 0.0;
		v_world_p = origin;
		v_flash_near = 0.0;
		v_sway_uv = vec2(0.5);
		v_blade_n_w = vec3(0.0, 1.0, 0.0);
		v_blade_t_w = vec3(1.0, 0.0, 0.0);
		v_view_to_cam_w = vec3(0.0, 0.0, 1.0);
		v_view_dist = 999.0;
	} else {
		// Procedural instance random rotation & scaling: eliminates repetitiveness across clumps
		vec2 hp_rot = fract(origin.xz * vec2(0.1031, 0.1030));
		hp_rot += dot(hp_rot, hp_rot.yx + 33.33);
		vec2 h_rand = fract((hp_rot.xx + hp_rot.yy) * hp_rot.xy);

		// Mirror 50% of tufts cleanly (safe with cull_disabled) + asymmetric X/Z footprint + subtle lean
		float h3 = fract(h_rand.x * 13.71);
		if (h3 > 0.5) {
			VERTEX.x = -VERTEX.x;
			NORMAL.x = -NORMAL.x;
		}
		float h_scale = mix(0.45, 0.85, h_rand.y);
		float w_scale_x = mix(0.62, 0.88, fract(h_rand.x * 7.13));
		float w_scale_z = mix(0.62, 0.88, fract(h_rand.y * 9.37));
		VERTEX.y *= h_scale;
		VERTEX.x *= w_scale_x;
		VERTEX.z *= w_scale_z;
		vec2 lean_dir = vec2(fract(h_rand.x * 19.3) - 0.5, fract(h_rand.y * 23.1) - 0.5);
		VERTEX.xz += lean_dir * (VERTEX.y * 0.10);

		// Random 360-degree yaw orientation
		float yaw = h_rand.x * 6.2831853;
		float cy = cos(yaw);
		float sy = sin(yaw);
		mat2 rmat = mat2(vec2(cy, -sy), vec2(sy, cy));
		VERTEX.xz = rmat * VERTEX.xz;
		NORMAL.xz = rmat * NORMAL.xz;

		// Multi-tonal meadow variation per clump (4 natural archetypes):
		float clump_hash = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
		vec3 arch_tip = tip_tint;
		vec3 arch_root = base_tint * vec3(0.55, 0.72, 0.45);
		if (clump_hash < 0.28) {
			// Cold Taiga Spruce Sedge (frosted pine-green blades)
			arch_tip = tip_tint * vec3(0.68, 0.94, 0.78);
			arch_root = base_tint * vec3(0.32, 0.48, 0.42);
		} else if (clump_hash < 0.58) {
			// Dried Winter Rye (muted golden-buff frost straw)
			arch_tip = tip_tint * vec3(1.02, 0.96, 0.76);
			arch_root = base_tint * vec3(0.45, 0.48, 0.38);
		} else if (clump_hash < 0.82) {
			// Frosted Snow-Tipped Turf (pale silver-blue winter tuft)
			arch_tip = tip_tint * vec3(0.95, 1.06, 1.08);
			arch_root = base_tint * vec3(0.34, 0.46, 0.48);
		} else {
			// Subarctic Winter Fescue (cool pale straw-olive)
			arch_tip = tip_tint * vec3(0.86, 0.92, 0.78);
			arch_root = base_tint * vec3(0.38, 0.46, 0.40);
		}
		v_tip_col = arch_tip * mix(vec3(0.96, 1.02, 1.04), vec3(1.04, 0.98, 1.06), fract(h_rand.y * 5.12));
		v_root_col = arch_root;

		v_base_col = textureLod(global_albedo_texture, vec2(0.2188, 0.5), 0.0).rgb;
		// Match terrain snow swatch (bx=4 -> 0.2813, 0.5) + world_map trail & snow AO right at blade base
		vec3 ground_swatch = textureLod(global_albedo_texture, vec2(0.2813, 0.5), 0.0).rgb;
		vec2 w_uv = clamp((origin.xz - world_map_min) * world_map_inv_size, vec2(0.0), vec2(1.0));
		vec4 wm = textureLod(world_map, w_uv, 0.0);
		if (wm.r > 0.002 || wm.g > 0.002) {
			float soil_g = mix(0.811, 1.147, wm.b);
			float eff_v = clamp(smoothstep(0.03, 0.38, wm.g), 0.0, 1.0);
			float eff_d = clamp(smoothstep(0.015, 0.42, wm.r), 0.0, 1.0);
			ground_swatch = mix(ground_swatch, vec3(0.46, 0.52, 0.60) * soil_g, eff_v * 0.78);
			ground_swatch = mix(ground_swatch, vec3(0.24, 0.22, 0.21) * soil_g, eff_d);
		}
		v_ground_col = ground_swatch;
		float night = global_ambient_color.a;
		float rtx = clamp(global_rtx_strength, 0.0, 1.0);
		vec4 dyn_probe_g = vindigo_dyn_probe_world(origin, rtx);
		float ao_occ_g = 0.0;
		float core_occ_g = 0.0;
		if (global_dyn_ao_active > 0.5) {
			float d_ao = min(dyn_probe_g.a, mix(wm.a, 1.0, 0.38));
			ao_occ_g = clamp((1.0 - d_ao) * 1.15 * 0.92, 0.0, 1.0);
			core_occ_g = max((0.68 - d_ao) * 2.2, 0.0);
		} else {
			ao_occ_g = clamp((1.0 - wm.a) * 1.35 * 0.92, 0.0, 1.0);
			core_occ_g = max((0.55 - wm.a) * 2.22, 0.0);
		}
		float contact_k_g = 1.0 - (core_occ_g * core_occ_g) * 0.65 * max(rtx, 0.35);
		v_ground_ao = mix(vec3(1.0), vec3(0.30, 0.43, 0.65), ao_occ_g * (0.65 + 0.35 * ao_occ_g)) * contact_k_g;
		float wet = clamp(global_weather.g, 0.0, 1.0) * rtx;
		float overcast = clamp(global_weather.a, 0.0, 1.0);
		float flash = max(global_wind.a, 0.0);
		float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
		vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);
		float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);

		float g = clamp(VERTEX.y / (blade_height * h_scale), 0.0, 1.0);
		v_height = g;
		v_macro = vindigo_macro_tint(origin.xz);
		float openness_g = (global_dyn_ao_active > 0.5) ? dyn_probe_g.a : 1.0;
		vec4 gi = vec4(openness_g, openness_g, smoothstep(0.35, 0.95, openness_g), openness_g);

		float wl2 = dot(global_wind.rg, global_wind.rg);
		vec2 wind_dir = (wl2 > 0.01) ? (global_wind.rg * inversesqrt(wl2)) : vec2(0.86, 0.51);
		vec2 cloud_move = (global_cloud_uv.w > 0.5) ? (global_cloud_uv.xy * 1.8) : (wind_dir * (TIME * cloud_shadow_speed * 0.32));
		vec2 cuv = (origin.xz + vec2(12.0, -10.0)) * (0.026 * cloud_shadow_scale) + cloud_move;
		float cl_sh = vindigo_cloud_shadow_lut(cuv, 1.0 - night, cloud_shadow_strength, cloud_shadow_coverage);
		float dapple_fac = cl_sh * mix(1.0, mix(0.42, 1.08, gi.r), rtx);
		float sun_spot = smoothstep(0.32, 0.84, mix(gi.r, gi.g, 0.55)) * cl_sh * smoothstep(0.04, 0.34, sun_glow) * (1.0 - overcast * 0.85) * rtx * (0.45 * (0.35 + 0.65 * g));

		mediump float wind_s = max(global_weather.b, 0.0);
		mediump float phase = (global_wind.b > 0.0001) ? (global_wind.b * 7.8 * (sway_speed / 1.4)) : (TIME * sway_speed);
		// Cohesive directional traveling wave: grass blades sway in harmony along wind vector
		mediump float wave_dist = dot(origin.xz, wind_dir) * 0.28 - phase * 1.15;
		mediump float gust = sin(wave_dist) + sin(wave_dist * 2.4 + 0.5) * 0.30;
		mediump float push = gust * 0.72 + 0.35 * clamp(wind_s - 0.25, 0.0, 1.6);
		vec2 ortho_wind = vec2(-wind_dir.y, wind_dir.x);
		mediump float flex = sin(wave_dist * 1.5 + 1.2) * 0.18;

		vec3 wind = vec3(
			wind_dir.x * push + ortho_wind.x * flex,
			0.0,
			wind_dir.y * push + ortho_wind.y * flex
		);
		float s2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 0.0001);

		float wind_mult = mix(0.60, 2.75, clamp(wind_s / 1.65, 0.0, 1.35));
		float current_sway = sway_amount * wind_mult * mix(1.0, 0.72, night);
		vec3 local_wind = vec3(
			dot(MODEL_MATRIX[0].xyz, wind),
			dot(MODEL_MATRIX[1].xyz, wind),
			dot(MODEL_MATRIX[2].xyz, wind)
		) / s2;
		VERTEX += local_wind * (current_sway * g * g);
		VERTEX.y -= 0.04 * wet * g * g;

		vec3 world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		v_world_p = world_p;
		vec3 view_rel = world_p - cam_pos_w;
		float dist2_w = dot(view_rel, view_rel);
		float inv_dw = inversesqrt(max(dist2_w, 0.0001));
		float dist_w = dist2_w * inv_dw;
		vec3 view_dir_w = view_rel * inv_dw;
		vec3 wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
		float fa = vindigo_fog_amount(dist_w, world_p, night, mist_strength, mist_top_y, mist_depth, mist_patchiness);
		vec3 fc = (fa > 0.002) ? vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash) : global_fog_color.rgb;
		v_fog = vec4(fc, fa);

		// Clump volumetric radial normal fluffing (zero extra texture fetches):
		vec2 local_p = VERTEX.xz;
		vec3 v_radial_local = normalize(vec3(local_p.x, 0.40 + (1.0 - g) * 0.30, local_p.y));
		vec3 v_radial_world = normalize(mat3(MODEL_MATRIX) * v_radial_local);
		vec3 clump_fluff = normalize(mix(wn, v_radial_world, 0.54 * smoothstep(0.04, 0.88, g)));

		// Tactile blade spine crease + longitudinal micro-fiber sheen ribs:
		vec3 t_blade = (abs(clump_fluff.y) < 0.95) ? normalize(cross(clump_fluff, vec3(0.0, 1.0, 0.0))) : vec3(1.0, 0.0, 0.0);
		float spine_dir = (UV.x - 0.5) * 1.6;
		float micro_rib = sin(UV.x * 37.699) * 0.35;
		vec3 blade_n = normalize(clump_fluff + t_blade * (spine_dir + micro_rib));

		// Smooth towards default geometric mesh normals during rain to conserve clean rain reflections
		float grass_wet_smooth = clamp(wet * 1.35, 0.0, 1.0);
		blade_n = normalize(mix(blade_n, wn, grass_wet_smooth));

		float tuft_u_off = fract(dot(origin.xz, vec2(0.37, 0.71)));
		v_sway_uv = vec2((UV.x - 0.0374) * 6.835 + tuft_u_off, clamp(1.0 - g, 0.02, 0.98));
		v_blade_n_w = blade_n;
		v_blade_t_w = t_blade;
		v_view_to_cam_w = -view_dir_w;
		v_view_dist = dist_w;

		// Sharpened sun-vs-shade directional contrast for 3D blade depth
		float ndl = dot(blade_n, sun_dir);
		float two_sided_ndl = abs(ndl) * 0.35 + ndl * 0.65;
		float sun_wrap = clamp(two_sided_ndl * 0.55 + 0.45, 0.0, 1.0);
		sun_wrap = mix(0.18, 1.08, sun_wrap * sun_wrap);
		float b_trans = clamp(-dot(view_dir_w, sun_dir), 0.0, 1.0);
		vec3 trans_tint = vec3(1.0, 1.0, 0.55) * ((b_trans * b_trans * b_trans) * translucency * (0.35 + 0.65 * g));
		float wet_sun_spec = 0.0;
		if (wet > 0.02) {
			vec3 h_w = sun_dir - view_dir_w;
			float h_w2 = dot(h_w, h_w);
			if (h_w2 > 0.0001) {
				float ndh_w = max(abs(dot(blade_n, h_w)), 0.0) * inversesqrt(h_w2);
				float n2_w = ndh_w * ndh_w;
				float n4_w = n2_w * n2_w;
				wet_sun_spec = (n4_w * n4_w * n4_w * n4_w) * wet * 0.40 * g;
			}
		}
		float root_t = smoothstep(0.02, 0.52, g);
		float g_wrap = dot(vec3(0.0, 1.0, 0.0), sun_dir) * 0.5 + 0.5;
		float ground_sun_wrap = g_wrap * g_wrap;
#if defined(GRASS_SHADED)
		vec3 ground_sun_shape = vec3(cl_sh * ground_sun_wrap) + vec3(sun_spot * 0.8);
		vec3 blade_sun_shape = dapple_fac * (vec3(sun_wrap) + trans_tint + vec3(wet_sun_spec)) + vec3(sun_spot);
		v_sun_light = mix(ground_sun_shape, blade_sun_shape, root_t);
#else
		vec3 ground_sun = global_sun_color.rgb * (global_sun_color.a * cl_sh * ground_sun_wrap + max(global_sun_color.a, 0.45) * sun_spot);
		vec3 blade_sun = global_sun_color.rgb * (global_sun_color.a * dapple_fac) * (vec3(sun_wrap) + trans_tint + vec3(wet_sun_spec))
		            + global_sun_color.rgb * (max(global_sun_color.a, 0.45) * sun_spot);
		v_sun_light = mix(ground_sun, blade_sun, root_t);
#endif

		vec3 flash_gi = vec3(0.0);
		float f_near = 0.0;
		if (global_flashlight_pos.w > 0.01) {
			vec3 fp = world_p - global_flashlight_pos.xyz;
			float fd2 = dot(fp, fp);
			float max_r = (1.0 / max(global_flashlight_dir.w, 0.01)) + 2.5;
			if (fd2 < max_r * max_r) {
				f_near = 1.0;
				if (rtx > 0.02) {
					float f_inv = inversesqrt(max(fd2, 0.0001));
					float f_rad = max(1.0 - (fd2 * f_inv) * global_flashlight_dir.w * 0.85, 0.0);
					float f_cone = smoothstep(0.55, 0.92, dot(fp * f_inv, global_flashlight_dir.xyz));
					flash_gi = vec3(1.0, 0.90, 0.72) * (f_rad * f_rad * f_cone * 0.16 * rtx);
				}
			}
		}
		v_flash_near = f_near;

		float gi_sky = mix(1.0, mix(0.68, 1.24, gi.r), rtx);
		vec3 gi_bounce_col = mix(vec3(0.32, 0.42, 0.58), vec3(0.56, 0.62, 0.72), gi.b);
		float gi_ind = mix(1.0, mix(0.42, 1.44, gi.a), rtx);
		vec3 ground_bounce = mix(vec3(0.36, 0.44, 0.56), gi_bounce_col, rtx) * sun_glow * (1.0 - g * 0.65) * (0.34 * rtx * gi_ind) * (1.0 - overcast * 0.55);
		vec3 bolt_fill = vec3(0.62, 0.74, 0.95) * (flash * 0.26 * (0.5 + 0.5 * g));
		mediump vec3 sh_amb = vindigo_eval_sh(wn);
		mediump vec3 sh_ground = vindigo_eval_sh(vec3(0.0, 1.0, 0.0));
		vec3 dyn_l_g = vindigo_eval_dyn_l(dyn_probe_g.rgb, origin, wn, rtx);
		vec3 ground_env = sh_ground * (0.5 * 1.20 * gi_sky + 0.15 * 1.15) + ground_bounce + bolt_fill + flash_gi + dyn_l_g;
		vec3 blade_env = sh_amb * (sky_fill * 1.05 * gi_sky + shade_floor * 1.1) + ground_bounce + bolt_fill + flash_gi + dyn_l_g;
		v_env_light = mix(ground_env, blade_env, root_t);

		v_breeze_glint = clamp(gust * 0.5 + 0.5, 0.0, 1.0) * sun_glow * (1.0 - overcast * 0.75) * g * g * (0.14 * rtx) * (1.0 - wet * 0.65) * mix(1.0, mix(0.32, 1.24, gi.a), rtx);
	}
}

void fragment() {
	if (v_fog.a >= 0.996) {
		mediump float d_early = vindigo_ign_noise(FRAGCOORD.xy);
		mediump vec3 fog_out = max(v_fog.rgb + vec3(d_early * vindigo_dither_amp(v_fog.rgb)), vec3(0.0));
#if defined(GRASS_SHADED)
		ALBEDO = vec3(0.0);
		EMISSION = fog_out;
#else
		ALBEDO = fog_out;
#endif
	} else {
		mediump float night = global_ambient_color.a;
		mediump float rtx = clamp(global_rtx_strength, 0.0, 1.0);
		mediump float wet = clamp(global_weather.g, 0.0, 1.0) * rtx;
		mediump float flash = max(global_wind.a, 0.0);
		mediump float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);

		mediump float blade_t = smoothstep(0.02, 0.55, v_height);
		mediump vec3 blade_col = v_base_col * mix(vec3(1.0), v_macro, macro_variation) * mix(v_root_col * mix(1.0, base_darkness, 0.25), v_tip_col, smoothstep(0.0, 0.92, v_height));
		mediump float root_floor = mix(0.54, 0.74, clamp(v_ground_ao.g, 0.0, 1.0));
		mediump float root_pocket = mix(root_floor, 1.0, smoothstep(0.0, 0.34, v_height));
		mediump vec3 col = mix(v_ground_col, blade_col * root_pocket, blade_t) * v_ground_ao;
		col *= mix(1.0, mix(0.60, 0.75, v_height), wet);

		mediump float ridge_diff = 1.0;
		mediump float waxy_spec_k = 0.0;
#if !defined(TRIXEL_MODE)
		vec2 sg_duv_dx = dFdx(v_sway_uv);
		vec2 sg_duv_dy = dFdy(v_sway_uv);
#endif
		float max_grass_pbr_d = (global_tmu_opt.y > -0.5) ? global_tmu_opt.y : 999.0;
		if (global_normal_mapping_active > 0.5 && v_view_dist < max_grass_pbr_d && max_grass_pbr_d > 0.5) {
			mediump float pbr_fade = (max_grass_pbr_d < 900.0) ? (1.0 - smoothstep(max(max_grass_pbr_d - 3.0, 0.0), max(max_grass_pbr_d, 0.5), v_view_dist)) : 1.0;
			vec3 bn_w = normalize(v_blade_n_w);
			vec3 bt_w = normalize(v_blade_t_w);
			vec3 bb_w = normalize(cross(bn_w, bt_w));
#if defined(TRIXEL_MODE)
			vec4 sg_pbr = vindigo_sample_trixel_grass(global_swaying_grass_pbr, v_sway_uv);
			vec2 sg_nxy = sg_pbr.ba * 2.0 - 1.0;
			vec3 wn_pbr = normalize(bt_w * sg_nxy.x + bb_w * sg_nxy.y + bn_w);
#else
			vec4 sg_pbr = vindigo_sample_pbr_tile_u_clamp_v(global_swaying_grass_pbr, v_sway_uv, sg_duv_dx, sg_duv_dy);
			vec2 sg_nxy = sg_pbr.ba * 2.0 - 1.0;
			float sg_nz = sqrt(max(0.0, 1.0 - dot(sg_nxy, sg_nxy)));
			vec3 wn_pbr = normalize(bt_w * sg_nxy.x + bb_w * sg_nxy.y + bn_w * sg_nz);
#endif
			mediump float sg_ao = sg_pbr.r;
			mediump float sg_rough = clamp(sg_pbr.g, 0.18, 0.92);

			// Enhanced AO (<0.50 darkens veins/sheath starting gently above root; >0.50 boosts waxy keel & veins)
			mediump float ao_fade = pbr_fade * smoothstep(0.08, 0.45, v_height);
			mediump float ao_dark = clamp(sg_ao * 2.0, 0.0, 1.0);
			mediump float ao_hi = clamp((sg_ao - 0.50) * 2.0, 0.0, 1.0);
			col *= mix(1.0, mix(0.55, 1.04, ao_dark), ao_fade);

			float sun_l2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
			vec3 s_dir = (sun_l2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sun_l2)) : vec3(0.4, 0.8, 0.4);
			float ndl_geo = abs(dot(bn_w, s_dir)) * 0.35 + dot(bn_w, s_dir) * 0.65;
			float ndl_pbr = abs(dot(wn_pbr, s_dir)) * 0.35 + dot(wn_pbr, s_dir) * 0.65;
			ridge_diff = clamp(1.0 + (ndl_pbr - ndl_geo) * 0.65 * ao_fade, 0.65, 1.45);

			vec3 v_cam_w = normalize(v_view_to_cam_w);
			vec3 h_sg = normalize(s_dir + v_cam_w);
			float ndh_sg = max(abs(dot(wn_pbr, h_sg)), 0.0);
#if defined(TRIXEL_MODE)
			float ndh2_sg = ndh_sg * ndh_sg;
			float sg_spec_val = (ndh2_sg * ndh2_sg) * (0.34 + 0.66 * ao_hi) * (1.0 - sg_rough * 0.68);
#else
			float spec_pow_sg = mix(10.0, 44.0, 1.0 - sg_rough);
			float sg_spec_val = pow(ndh_sg, spec_pow_sg) * (0.28 + 0.72 * ao_hi) * (1.0 - sg_rough * 0.72);
#endif
			waxy_spec_k = sg_spec_val * 0.42 * sun_glow * (0.20 + 0.80 * v_height) * (1.0 - wet * 0.55) * pbr_fade;
		}

		mediump float luma = dot(col, vec3(0.299, 0.587, 0.114));
		mediump float day_sat = mix(1.45, saturation_day + wet * 0.24, blade_t);
		col = mix(vec3(luma), col, mix(day_sat, saturation_night, night));

		mediump vec3 sky_spec = vec3(0.0);
		if (wet > 0.02) {
			vec3 n = normalize(NORMAL);
			vec3 n_face = (dot(n, VIEW) < 0.0) ? -n : n;
			float omv = clamp(1.0 - max(dot(n_face, VIEW), 0.0), 0.0, 1.0);
			float fres3 = omv * omv * omv;
			vec3 refl_v = reflect(-VIEW, n_face);
			float refl_y = clamp(dot(refl_v, VIEW_MATRIX[1].xyz), 0.0, 1.0);
			mediump vec3 sky_refl = mix(global_fog_color.rgb, global_sky_top_color.rgb, clamp(refl_y * 1.15, 0.0, 1.0));
			float r_sun = max(dot(refl_v, normalize((VIEW_MATRIX * vec4(global_sun_dir.rgb, 0.0)).xyz)), 0.0);
			float rs2 = r_sun * r_sun;
			float rs4 = rs2 * rs2;
			float sun_sparkle = ((rs4 * rs4) * 0.90 + rs4 * (0.18 * rtx)) * sun_glow * wet;
			float rim_k = fres3 * mix(0.05, 0.42, wet) * rtx * (0.25 + 0.75 * v_height);
			mediump vec3 rim_env = mix(sky_refl * 1.15, vec3(0.75, 0.85, 1.0), clamp(flash, 0.0, 1.0));
			sky_spec = rim_env * rim_k + vec3(1.0, 0.95, 0.80) * (sun_sparkle * (0.35 + 0.65 * v_height) * (0.25 + 0.75 * fres3));
		}

		mediump vec3 flash_light = vec3(0.0);
		if (global_flashlight_pos.w > 0.01 && v_flash_near > 0.01) {
			vec3 to_pix = v_world_p - global_flashlight_pos.xyz;
			float fd2 = dot(to_pix, to_pix);
			float inv_d = inversesqrt(max(fd2, 0.0001));
			float d_len = fd2 * inv_d;
			float norm_d = d_len * global_flashlight_dir.w;
			if (norm_d < 1.0) {
				vec3 ray = to_pix * inv_d;
				float cos_t = dot(ray, global_flashlight_dir.xyz);
				if (cos_t > 0.8660254) {
					float scos = clamp((cos_t - 0.8660254) / 0.1339746, 0.0, 1.0);
					float spot_att = scos * scos * mix(1.0, scos, 0.8284);
					float rad_att = clamp(1.0 - norm_d * norm_d, 0.0, 1.0);
					rad_att *= rad_att;
					float beam_k = global_flashlight_pos.w * 0.34 * rad_att * spot_att * mix(0.72, 1.05, v_height);
					flash_light = vec3(1.0, 0.97, 0.92) * beam_k;
				}
			}
		}

#if defined(GRASS_SHADED)
		mediump vec3 em_base = col * (v_env_light + flash_light) + sky_spec + col * vec3(1.05, 1.02, 0.68) * v_breeze_glint;
		mediump vec3 direct_alb = col * (v_sun_light * ridge_diff) + vec3(waxy_spec_k);
		mediump float est_luma = max(em_base.g + direct_alb.g * global_sun_color.g * global_sun_color.a, 0.0);
		mediump float tm_k = 1.0 / (1.0 + est_luma * (0.28 * rtx));
		em_base *= tm_k;
		direct_alb *= tm_k;
		mediump float omf = 1.0 - v_fog.a;
		mediump vec3 alb_out = direct_alb * omf;
		mediump vec3 em_out = em_base * omf + v_fog.rgb * v_fog.a;
		mediump float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
		ALBEDO = max(alb_out + vec3(d_noise * omf * vindigo_dither_amp(alb_out)), vec3(0.0));
		EMISSION = max(em_out + vec3(d_noise * vindigo_dither_amp(em_out)), vec3(0.0));
#else
		mediump vec3 waxy_spec = global_sun_color.rgb * (global_sun_color.a * waxy_spec_k);
		mediump vec3 lit_col = col * (v_env_light + v_sun_light * ridge_diff + flash_light) + sky_spec + waxy_spec + col * vec3(1.05, 1.02, 0.68) * v_breeze_glint;
		lit_col = lit_col / (1.0 + lit_col * (0.28 * rtx));

		mediump vec3 final_col = mix(lit_col, v_fog.rgb, v_fog.a);
		mediump float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
		ALBEDO = max(final_col + vec3(d_noise * vindigo_dither_amp(final_col)), vec3(0.0));
#endif
	}
}

#if defined(GRASS_SHADED)
void light() {
	if (LIGHT_IS_DIRECTIONAL && v_fog.a < 0.996) {
		float atten = ATTENUATION;
		if (atten > 0.005) {
			DIFFUSE_LIGHT += LIGHT_COLOR * (atten / PI);
		}
	}
}
#endif
