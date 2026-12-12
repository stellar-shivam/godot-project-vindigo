#include "res://shaders/inc/vindigo_env.gdshaderinc"

// Pick the Taiga Snow swatch from the master palette texture (bx=4 -> #dce6f2).
uniform vec2 palette_uv = vec2(0.2813, 0.5);

group_uniforms look;
uniform float saturation_day : hint_range(0.5, 1.6) = 1.05;
uniform float saturation_night : hint_range(0.2, 1.2) = 0.6;
uniform float sky_fill : hint_range(0.0, 1.0) = 0.5;
uniform float shade_floor : hint_range(0.0, 1.0) = 0.15;
uniform float macro_variation : hint_range(0.0, 1.0) = 0.5;
uniform float dapple_strength : hint_range(0.0, 1.0) = 0.3;
group_uniforms;

group_uniforms cloud_shadows;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.62;
uniform float cloud_shadow_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_shadow_scale : hint_range(0.2, 3.0) = 1.0;
uniform float cloud_shadow_speed = 0.355;
group_uniforms;

group_uniforms mist;
uniform float mist_strength : hint_range(0.0, 1.0) = 0.5;
uniform float mist_top_y = 2.0;
uniform float mist_depth = 3.0;
uniform float mist_patchiness : hint_range(0.0, 1.0) = 0.4;
group_uniforms;

group_uniforms world_map;
// Packed linear world map (R=painted dirt path, G=trampled verge/wear, B=baked soil/pebble grit, A=proximity AO).
uniform sampler2D world_map : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform vec2 world_map_min = vec2(-160.0, -160.0);
uniform vec2 world_map_inv_size = vec2(0.0026041667, 0.0026041667);
uniform float ao_strength : hint_range(0.0, 1.0) = 0.92;
uniform float ao_emission_weight : hint_range(0.0, 1.0) = 0.88;
uniform vec3 ao_shadow_tint = vec3(0.30, 0.43, 0.65);
uniform float dirt_path_strength : hint_range(0.0, 1.0) = 1.0;
uniform vec3 dirt_tint : source_color = vec3(0.24, 0.22, 0.21);
uniform float verge_wear_strength : hint_range(0.0, 1.0) = 0.78;
uniform vec3 verge_tint : source_color = vec3(0.46, 0.52, 0.60);
uniform float dirt_grain_contrast : hint_range(0.0, 1.0) = 0.42;
group_uniforms;

group_uniforms slope_stone;
uniform float stone_slope_threshold : hint_range(0.3, 0.9) = 0.74;
uniform float stone_slope_feather : hint_range(0.04, 0.35) = 0.14;
uniform vec3 stone_tint : source_color = vec3(0.24, 0.26, 0.30);
uniform vec3 stone_crevice_tint : source_color = vec3(0.12, 0.14, 0.17);
uniform float stone_noise_scale : hint_range(0.05, 1.0) = 0.22;
group_uniforms;

varying vec3 world_pos;
varying vec4 v_uvs; // xy = v_world_uv, zw = v_gi_uv
varying vec2 v_cloud_uv;
varying vec3 v_wn;
varying flat vec3 v_col_base;
varying float v_view_depth;

// Smooth signal & affine varyings (hardware-interpolated linearly across triangle surfaces):
varying float v_mist_patch;
varying vec2 v_cloud_uv_warped;
varying vec4 v_dirt_uv;   // xy = tr_n1 scaled UV, zw = tr_n2 scaled UV
varying vec2 v_shaft_uv;  // xy = shaft_n scaled UV
#if defined(TERRAIN_WET)
varying vec4 v_puddle_uv; // xy = n_fine scaled UV, zw = n_macro scaled UV
#endif

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 cam_rel_v = world_pos - MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	v_view_depth = length(cam_rel_v);

	vec2 w_uv = (world_pos.xz - world_map_min) * world_map_inv_size;
	vec2 gi_uv = clamp((world_pos.xz - global_gi_bounds.xy) * global_gi_bounds.zw, vec2(0.002), vec2(0.998));
	v_uvs = vec4(w_uv, gi_uv);

	vec3 base_col = textureLod(global_albedo_texture, palette_uv, 0.0).rgb;
	v_col_base = base_col;

	float wlen2 = dot(global_wind.rg, global_wind.rg);
	vec2 wdir = (wlen2 > 0.01) ? (global_wind.rg * inversesqrt(wlen2)) : vec2(0.86, 0.51);
	vec2 cloud_move = (global_cloud_uv.w > 0.5) ? (global_cloud_uv.xy * 1.8) : (wdir * (TIME * cloud_shadow_speed * 0.32));
	v_cloud_uv = (world_pos.xz + vec2(12.0, -10.0)) * (0.026 * cloud_shadow_scale) + cloud_move;

	// Phase 2: Pre-warp cloud UV in vertex (166m wavelength -> free linear interpolation, eliminates per-pixel sin())
	vec2 c_warp = 0.35 * sin(v_cloud_uv.yx * 1.45 + 0.6);
	v_cloud_uv_warped = (v_cloud_uv + c_warp) * 0.015625;

	// Phase 2: Smooth mist patchiness in vertex (52m wavelength -> eliminates per-pixel sin() and cos())
	v_mist_patch = sin(world_pos.x * 0.12) * cos(world_pos.z * 0.12) * 0.5 + 0.5;

	// Affine noise UVs pre-multiplied by 0.015625 for 1-op textureLod in fragment()
	v_dirt_uv.xy = (world_pos.xz * 0.22 + vec2(4.7, -8.3)) * 0.015625;
	v_dirt_uv.zw = (world_pos.xz * 0.85 + vec2(-11.2, 3.1)) * 0.015625;
	v_shaft_uv = (world_pos.xz * 0.24 + global_sun_dir.xz * 2.5) * 0.015625;
#if defined(TERRAIN_WET)
	v_puddle_uv.xy = (world_pos.xz * 0.16 + vec2(3.1, -7.4)) * 0.015625;
	v_puddle_uv.zw = (world_pos.xz * 0.055 + vec2(-9.2, 4.7)) * 0.015625;
#endif
}

void fragment() {
	float night = global_ambient_color.a;
	float rain = global_weather.r;
	float overcast = global_weather.a;
	float flash = max(global_wind.a, 0.0);
	vec3 sun_dir = global_sun_dir.rgb;
	float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);

#if defined(TERRAIN_LITE)
	const float rtx = 0.0;
#else
	float rtx = global_rtx_strength;
#endif

#if defined(TERRAIN_WET)
	float wet = global_wet_rtx;
#else
	const float wet = 0.0;
#endif

	vec3 view_rel = world_pos - INV_VIEW_MATRIX[3].xyz;
	float dist_w = v_view_depth;
	float inv_dw = 1.0 / max(dist_w, 0.0001);
	vec3 view_dir_w = view_rel * inv_dw;
	float dist2_w = dist_w * dist_w;

	float fa = vindigo_fog_amount_fast(dist_w, v_mist_patch, world_pos.y, night, mist_strength, mist_top_y, mist_depth, mist_patchiness);
	if (fa >= 0.998) {
		vec3 fc_early = vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash);
		float d_early = vindigo_ign_noise(FRAGCOORD.xy);
		ALBEDO = vec3(0.0);
		EMISSION = max(fc_early + vec3(d_early * vindigo_dither_amp(fc_early)), vec3(0.0));
		ROUGHNESS = 1.0;
	} else {
		mediump vec3 col = v_col_base;

		// Single 4-channel texture read: R=dirt path, G=trampled verge, B=soil/pebble grit, A=proximity AO
		vec4 wm = texture(world_map, v_uvs.xy);
		float eff_dirt = 0.0;
		float eff_verge = 0.0;
		if (wm.r > 0.002 || wm.g > 0.002) {
			float tr_n1 = textureLod(global_cloud_noise, v_dirt_uv.xy, 0.0).r;
			float tr_n2 = (dist_w < 25.0) ? textureLod(global_cloud_noise, v_dirt_uv.zw, 0.0).r : tr_n1;
			float trail_patch = tr_n1 * 0.65 + tr_n2 * 0.35;
			// Solid dirt path visibility: uses smoothstep threshold so dirt stays vibrant and never fades into pure grass
			eff_dirt = clamp(smoothstep(0.015, 0.42, wm.r) * mix(0.82, 1.18, trail_patch), 0.0, 1.0);
			eff_verge = clamp(smoothstep(0.03, 0.38, wm.g) * mix(0.80, 1.20, tr_n1) + (wm.r - eff_dirt) * 0.45, 0.0, 1.0);
			float soil_grain = mix(1.0 - dirt_grain_contrast * 0.45, 1.0 + dirt_grain_contrast * 0.35, wm.b);
			mediump vec3 faded_dirt = mix(dirt_tint, verge_tint * 1.15, (1.0 - eff_dirt) * 0.35 + (1.0 - tr_n2) * 0.18);
			col = mix(col, verge_tint * soil_grain, eff_verge * verge_wear_strength);
			col = mix(col, faded_dirt * soil_grain, eff_dirt * dirt_path_strength);
		}

		// Procedural Stone/Rock Variant at extreme terrain angles (steep slopes, crags & cliffs)
		float slope_factor = 1.0 - clamp(v_wn.y, 0.0, 1.0);
		float stone_mask = smoothstep(1.0 - stone_slope_threshold, 1.0 - (stone_slope_threshold - stone_slope_feather), slope_factor);
		stone_mask *= (1.0 - eff_dirt * 0.75);
		if (stone_mask > 0.002) {
			float r_noise = textureLod(global_cloud_noise, world_pos.xz * stone_noise_scale + vec2(world_pos.y * 0.15), 0.0).r;
			mediump vec3 rock_crag = mix(stone_crevice_tint, stone_tint, r_noise * 0.75 + 0.25);
			col = mix(col, rock_crag, stone_mask);
		}

		vec3 wn = v_wn;
		float snow_mask = clamp((1.0 - stone_mask) * (1.0 - eff_dirt * 0.92), 0.0, 1.0);
		float wet_smooth = clamp(wet * 1.35, 0.0, 1.0);
		float pbr_roughness = mix(0.85, 0.68, snow_mask);
		float pbr_spec_boost = snow_mask * 0.16;
		// 1-Tap Atlas Normal, Roughness & Enhanced AO:
		// Smooth broad snow-drift grain on open snow, crisp granite crags on steep rock slopes
		float normal_vis = mix(0.24, 0.0, smoothstep(0.02, 0.35, eff_dirt));
		normal_vis = max(normal_vis, stone_mask * 0.85);
#if !defined(TRIXEL_MODE)
		vec2 wp_dx = dFdx(world_pos.xz);
		vec2 wp_dy = dFdy(world_pos.xz);
#endif
		float pbr_cavity_ao = 1.0;
		float max_t_pbr = (global_tmu_opt.z > 0.5) ? global_tmu_opt.z : 999.0;
		if (global_normal_mapping_active > 0.5 && normal_vis > 0.005 && dist_w < max_t_pbr) {
			float is_stone_flag = step(0.45, stone_mask);
			vec2 t_atlas_offset = (stone_mask >= 0.45) ? vec2(0.5, 0.0) : vec2(0.5, 0.5);
			float dist_fade = (max_t_pbr < 900.0) ? (1.0 - smoothstep(max(max_t_pbr - 5.0, 0.5), max_t_pbr, dist_w)) : 1.0;
			float norm_blend = normal_vis * (1.0 - wet_smooth * 0.95) * dist_fade;
#if defined(TRIXEL_MODE)
			float p_scale = mix(0.18, 0.35, is_stone_flag);
			vec2 p_uv = world_pos.xz * p_scale;
			vec4 p_data = vindigo_sample_trixel_atlas(global_terrain_normal_height, t_atlas_offset, p_uv, mix(15.0, 16.0, is_stone_flag));
			vec2 norm_xy = (p_data.ba * 2.0 - 1.0) * (mix(1.15, 1.55, is_stone_flag) * norm_blend);
			wn = normalize(wn + vec3(norm_xy.x, 0.0, norm_xy.y));
			float ao_weight = mix(0.26, 0.72, stone_mask);
#else
			float p_scale = mix(0.16, 0.35, is_stone_flag);
			vec2 p_uv = world_pos.xz * p_scale;
			vec4 p_data = vindigo_sample_pbr_atlas(global_terrain_normal_height, t_atlas_offset, p_uv, wp_dx * p_scale, wp_dy * p_scale);
			vec2 raw_nxy = p_data.ba * 2.0 - 1.0;
			float raw_nz = sqrt(max(0.04, 1.0 - dot(raw_nxy, raw_nxy)));
			vec2 norm_xy = raw_nxy * (mix(0.85, 1.35, is_stone_flag) * normal_vis) * (1.0 - wet_smooth * 0.95);
			vec3 pert_wn = normalize(vec3(wn.x + norm_xy.x, wn.y * raw_nz, wn.z + norm_xy.y));
			wn = normalize(mix(wn, pert_wn, norm_blend));
			float ao_weight = mix(0.14, 0.62, stone_mask);
#endif

			// Subtle crevice shading on snow drifts vs deep crevices on exposed granite crags
			float enh_ao = p_data.r;
			float ao_darken = clamp((0.50 - enh_ao) * 2.0, 0.0, 1.0);
			col *= mix(1.0, 1.0 - ao_darken * ao_weight, norm_blend);
			pbr_cavity_ao = mix(1.0, 1.0 - ao_darken * mix(0.18, 0.48, stone_mask), norm_blend);

			pbr_roughness = mix(pbr_roughness, mix(0.66, p_data.g, stone_mask), norm_blend);
			pbr_spec_boost = max(pbr_spec_boost, clamp((enh_ao - 0.50) * 2.0, 0.0, 1.0) * norm_blend);
		}
		// Campfire snow melting zone (0 extra textures, organic thawed soil + wet slush ring)
		float melt_k = 0.0;
		float slush_k = 0.0;
		float fire_r = global_campfire_melt.w;
		if (fire_r > 0.05 && stone_mask < 0.85) {
			vec2 fd = world_pos.xz - global_campfire_melt.xz;
			if (dot(fd, fd) < fire_r * fire_r) {
				float wobble = sin(world_pos.x * 2.1 + cos(world_pos.z * 1.9)) * 0.32 + cos(world_pos.z * 3.1 - world_pos.x * 1.7) * 0.14;
				float fdist = length(fd) + wobble;
				melt_k = (1.0 - smoothstep(fire_r * 0.44, fire_r * 0.84, fdist)) * (1.0 - stone_mask);
				slush_k = (1.0 - smoothstep(fire_r * 0.72, fire_r, fdist)) * (1.0 - melt_k) * (1.0 - stone_mask);
			}
		}

		// Prevent midday snow albedo from clipping at 1.0 so 3D uneven drifts show crisp blue troughs & bright sunlit crests
		float eff_snow_vis = snow_mask * (1.0 - melt_k);
		col *= mix(1.0, 0.58, eff_snow_vis);
		col *= mix(vec3(1.0), mix(vec3(0.72, 0.82, 0.98), vec3(1.02, 1.03, 1.05), smoothstep(0.84, 0.99, wn.y)), eff_snow_vis);

		if (slush_k > 0.01) {
			col = mix(col, vec3(0.32, 0.37, 0.44), slush_k * 0.78);
			pbr_roughness = mix(pbr_roughness, 0.28, slush_k * 0.75);
		}
		if (melt_k > 0.01) {
			mediump vec3 thawed_soil = mix(vec3(0.11, 0.09, 0.08), vec3(0.18, 0.14, 0.11), wm.b);
			col = mix(col, thawed_soil, melt_k);
			pbr_roughness = mix(pbr_roughness, 0.22, melt_k);
			pbr_spec_boost = mix(pbr_spec_boost, 0.35, melt_k);
		}

		// Snow Footprints (192x192 toroidal RGB8 mask: RG = rim normal XY, B = pressed sole depth)
		float fp_depth = 0.0;
		if (dist_w < 8.5 && eff_snow_vis > 0.15) {
			vec2 rel_fp = (world_pos.xz - global_snow_trail_bounds.xy) * global_snow_trail_bounds.zw;
			vec2 fp_edge = smoothstep(vec2(0.03), vec2(0.11), rel_fp) * (1.0 - smoothstep(vec2(0.89), vec2(0.97), rel_fp));
			float fp_w = fp_edge.x * fp_edge.y;
			if (fp_w > 0.005) {
				vec4 fp = textureLod(global_snow_trail_map, world_pos.xz * global_snow_trail_bounds.zw, 0.0);
				fp_depth = clamp(fp.b * fp_w * eff_snow_vis, 0.0, 1.0);
				if (fp_depth > 0.02) {
					vec2 fp_nxy = fp.rg * 2.0 - 1.0;
					wn = normalize(wn + vec3(fp_nxy.x, 0.0, fp_nxy.y) * (1.35 * fp_depth));
					col = mix(col, col * vec3(0.32, 0.44, 0.72), clamp(fp_depth * 1.15, 0.0, 0.90));
					pbr_roughness = mix(pbr_roughness, 0.36, fp_depth);
				}
			}
		}
		snow_mask = eff_snow_vis;
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
		float wn_y = wn.y;

#if defined(TERRAIN_WET)
		float puddle_mask = 0.0;
		vec3 terrain_refl = vec3(0.0);
		float fresnel = 0.0;
		float film_fresnel = 0.0;

		if (wet > 0.01) {
			// Entire terrain darkens from soaking
			float soak = wet * (0.45 + 0.35 * eff_dirt + 0.20 * eff_verge);
			col *= mix(1.0, 0.60, soak);

			// Puddle basins in flatter terrain
			float flat_mask = smoothstep(0.72, 0.88, wn_y);
			float n_fine = textureLod(global_cloud_noise, v_puddle_uv.xy, 0.0).r;
			float n_macro = textureLod(global_cloud_noise, v_puddle_uv.zw, 0.0).r;
			float basin = n_fine * 0.62 + n_macro * 0.30 + eff_dirt * 0.20 + eff_verge * 0.12 + (1.0 - wm.a) * 0.08 - wm.b * 0.08;
			float thresh = mix(1.02, 0.45, wet);
			puddle_mask = flat_mask * smoothstep(thresh, thresh + 0.06, basin);

			// Surface normal for reflections: puddles get raindrop ripples; entire terrain uses smoothed normal
			vec3 n_eff = wn;
#if !defined(TERRAIN_LITE)
			if (puddle_mask > 0.01 && rain > 0.05 && dist2_w < 169.0) {
				vec2 rp = world_pos.xz * 1.45;
				vec2 cell = floor(rp);
				vec2 f = fract(rp) - 0.5;
				vec3 hash_p = fract(vec3(cell.xyx) * 0.1031);
				hash_p += dot(hash_p, hash_p.yzx + 33.33);
				float seed = fract((hash_p.x + hash_p.y) * hash_p.z);
				float ring_t = fract(TIME * 1.9 + seed);
				float d2_r = dot(f, f);
				float inv_r = inversesqrt(max(d2_r, 0.0001));
				float len_r = d2_r * inv_r;
				float pulse = max(1.0 - abs(len_r - ring_t * 0.44) * 24.0, 0.0);
				float ring = (pulse * pulse) * (1.0 - ring_t) * rain * (1.0 - smoothstep(7.0, 13.0, dist_w));
				vec2 r_grad = f * (inv_r * ring * 0.18);
				n_eff = normalize(wn + vec3(r_grad.x, 0.0, r_grad.y));
			}
#endif

			// Full terrain reflection calculation (reflects sky, clouds, sun glint, lightning)
			vec3 refl = reflect(view_dir_w, n_eff);
			float ry_p = max(refl.y, 0.02);
			vec3 sky_r = vindigo_fog_tint(ry_p);
			if (dist2_w < 784.0) {
				vec2 cuv_r = refl.xz / (ry_p + 0.24) * 2.2 + global_cloud_uv.xy * 1.1;
				float c_val = vindigo_cloud_noise_lut(cuv_r * 1.35 + vec2(3.1, -2.7));
				float c_edge = mix(0.74, 0.28, mix(0.45, 0.88, overcast));
				float c_mask = smoothstep(c_edge, c_edge + 0.14, c_val) * smoothstep(0.02, 0.22, ry_p);
				vec3 c_day = mix(global_ambient_color.rgb * 1.45, vec3(0.95, 0.96, 1.0), smoothstep(c_edge, c_edge + 0.22, c_val)) * mix(1.0, 0.52, overcast);
				vec3 c_night = mix(global_fog_color.rgb * 0.9, vec3(0.14, 0.18, 0.26), overcast * 0.5);
				sky_r = mix(sky_r, mix(c_day, c_night, night), c_mask * 0.72 * rtx);
			}
			float refl_occ = 0.0;
			if (dist2_w < 576.0 && rtx > 0.05) {
				vec4 baked_refl = vindigo_baked_reflection(world_pos, refl, sun_glow, flash, overcast, rtx);
				refl_occ = clamp(baked_refl.a * 0.96, 0.0, 0.96);
				sky_r = mix(sky_r, baked_refl.rgb, refl_occ);
			}
			float rg = max(dot(refl, sun_dir), 0.0);
			float rg2 = rg * rg;
			float rg4 = rg2 * rg2;
			float rg8 = rg4 * rg4;
			float rg16 = rg8 * rg8;
			float rg32 = rg16 * rg16;
			float sun_glint = (rg32 * 0.95 + rg4 * (0.20 * rtx)) * sun_glow * (1.0 - refl_occ * 0.85);
			float ndotv = max(dot(n_eff, -view_dir_w), 0.05);
			float omv_p = max(1.0 - ndotv, 0.0);
			float omv_p2 = omv_p * omv_p;

			// Wet film across entire terrain + extra deep mirror in puddles
			float fres_puddle = mix(0.26, 0.94, omv_p2 * omv_p * sqrt(omv_p));
			float fres_film = mix(0.10, 0.55, omv_p2 * omv_p) * wet * (0.55 + 0.45 * smoothstep(0.20, 0.85, wn_y));
			fresnel = mix(fres_film, fres_puddle, puddle_mask);

			terrain_refl = sky_r * (1.05 + flash * 0.85) + vec3(1.0, 0.94, 0.80) * sun_glint;
			col *= mix(1.0, 0.52, puddle_mask);

			// Continuous thin-film damp sheen across slopes and soil
			float ndotv_f = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
			float omv_f = 1.0 - ndotv_f;
			float omv_f2 = omv_f * omv_f;
			film_fresnel = (omv_f2 * omv_f2) * wet * (0.16 + 0.22 * smoothstep(0.30, 0.92, wn_y));
		}
#else
		// DRY variant: register-free path with zero puddle ALU/bandwidth overhead
		const float puddle_mask = 0.0;
		const vec3 terrain_refl = vec3(0.0);
		const float fresnel = 0.0;
		const float film_fresnel = 0.0;
#endif

		float sat_boost = wet * 0.16;
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(luma), col, mix(saturation_day + sat_boost, saturation_night, night));

		// Soft broad AO + crisp dark contact shadow core right where trunks, rocks, and props meet soil
		vec4 dyn_probe = vindigo_dyn_probe_world(world_pos, rtx);
		float ao_occ = 0.0;
		float core_occ = 0.0;
		float contact_k = 1.0;
		if (global_dyn_ao_active > 0.5) {
			float far_wm = smoothstep(48.0, 88.0, dist_w);
			float dyn_ao = min(dyn_probe.a, mix(wm.a, 1.0, 0.38 * (1.0 - far_wm)));
			ao_occ = clamp((1.0 - dyn_ao) * 1.15 * ao_strength, 0.0, 1.0);
			core_occ = max((0.68 - dyn_ao) * 2.2, 0.0);
#if !defined(TERRAIN_LITE)
			contact_k = 1.0 - (core_occ * core_occ) * 0.65 * max(rtx, 0.35);
			float foot_d2 = dot(view_rel.xz, view_rel.xz);
			if (foot_d2 < 3.24 && view_rel.y < -0.75) {
				contact_k *= 1.0 - (1.0 - smoothstep(0.10, 1.35, foot_d2)) * 0.26 * max(rtx, 0.35);
			}
#endif
		} else {
			ao_occ = clamp((1.0 - wm.a) * 1.35 * ao_strength, 0.0, 1.0);
			core_occ = max((0.55 - wm.a) * 2.22, 0.0);
#if !defined(TERRAIN_LITE)
			if (rtx > 0.02) {
				contact_k = 1.0 - (core_occ * core_occ) * 0.65 * rtx;
				float foot_d2 = dot(view_rel.xz, view_rel.xz);
				if (foot_d2 < 3.24 && view_rel.y < -0.75) {
					contact_k *= 1.0 - (1.0 - smoothstep(0.10, 1.35, foot_d2)) * 0.26 * rtx;
				}
			}
#endif
		}
		vec3 ao_mult = mix(vec3(1.0), ao_shadow_tint, ao_occ * (0.65 + 0.35 * ao_occ)) * contact_k;
		vec3 col_ao = col * ao_mult * (1.0 - fresnel * 0.55);

		// Boosted two-hemisphere GI bounce using zero-extra-tap dyn_probe.a openness
		float up = wn_y * 0.5 + 0.5;
		vec3 ao_emiss = mix(vec3(1.0), ao_mult, ao_emission_weight);
		float openness = (global_dyn_ao_active > 0.5) ? dyn_probe.a : 1.0;
		float gi_sky = mix(1.0, mix(0.76, 1.22, openness), rtx);
		vec3 gi_bounce_col = mix(vec3(0.32, 0.42, 0.58), vec3(0.46, 0.54, 0.66), smoothstep(0.35, 0.95, openness) * (1.0 - eff_dirt * 0.35));
		float gi_ind = mix(1.0, mix(0.55, 1.35, openness), rtx);

		// Phase 2: Single independent cloud shadow evaluation using vertex-warped UV
		float day = clamp(1.0 - night, 0.0, 1.0);
		float cl_pass = 1.0;
		if (cloud_shadow_strength > 0.001 && day > 0.01) {
			float n = textureLod(global_cloud_noise, v_cloud_uv_warped, 0.0).r;
			float cov = mix(cloud_shadow_coverage, 0.86, overcast);
			float edge = 0.72 - cov * 0.38;
			cl_pass = 1.0 - smoothstep(edge, edge + 0.20, n) * cloud_shadow_strength * day;
		}
		ROUGHNESS = cl_pass;

		vec3 sun_spots = vec3(0.0);
#if !defined(TERRAIN_LITE)
		if (rtx > 0.05 && sun_glow > 0.04 && overcast < 0.88) {
			float gap = smoothstep(0.30, 0.86, openness);
			float shaft_n = textureLod(global_cloud_noise, v_shaft_uv, 0.0).r;
			float glow_env = smoothstep(0.04, 0.34, sun_glow);
			float spot_k = gap * cl_pass * smoothstep(0.24, 0.68, shaft_n) * glow_env * (1.0 - overcast * 0.85) * smoothstep(0.15, 0.75, wn_y);
			sun_spots = global_sun_color.rgb * (max(global_sun_color.a, 0.45) * spot_k * 1.45 * rtx);
		}
#endif
		mediump vec3 sh_amb = vindigo_eval_sh(v_wn);
		vec3 sky_bounce = sh_amb * (sky_fill * (0.34 + 0.74 * up) * gi_sky + shade_floor * 0.95) * pbr_cavity_ao;
		// Atmospheric aerial perspective: distant shadows get tinted with cool sky Rayleigh scatter
		float aerial_k = smoothstep(14.0, 56.0, dist_w) * 0.38 * (1.0 - night * 0.5);
		sky_bounce = mix(sky_bounce, sky_bounce * vec3(0.82, 0.94, 1.30) + global_sky_top_color.rgb * (aerial_k * 0.15), aerial_k);
		float bounce_n = clamp(0.75 - 0.58 * max(wn_y, 0.0), 0.14, 1.0);
		vec3 ground_bounce = mix(vec3(0.32, 0.42, 0.58), gi_bounce_col, rtx) * sun_glow * bounce_n * (0.30 * rtx * gi_ind) * (1.0 - overcast * 0.55) * pbr_cavity_ao;
		vec3 bolt_fill = vec3(0.62, 0.74, 0.95) * (flash * 0.24 * (0.4 + 0.6 * up));
		vec3 sheen_env = (global_ambient_color.rgb * 1.1 + vec3(0.62, 0.74, 0.95) * flash) * (film_fresnel * wm.a);

		// Subsurface powder rim + zero-texture sunlit ice crystal glints on uneven snow
		float omv_snow = clamp(1.0 - max(dot(NORMAL, VIEW), 0.0), 0.0, 1.0);
		float sss_rim = (omv_snow * omv_snow * sqrt(omv_snow)) * 0.14 * snow_mask * (0.35 + 0.65 * day);
		vec3 snow_glint = vec3(0.88, 0.94, 1.0) * sss_rim;
		if (snow_mask > 0.2 && sun_glow > 0.05 && dist_w < 18.0) {
			vec2 sp_cell = floor(world_pos.xz * 22.0);
			float sp_h = fract(sin(dot(sp_cell, vec2(12.9898, 78.233))) * 43758.5453);
			float glint_k = step(0.986, sp_h) * snow_mask * sun_glow * cl_pass * (1.0 - smoothstep(10.0, 18.0, dist_w));
			snow_glint += global_sun_color.rgb * (glint_k * 0.52);
		}

		// Indirect Flashlight GI bounce + Normal-Aware Dynamic Lightmap Probe
#if !defined(TERRAIN_LITE)
		vec3 flash_gi = (dist2_w < 256.0) ? vindigo_flashlight_gi(world_pos, rtx) : vec3(0.0);
		vec3 dyn_l = vindigo_eval_dyn_l(dyn_probe.rgb, world_pos, wn, rtx);
#else
		vec3 flash_gi = vec3(0.0);
		vec3 dyn_l = vec3(0.0);
#endif

		vec3 pbr_spec_glow = vec3(0.0);
		if (pbr_spec_boost > 0.01 && sun_glow > 0.02) {
			vec3 h_dry = normalize(sun_dir - view_dir_w);
			float ndh_dry = max(dot(wn, h_dry), 0.0);
#if defined(TRIXEL_MODE)
			float ndh2 = ndh_dry * ndh_dry;
			float dry_glint = (ndh2 * ndh2) * (1.0 - pbr_roughness * 0.68) * pbr_spec_boost * sun_glow * cl_pass * max(dot(wn, sun_dir), 0.0);
#else
			float spec_pow = clamp(2.0 / max(pbr_roughness * pbr_roughness, 0.04) - 2.0, 6.0, 72.0);
			float dry_glint = pow(ndh_dry, spec_pow) * (1.0 - pbr_roughness * 0.72) * pbr_spec_boost * sun_glow * cl_pass * max(dot(wn, sun_dir), 0.0);
#endif
			pbr_spec_glow = global_sun_color.rgb * (max(global_sun_color.a, 0.45) * dry_glint * 0.42);
		}
		vec3 em_base = col * ao_emiss * (sky_bounce + ground_bounce + bolt_fill + flash_gi + sun_spots + dyn_l) + terrain_refl * fresnel * mix(wm.a, 1.0, 0.40 * puddle_mask) + sheen_env + pbr_spec_glow + snow_glint * ao_emiss;
#if !defined(TERRAIN_LITE)
		em_base = em_base / (1.0 + em_base * (0.28 * rtx));
#endif

		vec3 fc = (fa > 0.002) ? vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash) : global_fog_color.rgb;
		float omf = 1.0 - fa;

		float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
		mediump vec3 alb_out = col_ao * omf;
		mediump vec3 em_out = em_base * omf + fc * fa;
		float d_amp = vindigo_dither_amp(em_out);
		ALBEDO = max(alb_out + vec3(d_noise * omf * d_amp), vec3(0.0));
		EMISSION = max(em_out + vec3(d_noise * d_amp), vec3(0.0));
	}
}

void light() {
	float atten = ATTENUATION;
	if (atten > 0.005 && v_view_depth < max(global_fog_color.a, 1.0)) {
		float wrap = clamp((dot(NORMAL, LIGHT) + 0.24) / 1.24, 0.0, 1.0);
		wrap = mix(wrap * wrap, wrap, 0.50);
		if (LIGHT_IS_DIRECTIONAL) {
			atten *= ROUGHNESS;
		}
#if defined(TERRAIN_WET)
		vec3 spec = vec3(0.0);
		float wet_rtx = global_wet_rtx;
		if (LIGHT_IS_DIRECTIONAL && atten > 0.005 && wet_rtx > 0.05) {
			vec3 h = LIGHT + VIEW;
			float h2 = dot(h, h);
			if (h2 > 0.0001) {
				float ndh = max(dot(NORMAL, h), 0.0) * inversesqrt(h2);
				float n2 = ndh * ndh;
				float n4 = n2 * n2;
				float n8 = n4 * n4;
				float n16 = n8 * n8;
				float n32 = n16 * n16;
				spec = vec3(mix(n16, n32, wet_rtx) * wet_rtx * 0.45);
			}
		}
		DIFFUSE_LIGHT += LIGHT_COLOR * atten * (vec3(wrap) + spec) / PI;
#else
		DIFFUSE_LIGHT += LIGHT_COLOR * atten * vec3(wrap) / PI;
#endif
	}
}

