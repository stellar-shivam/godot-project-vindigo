#include "res://shaders/inc/vindigo_env.gdshaderinc"

group_uniforms look;
uniform bool use_local_albedo = false;
uniform sampler2D albedo_texture : source_color, filter_nearest_mipmap, repeat_enable;
uniform float saturation_day : hint_range(0.5, 1.6) = 1.15;
uniform float saturation_night : hint_range(0.2, 1.2) = 0.60;
uniform float brightness : hint_range(0.5, 2.0) = 1.0;
uniform float sky_fill : hint_range(0.0, 1.0) = 0.55;
uniform float shade_floor : hint_range(0.0, 1.0) = 0.22;
uniform float base_darkness : hint_range(0.0, 1.0) = 1.0;
uniform float base_height = 1.5;
uniform float contact_ao_strength : hint_range(0.0, 1.0) = 0.0;
uniform int contact_ao_mode : hint_enum("TreeY", "PuppetY", "WorldNormalY") = 0;
uniform float foundation_ao_strength : hint_range(0.0, 1.0) = 0.0;
uniform float edge_ao_strength : hint_range(0.0, 1.0) = 0.0;
uniform float under_mildew_strength : hint_range(0.0, 1.0) = 0.0;
group_uniforms;

group_uniforms wind;
uniform float sway_height = 6.0;
uniform float sway_amount = 0.0;
uniform float sway_speed = 0.9;
group_uniforms;

group_uniforms culling;
uniform int cull_mode : hint_enum("None", "Grass", "Tree") = 0;
group_uniforms;

group_uniforms features;
uniform bool enable_sss = false;
uniform bool enable_blaze = false;
uniform bool enable_wet_film = true;
uniform bool enable_puddles = false;
uniform bool pickup_glow = false;
uniform int highlight_mode : hint_enum("PulseGlow", "SilhouetteRim", "HighContrast", "ProximityGlint", "InkOutlineOnly", "InkFastPulse") = 0;
uniform float glow_speed : hint_range(0.1, 5.0) = 2.0;
uniform float glow_intensity : hint_range(0.0, 1.0) = 0.25;
uniform float wet_top_darken : hint_range(0.0, 1.0) = 0.16;
uniform float wet_side_darken : hint_range(0.0, 1.0) = 0.16;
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

varying vec3 v_world_p;
varying vec3 v_albedo;
varying vec3 v_wn;
varying vec3 v_local_p;
varying vec2 v_cloud_uv;
varying float v_cull_fog;
varying vec4 v_fog;
varying float v_sss;
varying vec3 v_sun_dir;
varying vec3 v_sun_view;
varying float v_view_depth;
varying float v_is_fruit;

void vertex() {
	if (INSTANCE_CUSTOM.z > 0.5) {
		UV = INSTANCE_CUSTOM.xy;
		v_is_fruit = 1.0;
	} else {
		v_is_fruit = 0.0;
	}
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 cam_pos_w = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float fend = max(global_fog_color.a, 1.0);
	bool culled = false;
	float cull_fog = 0.0;

	if (cull_mode != 0) {
		vec3 inst_rel = origin - cam_pos_w;
		float inst_d2 = dot(inst_rel, inst_rel);
		float cull_start = 0.0;
		float cull_end = 10000.0;
		float fade_start = 0.0;
		float fade_end = 10000.0;
		if (cull_mode == 2) {
			if (PROJECTION_MATRIX[3][3] < 0.5 && inst_d2 > 144.0) {
				vec3 cam_fwd_w = -MAIN_CAM_INV_VIEW_MATRIX[2].xyz;
				if (cam_fwd_w.y < 0.40) {
					vec2 fwd_xz = cam_fwd_w.xz;
					float fl2 = dot(fwd_xz, fwd_xz);
					if (fl2 > 0.04) {
						vec2 fwd_n = fwd_xz * inversesqrt(fl2);
						vec3 sky_rel = inst_rel + vec3(0.0, 5.5, 0.0);
						if (dot(sky_rel, cam_fwd_w) < -0.40 * length(sky_rel) && dot(inst_rel.xz, fwd_n) < -0.45 * length(inst_rel.xz)) {
							culled = true;
						}
					}
				}
			}
			cull_end = min(max(global_cull_params.w, 24.0), fend + 4.5);
			cull_start = max(cull_end - 14.0, min(global_cull_params.z, cull_end - 5.0));
			fade_end = cull_end - 0.5;
			fade_start = max(cull_start, fade_end - 4.5);
			if (!culled) {
				if (inst_d2 >= cull_end * cull_end) {
					culled = true;
				} else if (inst_d2 > fade_start * fade_start) {
					float inst_d = inst_d2 * inversesqrt(max(inst_d2, 0.0001));
					cull_fog = smoothstep(fade_start, fade_end, inst_d);
				}
			}
		} else {
			cull_start = min(max(global_cull_params.x, 8.0), fend * 0.85);
			cull_end = min(max(global_cull_params.y, cull_start + 3.0), fend + 1.0);
			fade_end = cull_end - 0.25;
			fade_start = max(cull_start - 1.0, fade_end - 5.5);
			if (inst_d2 >= cull_end * cull_end) {
				culled = true;
			} else if (inst_d2 > fade_start * fade_start) {
				float inst_d = inst_d2 * inversesqrt(max(inst_d2, 0.0001));
				vec2 hp = fract(origin.xz * vec2(0.1031, 0.1030));
				hp += dot(hp, hp.yx + 33.33);
				float ih = fract((hp.x + hp.y) * hp.x);
				culled = (inst_d >= mix(fade_start, fade_end, ih));
			}
		}
	}

	if (culled) {
		VERTEX = vec3(0.0);
		v_world_p = origin;
		v_albedo = vec3(0.0);
		v_wn = vec3(0.0, 1.0, 0.0);
		v_local_p = vec3(0.0);
		v_cloud_uv = vec2(0.0);
		v_cull_fog = 1.0;
		v_fog = vec4(0.0, 0.0, 0.0, 1.0);
		v_sss = 0.0;
		v_sun_dir = vec3(0.4, 0.8, 0.4);
		v_sun_view = vec3(0.0, 1.0, 0.0);
		v_view_depth = 9999.0;
	} else {
		v_local_p = VERTEX;
		float wl2 = dot(global_wind.rg, global_wind.rg);
		vec2 wdir = (wl2 > 0.01) ? (global_wind.rg * inversesqrt(wl2)) : vec2(0.86, 0.51);

		if (sway_amount > 0.0001) {
			mediump float g = clamp(VERTEX.y / max(sway_height, 0.05), 0.0, 1.0);
			mediump float wind_s = max(global_weather.b, 0.0);
			mediump float t = (global_wind.b > 0.0001) ? (global_wind.b * 7.8 * (sway_speed / 0.9)) : (TIME * sway_speed);
			// Cohesive directional traveling wave: foliage sways together along wind vector
			mediump float wave_dist = dot(origin.xz, wdir) * 0.16 - t * 0.85;
			mediump float gust = sin(wave_dist) + sin(wave_dist * 2.3 + 0.4) * 0.28;
			mediump float push = gust * 0.70 + 0.30 * clamp(wind_s - 0.20, 0.0, 1.5);
			vec2 ortho_dir = vec2(-wdir.y, wdir.x);
			mediump float flex = sin(wave_dist * 1.4 + 1.1) * 0.16;
			vec3 wind = vec3(
				wdir.x * push + ortho_dir.x * flex,
				0.0,
				wdir.y * push + ortho_dir.y * flex
			);
			float s2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 0.0001);
			float wind_mult = mix(0.65, 2.8, clamp(wind_s / 1.65, 0.0, 1.35));
			vec3 local_wind = vec3(
				dot(MODEL_MATRIX[0].xyz, wind),
				dot(MODEL_MATRIX[1].xyz, wind),
				dot(MODEL_MATRIX[2].xyz, wind)
			) / s2;
			VERTEX += local_wind * (sway_amount * wind_mult * g * g);
		}

		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		v_world_p = wp;
		v_albedo = use_local_albedo ? vec3(1.0) : textureLod(global_albedo_texture, UV, 0.0).rgb;
		v_wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
		vec2 cloud_move = (global_cloud_uv.w > 0.5) ? (global_cloud_uv.xy * 1.8) : (wdir * (TIME * cloud_shadow_speed * 0.32));
		v_cloud_uv = (wp.xz + vec2(12.0, -10.0)) * (0.026 * cloud_shadow_scale) + cloud_move;
		v_cull_fog = cull_fog;
		v_view_depth = length(wp - cam_pos_w);

		float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
		vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);
		v_sun_dir = sun_dir;
		v_sun_view = enable_wet_film ? (VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz : vec3(0.0, 1.0, 0.0);

		if (enable_sss) {
			float rtx = clamp(global_rtx_strength, 0.0, 1.0);
			float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);
			vec3 vr = wp - cam_pos_w;
			vec3 vd_w = vr * inversesqrt(max(dot(vr, vr), 0.0001));
			float vd = max(dot(vd_w, sun_dir), 0.0);
			float crown = smoothstep(0.26, 0.74, clamp(v_local_p.y / max(sway_height, 0.25), 0.0, 1.0));
			v_sss = (vd * vd * vd) * crown * sun_glow * (0.42 * rtx);
		} else {
			v_sss = 0.0;
		}

		// Phase 2: Smooth fog evaluation offloaded to vertex (eliminates millions of per-pixel sin/cos/pow calls)
		float night_v = clamp(global_ambient_color.a, 0.0, 1.0);
		float rtx_v = clamp(global_rtx_strength, 0.0, 1.0);
		float flash_v = max(global_wind.a, 0.0);
		float sun_glow_v = clamp(global_sun_dir.a, 0.0, 1.0);
		float fa_v = max(vindigo_fog_amount(v_view_depth, wp, night_v, mist_strength, mist_top_y, mist_depth, mist_patchiness), cull_fog);
		vec3 vr_v = wp - cam_pos_w;
		vec3 vd_v = vr_v / max(v_view_depth, 0.0001);
		vec3 fc_v = (fa_v > 0.002) ? vindigo_fog_color_eval(vd_v, sun_dir, sun_glow_v, rtx_v, flash_v) : global_fog_color.rgb;
		v_fog = vec4(fc_v, fa_v);
	}
}

void fragment() {
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float rain = clamp(global_weather.r, 0.0, 1.0);
	float wet = clamp(global_weather.g, 0.0, 1.0) * rtx;
	float overcast = clamp(global_weather.a, 0.0, 1.0);
	float flash = max(global_wind.a, 0.0);
	vec3 sun_dir = v_sun_dir;
	float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);

	vec3 view_rel = v_world_p - INV_VIEW_MATRIX[3].xyz;
	float dist2_w = dot(view_rel, view_rel);
	float inv_dw = inversesqrt(max(dist2_w, 0.0001));
	float dist_w = dist2_w * inv_dw;
	vec3 view_dir_w = view_rel * inv_dw;

	float fa = v_fog.a;
	if (fa >= 0.998) {
		vec3 fc_early = v_fog.rgb;
		float d_early = vindigo_ign_noise(FRAGCOORD.xy);
		ALBEDO = vec3(0.0);
		EMISSION = max(fc_early + vec3(d_early * vindigo_dither_amp(fc_early)), vec3(0.0));
	} else {
		vec3 col = (use_local_albedo ? texture(albedo_texture, UV).rgb : v_albedo) * brightness;

		vec3 wn = normalize(v_wn);
		bool is_foliage_m = (col.g >= col.r * 0.82 && col.g > col.b * 1.04) || (enable_sss && UV.x < 0.22 && col.g >= col.b);
		bool is_stone_m = (!is_foliage_m && (col.r <= col.b * 1.12 || (col.r < 0.28 && abs(col.r - col.b) < 0.05)));
		float snow_cap = 0.0;
		if (!use_local_albedo && !enable_blaze && !pickup_glow && contact_ao_mode != 1) {
			float snow_break = sin(v_world_p.x * 1.9 + sin(v_world_p.z * 1.5)) * 0.10;
			if (is_foliage_m || is_stone_m) {
				snow_cap = smoothstep(0.28, 0.68, wn.y + snow_break);
			} else if (foundation_ao_strength > 0.1 && v_local_p.y > 2.2) {
				snow_cap = smoothstep(0.32, 0.62, wn.y + snow_break);
			}
		}

		float pbr_roughness = 0.78;
		float pbr_spec_boost = 0.0;
		float pbr_cavity_ao = 1.0;
		float max_m_pbr = (global_tmu_opt.z > 0.5) ? global_tmu_opt.z : 999.0;
		if (!use_local_albedo && global_normal_mapping_active > 0.5 && dist_w < max_m_pbr) {
			// Material classification:
			bool is_foliage = is_foliage_m;
			bool is_stone_or_rock = is_stone_m;
			bool is_wood = (!is_foliage && !is_stone_or_rock);

			// Robust orthonormal tangent frame aligned with dominant planar projections
			vec3 t_tang;
			vec3 t_bitang;
			if (abs(wn.y) > 0.65) {
				t_tang = vec3(1.0, 0.0, 0.0);
				t_bitang = vec3(0.0, 0.0, sign(wn.y));
			} else if (abs(wn.x) > abs(wn.z)) {
				t_tang = vec3(0.0, 0.0, -sign(wn.x));
				t_bitang = vec3(0.0, 1.0, 0.0);
			} else {
				t_tang = vec3(sign(wn.z), 0.0, 0.0);
				t_bitang = vec3(0.0, 1.0, 0.0);
			}
			t_tang = normalize(t_tang - wn * dot(wn, t_tang));
			t_bitang = cross(wn, t_tang);

			vec2 map_uv;
			vec2 atlas_offset;
			float norm_mul;
			float ao_mul;
#if defined(TRIXEL_MODE)
			float tri_res = 18.0;
#endif

			if (is_wood) {
				bool is_tree_trunk = (length(v_local_p.xz) < 3.5 && v_local_p.y >= -0.5);
				// Quadrant (0,0): Pine Log Bark (stretched along grain for hewn planks)
				atlas_offset = vec2(0.0, 0.0);
				if (is_tree_trunk) {
					float trunk_ang = atan(v_local_p.z, v_local_p.x) * (1.0 / 6.2831853) + 0.5;
					map_uv = vec2(trunk_ang * 2.0, v_local_p.y * 0.35);
					t_tang = normalize(vec3(-v_local_p.z, 0.0, v_local_p.x));
					t_tang = normalize(t_tang - wn * dot(wn, t_tang));
					t_bitang = cross(wn, t_tang);
#if defined(TRIXEL_MODE)
					norm_mul = 1.65;
					ao_mul = 0.85;
					tri_res = 16.0;
#else
					norm_mul = 1.45;
					ao_mul = 0.78;
#endif
				} else {
					float u_timber = (abs(wn.x) > abs(wn.z)) ? v_world_p.z : v_world_p.x;
					float v_timber = (abs(wn.y) > 0.65) ? (abs(wn.x) > abs(wn.z) ? v_world_p.x : v_world_p.z) : v_world_p.y;
					map_uv = vec2(u_timber * 0.25, v_timber * 0.65);
#if defined(TRIXEL_MODE)
					norm_mul = 1.35;
					ao_mul = 0.68;
					tri_res = 20.0;
#else
					norm_mul = 1.15;
					ao_mul = 0.60;
#endif
				}
			} else if (is_stone_or_rock) {
				// Quadrant (1,0): Weathered Stone (granite-slate fractures)
				vec2 stone_side = (abs(wn.x) > abs(wn.z)) ? v_world_p.zy : v_world_p.xy;
				map_uv = ((abs(wn.y) > 0.65) ? v_world_p.xz : stone_side) * 0.35;
				atlas_offset = vec2(0.5, 0.0);
#if defined(TRIXEL_MODE)
				norm_mul = 1.55;
				ao_mul = 0.84;
				tri_res = 18.0;
#else
				norm_mul = 1.35;
				ao_mul = 0.78;
#endif
			} else {
				// Quadrant (0,1): Botanical Leaf (venation & waxy cuticle)
				vec2 leaf_side = (abs(wn.x) > abs(wn.z)) ? v_world_p.zy : v_world_p.xy;
				map_uv = ((abs(wn.y) > 0.65) ? v_world_p.xz : leaf_side) * 0.85;
				atlas_offset = vec2(0.0, 0.5);
#if defined(TRIXEL_MODE)
				norm_mul = 1.35;
				ao_mul = 0.72;
				tri_res = 14.0;
#else
				norm_mul = 1.25;
				ao_mul = 0.65;
#endif
			}

			float norm_fade = (max_m_pbr < 900.0) ? (1.0 - smoothstep(max(max_m_pbr - 8.0, 4.0), max(max_m_pbr, 5.0), dist_w)) : 1.0;
#if defined(TRIXEL_MODE)
			// Zero-derivative borderless 60-degree Trixel lookup inside 64x64 atlas (stretches to view end)
			vec4 m_data = vindigo_sample_trixel_atlas(global_models_normal_height, atlas_offset, map_uv, tri_res);
			vec2 n_xy = (m_data.ba * 2.0 - 1.0) * (norm_mul * norm_fade);
			wn = normalize(wn + t_tang * n_xy.x + t_bitang * n_xy.y);
#else
			// Single 1-Tap Custom-Mip RGBA Fetch: R=Enhanced AO, G=Roughness, B=Nx, A=Ny
			vec2 map_dx = dFdx(map_uv);
			vec2 map_dy = dFdy(map_uv);
			if (abs(map_dx.x) > 0.85) { map_dx.x = fract(map_dx.x + 0.5) - 0.5; }
			if (abs(map_dy.x) > 0.85) { map_dy.x = fract(map_dy.x + 0.5) - 0.5; }
			vec4 m_data = vindigo_sample_pbr_atlas(global_models_normal_height, atlas_offset, map_uv, map_dx, map_dy);

			// Reconstruct full 3D normal: nz = sqrt(max(0.04, 1 - nx^2 - ny^2))
			vec2 raw_nxy = m_data.ba * 2.0 - 1.0;
			float raw_nz = sqrt(max(0.04, 1.0 - dot(raw_nxy, raw_nxy)));
			vec2 n_xy = raw_nxy * norm_mul;
			vec3 pert_wn = normalize(wn * raw_nz + t_tang * n_xy.x + t_bitang * n_xy.y);
			wn = normalize(mix(wn, pert_wn, norm_fade));
#endif

			// Enhanced AO (< 0.50 darkens crevices/features; > 0.50 drives specular highlights)
			float enh_ao = m_data.r;
			float ao_darken = clamp((0.50 - enh_ao) * 2.0, 0.0, 1.0);
			col *= mix(1.0, 1.0 - ao_darken * ao_mul, norm_fade);
			pbr_cavity_ao = mix(1.0, 1.0 - ao_darken * ao_mul * 0.65, norm_fade);

			pbr_roughness = mix(0.78, m_data.g, norm_fade);
			pbr_spec_boost = clamp((enh_ao - 0.50) * 2.0, 0.0, 1.0) * norm_fade;
		}
		ROUGHNESS = mix(pbr_roughness, 0.86, snow_cap);
		pbr_spec_boost *= (1.0 - snow_cap * 0.90);
		pbr_cavity_ao = mix(pbr_cavity_ao, 1.0, snow_cap * 0.85);
		float wn_y = clamp(wn.y, -1.0, 1.0);
		float top_mask = smoothstep(0.6, 0.9, wn_y);
		float top_rain = smoothstep(-0.15, 0.72, wn_y);
		if (snow_cap > 0.01) {
			col = mix(col, vec3(0.56, 0.63, 0.72), snow_cap * 0.90);
		}
		if (base_darkness < 0.999) {
			col *= mix(base_darkness, 1.0, smoothstep(0.0, max(base_height, 0.001), v_local_p.y));
		}
		vec4 dyn_probe = vindigo_dyn_probe_world(v_world_p, rtx);
		if (global_dyn_ao_active > 0.5) {
			float base_touch = 1.0 - smoothstep(0.0, 1.35, v_local_p.y);
			col *= mix(1.0, mix(0.28, 1.0, dyn_probe.a), base_touch);
		} else if (contact_ao_strength > 0.001) {
			float cao_t = 1.0;
			if (contact_ao_mode == 0) {
				cao_t = smoothstep(0.0, 0.42, v_local_p.y);
			} else if (contact_ao_mode == 1) {
				cao_t = smoothstep(-0.98, -0.45, v_local_p.y);
			} else {
				cao_t = smoothstep(-0.45, 0.35, wn_y);
			}
			col *= mix(1.0, mix(1.0 - contact_ao_strength, 1.0, cao_t), rtx);
		}
		if (foundation_ao_strength > 0.001) {
			float foundation_ao = mix(1.0, mix(1.0 - foundation_ao_strength, 1.0, smoothstep(-0.5, -0.14, v_local_p.y)), (1.0 - top_mask) * rtx);
			col *= foundation_ao;
		}
		if (edge_ao_strength > 0.001) {
			float edge_ao = 1.0 - smoothstep(0.42, 0.50, max(abs(v_local_p.x), abs(v_local_p.z))) * edge_ao_strength;
			col *= mix(1.0, edge_ao, top_mask);
		}

		float blaze = 0.0;
		if (enable_blaze) {
			blaze = step(0.875, UV.x) * (1.0 - step(0.25, UV.y));
		}
		if (under_mildew_strength > 0.001) {
			float under_mildew = mix(0.06, 0.22, 1.0 - smoothstep(-0.45, 0.35, wn_y)) * (1.0 - blaze) * under_mildew_strength;
			col = mix(col, col * vec3(0.68, 0.70, 0.62), under_mildew);
		}

		float puddle_mask = 0.0;
		vec3 puddle_refl = vec3(0.0);
		float fresnel = 0.0;
		float film_fresnel = 0.0;
		float wet_sat = 0.0;

		if (wet > 0.01) {
			float mask_w = enable_puddles ? top_mask : top_rain;
			col *= mix(1.0, mix(1.0 - wet_side_darken, 1.0 - wet_top_darken, mask_w), wet * (1.0 - blaze * 0.45));
			wet_sat = enable_blaze ? 0.0 : (wet * 0.16);

			if (enable_puddles && top_mask > 0.1) {
				float n_p = vindigo_cloud_noise_lut(v_world_p.xz * 0.26 + vec2(-2.4, 5.1));
				float center_pool = (1.0 - smoothstep(0.32, 0.49, max(abs(v_local_p.x), abs(v_local_p.z)))) * 0.22;
				float basin = n_p * 0.78 + center_pool;
				float thresh = mix(1.02, 0.45, wet);
				puddle_mask = top_mask * smoothstep(thresh, thresh + 0.12, basin);

				if (puddle_mask > 0.01) {
					vec3 n_eff = wn;
					if (rain > 0.05 && dist2_w < 169.0) {
						vec2 rp = v_world_p.xz * 1.6;
						vec2 cell = floor(rp);
						vec2 f = fract(rp) - 0.5;
						float seed = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.54);
						float ring_t = fract(TIME * 2.0 + seed);
						float d2_r = dot(f, f);
						float inv_r = inversesqrt(max(d2_r, 0.0001));
						float len_r = d2_r * inv_r;
						float pulse = max(1.0 - abs(len_r - ring_t * 0.44) * 24.0, 0.0);
						float ring = (pulse * pulse) * (1.0 - ring_t) * rain * (1.0 - smoothstep(7.0, 13.0, dist_w));
						vec2 r_grad = f * (inv_r * ring * 0.20);
						n_eff = normalize(wn + vec3(r_grad.x, 0.0, r_grad.y));
					}
					vec3 refl = reflect(view_dir_w, n_eff);
					vec3 sky_r = vindigo_fog_tint(max(refl.y, 0.02));
					float rg = max(dot(refl, sun_dir), 0.0);
					float rg2 = rg * rg;
					float rg4 = rg2 * rg2;
					float rg8 = rg4 * rg4;
					float rg32 = rg8 * rg8 * rg8 * rg8;
					float sun_glint = (rg32 * 0.95 + rg4 * (0.20 * rtx)) * sun_glow;
					float ndotv = max(dot(n_eff, -view_dir_w), 0.05);
					float omv_p = max(1.0 - ndotv, 0.0);
					float omv_p2 = omv_p * omv_p;
					fresnel = mix(0.14, 0.92, omv_p2 * omv_p2) * puddle_mask;
					puddle_refl = sky_r * (0.90 + flash * 0.85) + vec3(1.0, 0.94, 0.80) * sun_glint;
					col *= mix(1.0, 0.52, puddle_mask);
				}

				float ndotv_f = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
				float omv_f = 1.0 - ndotv_f;
				float omv_f2 = omv_f * omv_f;
				film_fresnel = (omv_f2 * omv_f2) * wet * mix(0.18, 0.30, top_mask) * (1.0 - puddle_mask);
			}
		}

		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		float eff_sat_day = saturation_day + wet_sat;
		if (pickup_glow && highlight_mode == 2) {
			eff_sat_day += 0.35;
			col *= mix(vec3(1.32, 1.30, 1.18), vec3(1.24, 1.06, 0.84), v_is_fruit);
			luma = dot(col, vec3(0.299, 0.587, 0.114));
		}
		col = mix(vec3(luma), col, mix(eff_sat_day, saturation_night, night));

		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
		vec3 n = NORMAL;
		float omv = clamp(1.0 - max(dot(n, VIEW), 0.0), 0.0, 1.0);
		float fres3 = omv * omv * omv;

		vec3 glow_em = vec3(0.0);
		if (pickup_glow) {
			if (highlight_mode == 0) {
				float pulse = sin(TIME * glow_speed) * 0.5 + 0.5;
				float night_boost = mix(1.0, 2.5, night);
				float halo_k = fres3 * mix(0.60, 1.45, night) * rtx;
				glow_em = col * (pulse * glow_intensity * (night_boost + halo_k));
			} else if (highlight_mode == 1) {
				col *= 1.14;
				vec3 rim_col = mix(vec3(0.98, 0.96, 0.82), vec3(0.76, 0.92, 1.0), night);
				glow_em = (col * 0.14 + rim_col * (fres3 * mix(0.72, 1.25, night))) * (0.65 + glow_intensity);
			} else if (highlight_mode == 2) {
				vec3 top_col = mix(col, vec3(1.0, 0.96, 0.84), 0.35);
				glow_em = top_col * (top_mask * mix(0.26, 0.42, night) + 0.08 * mix(1.0, 1.8, night));
			} else if (highlight_mode == 3) {
				float prox = 1.0 - smoothstep(4.5, 8.5, dist_w);
				if (prox > 0.01) {
					float wave = sin(TIME * glow_speed * 1.1 + v_world_p.x * 0.65 + v_world_p.z * 0.65) * 0.5 + 0.5;
					float glint = pow(wave, 3.0);
					vec3 glint_col = mix(vec3(1.0, 0.95, 0.78), vec3(0.82, 0.95, 1.0), night);
					glow_em = glint_col * (prox * (fres3 * 0.55 + top_mask * 0.25) * (0.45 + 0.85 * glint));
				}
			} else if (highlight_mode == 5) {
				float prox = 1.0 - smoothstep(1.8, 3.5, dist_w);
				if (prox > 0.001) {
					float pulse = sin(TIME * (glow_speed * 1.75)) * 0.5 + 0.5;
					float night_boost = mix(1.15, 2.5, night);
					float halo_k = fres3 * mix(0.60, 1.45, night) * rtx;
					glow_em = col * (pulse * glow_intensity * (night_boost + halo_k) * prox);
				}
			}
		}

		float up = wn_y * 0.5 + 0.5;
		float openness = (global_dyn_ao_active > 0.5) ? dyn_probe.a : 1.0;
		float gi_sky = mix(1.0, mix(0.74, 1.24, openness), rtx);
		vec3 gi_bounce_col = mix(vec3(0.32, 0.42, 0.58), vec3(0.46, 0.54, 0.66), smoothstep(0.35, 0.95, openness));
		float gi_ind = mix(1.0, mix(0.55, 1.38, openness), rtx);

		mediump vec3 sh_amb = vindigo_eval_sh(wn);
		vec3 sky_bounce = sh_amb * (sky_fill * (0.40 + 0.74 * up) * gi_sky + shade_floor * 1.12) * pbr_cavity_ao;
		// Atmospheric aerial perspective: distant shadows get tinted with cool sky Rayleigh scatter
		float aerial_k = smoothstep(14.0, 52.0, dist_w) * 0.36 * (1.0 - night * 0.5);
		sky_bounce = mix(sky_bounce, sky_bounce * vec3(0.84, 0.96, 1.28) + global_sky_top_color.rgb * (aerial_k * 0.14), aerial_k);
		float bounce_n = clamp(0.78 - 0.60 * wn_y, 0.16, 1.0);
		vec3 ground_bounce = mix(vec3(0.34, 0.42, 0.54), gi_bounce_col, rtx) * sun_glow * bounce_n * (0.38 * rtx * gi_ind) * (1.0 - overcast * 0.55) * pbr_cavity_ao;
		vec3 bolt_fill = vec3(0.62, 0.74, 0.95) * (flash * 0.25 * (0.4 + 0.6 * up));
		vec3 flash_gi = (dist2_w < 324.0) ? vindigo_flashlight_gi(v_world_p, rtx) * (1.0 + blaze * 2.2) : vec3(0.0);
		vec3 dyn_l = vindigo_eval_dyn_l(dyn_probe.rgb, v_world_p, wn, rtx);
		// Dappled canopy sun spots filtering through upper branches (0 extra texture reads)
		vec3 sun_spots = vec3(0.0);
		if (rtx > 0.04 && sun_glow > 0.04 && overcast < 0.88) {
			float spot_k = smoothstep(0.35, 0.85, gi_sky) * smoothstep(0.04, 0.34, sun_glow) * (1.0 - overcast * 0.85) * (0.35 + 0.65 * up);
			sun_spots = global_sun_color.rgb * (max(global_sun_color.a, 0.45) * spot_k * 0.55 * rtx);
		}
		// Backlit forward-scattering translucency rim for leaves & pine canopies (masked under snow cap)
		float fwd_scatter = 0.0;
		if (col.g > col.r * 1.02 && col.g > col.b * 1.02 && snow_cap < 0.65) {
			float view_dot_sun = max(-dot(view_dir_w, sun_dir), 0.0);
			float vds2 = view_dot_sun * view_dot_sun;
			fwd_scatter = vds2 * view_dot_sun * sun_glow * (1.0 - overcast * 0.75) * 0.40 * (1.0 - snow_cap);
		}
		vec3 fwd_glow = fwd_scatter * vec3(1.05, 1.12, 0.65) * col;
		vec3 sss_glow = enable_sss ? (col * vec3(1.05, 1.12, 0.75) * (v_sss * (1.0 - snow_cap * 0.7) * mix(1.0, mix(0.35, 1.15, openness), rtx))) : vec3(0.0);
		sss_glow += fwd_glow;
		float moon_sheen = blaze * night * 0.08;

		vec3 wet_film = vec3(0.0);
		if (enable_wet_film) {
			if (enable_puddles) {
				wet_film = (global_ambient_color.rgb * 1.15 + vec3(0.62, 0.74, 0.95) * flash) * film_fresnel;
			} else if (wet > 0.02) {
				vec3 up_v = VIEW_MATRIX[1].xyz;
				vec3 sun_v = v_sun_view;
				vec3 refl_v = reflect(-VIEW, n);
				float refl_y = clamp(dot(refl_v, up_v), 0.0, 1.0);
				vec3 sky_refl = mix(global_fog_color.rgb, global_sky_top_color.rgb, clamp(refl_y * 1.15, 0.0, 1.0));
				float r_sun = max(dot(refl_v, sun_v), 0.0);
				float rs2 = r_sun * r_sun;
				float rs4 = rs2 * rs2;
				float rs16 = rs4 * rs4 * rs4 * rs4;
				float wet_spec = (rs16 * 0.60 + rs4 * (0.15 * rtx)) * sun_glow * wet * top_rain;
				float rim_k = fres3 * mix(0.04, 0.14 + 0.30 * top_rain, wet) * rtx;
				vec3 rim_color = mix(sky_refl * (1.20 + flash * 0.7), vec3(0.76, 0.86, 1.0), clamp(flash, 0.0, 1.0));
				wet_film = rim_color * rim_k + vec3(1.0, 0.94, 0.80) * wet_spec;
			} else if (rtx > 0.02) {
				wet_film = global_ambient_color.rgb * (fres3 * 0.04 * rtx);
			}
		}

		vec3 pbr_spec_glow = vec3(0.0);
		if (pbr_spec_boost > 0.01 && sun_glow > 0.02) {
			vec3 h_dry = normalize(sun_dir - view_dir_w);
			float ndh_dry = max(dot(wn, h_dry), 0.0);
#if defined(TRIXEL_MODE)
			float ndh2 = ndh_dry * ndh_dry;
			float dry_glint = (ndh2 * ndh2) * (1.0 - pbr_roughness * 0.68) * pbr_spec_boost * sun_glow * max(dot(wn, sun_dir), 0.0);
#else
			float spec_pow = clamp(2.0 / max(pbr_roughness * pbr_roughness, 0.04) - 2.0, 6.0, 96.0);
			float dry_glint = pow(ndh_dry, spec_pow) * (1.0 - pbr_roughness * 0.72) * pbr_spec_boost * sun_glow * max(dot(wn, sun_dir), 0.0);
#endif
			pbr_spec_glow = global_sun_color.rgb * (max(global_sun_color.a, 0.45) * dry_glint * 0.62);
		}

		vec3 col_final = col * (1.0 - fresnel * 0.55);
		vec3 em_base = glow_em + col * (sky_bounce + ground_bounce + bolt_fill + flash_gi + dyn_l + sun_spots + vec3(moon_sheen)) + sss_glow + puddle_refl * fresnel + wet_film + pbr_spec_glow;
		em_base = em_base / (1.0 + em_base * (0.28 * rtx));

		vec3 fc = v_fog.rgb;
		float omf = 1.0 - fa;

		float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
		vec3 alb_out = col_final * omf;
		vec3 em_out = em_base * omf + fc * fa;
		ALBEDO = max(alb_out + vec3(d_noise * omf * vindigo_dither_amp(alb_out)), vec3(0.0));
		EMISSION = max(em_out + vec3(d_noise * vindigo_dither_amp(em_out)), vec3(0.0));
	}
}

void light() {
	float atten = ATTENUATION;
	if (atten > 0.005 && v_view_depth < max(global_fog_color.a, 1.0) && v_fog.a < 0.996) {
		float wrap = dot(NORMAL, LIGHT) * 0.5 + 0.5;
		wrap *= wrap;
		if (LIGHT_IS_DIRECTIONAL) {
			float day = clamp(1.0 - global_ambient_color.a, 0.0, 1.0);
			if (cloud_shadow_strength > 0.001 && day > 0.01) {
				atten *= vindigo_cloud_shadow_lut(v_cloud_uv, day, cloud_shadow_strength, cloud_shadow_coverage);
			}
		}
		vec3 spec = vec3(0.0);
		float wet_rtx = enable_wet_film ? clamp(global_weather.g, 0.0, 1.0) * clamp(global_rtx_strength, 0.0, 1.0) : 0.0;
		float dry_spec_w = clamp((0.82 - ROUGHNESS) * 1.45, 0.0, 1.0);
		if (LIGHT_IS_DIRECTIONAL && atten > 0.005 && (wet_rtx > 0.05 || dry_spec_w > 0.02)) {
			vec3 h = LIGHT + VIEW;
			float h2 = dot(h, h);
			if (h2 > 0.0001) {
				float ndh = max(dot(NORMAL, h), 0.0) * inversesqrt(h2);
				float n2 = ndh * ndh;
				float n4 = n2 * n2;
				float n8 = n4 * n4;
				float n16 = n8 * n8;
				float n32 = n16 * n16;
				float wet_s = (wet_rtx > 0.05) ? (mix(n16, n32, wet_rtx) * wet_rtx * 0.48) : 0.0;
				float dry_s = mix(n8, n32, dry_spec_w) * dry_spec_w * 0.28;
				spec = vec3(max(wet_s, dry_s));
			}
		}
		DIFFUSE_LIGHT += LIGHT_COLOR * atten * (vec3(wrap) + spec) / PI;
	}
}

