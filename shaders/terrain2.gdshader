shader_type spatial;
render_mode depth_draw_opaque, cull_back, specular_disabled, fog_disabled;

// ==========================================
// PERFORMANCE PROFILING TOGGLES
// ==========================================
const bool ENABLE_VOLUMETRIC_FOG    = true; 
const bool ENABLE_SPLATMAP_TERRAIN  = true; 
const bool ENABLE_WETNESS_PUDDLES   = true; 
const bool ENABLE_RAIN_RIPPLES      = true; 
const bool ENABLE_BAKED_REFLECTIONS = true; 
const bool ENABLE_CONTACT_AO        = true; 
const bool ENABLE_GI_AND_SUNSPOTS   = true; 

// ==========================================
// GLOBALS 
// ==========================================
global uniform sampler2D global_cloud_noise : filter_linear, repeat_enable, hint_default_white;
global uniform sampler2D global_gi_map : filter_linear, repeat_disable, hint_default_white;
global uniform sampler2D global_dyn_light_map : filter_linear, repeat_enable, hint_default_black;
global uniform sampler2D global_refl_map : filter_linear, repeat_disable, hint_default_black;

global uniform vec4 global_ambient_color;
global uniform vec4 global_fog_color;
global uniform vec4 global_sky_top_color;
global uniform vec4 global_weather;
global uniform vec4 global_wind;
global uniform vec4 global_sun_dir;
global uniform vec4 global_sun_color;
global uniform float global_rtx_strength;
global uniform vec4 global_gi_bounds;
global uniform vec4 global_cloud_uv;
global uniform float global_wet_rtx;

// ==========================================
// OPTIMIZED FUNCTIONS
// ==========================================
float vindigo_cloud_noise_lut(vec2 uv) {
	return textureLod(global_cloud_noise, uv * 0.015625, 0.0).r;
}

float vindigo_cloud_shadow_lut(vec2 uv, float day, float strength, float coverage) {
	float n = vindigo_cloud_noise_lut(uv); 
	float cov = mix(coverage, 0.86, clamp(global_weather.a, 0.0, 1.0));
	float edge = 0.72 - cov * 0.38;
	return 1.0 - smoothstep(edge, edge + 0.20, n) * strength * day;
}

float vindigo_fog_amount(float depth, vec3 wp, float night, float mist_strength, float mist_top_y, float mist_depth, float mist_patchiness) {
	float fend = max(global_fog_color.a, 1.0);
	float mist_near = smoothstep(4.5, 22.0, depth);
	float f = smoothstep(fend * 0.38, fend, depth);
	if (f <= 0.0005 && mist_near <= 0.0005) { return 0.0; }
	float height_factor = smoothstep(0.0, 1.0, clamp((mist_top_y - wp.y) / mist_depth, 0.0, 1.0));
	float patch = sin(wp.x * 0.12) * cos(wp.z * 0.12) * 0.5 + 0.5;
	float mist_boost = 1.0 + clamp(global_weather.g, 0.0, 1.0) * 0.35;
	float strength = mist_strength * mist_boost * mix(1.0 - mist_patchiness, 1.0 + mist_patchiness, patch);
	float mist = height_factor * strength * mix(0.18, 0.85, max(night, global_weather.a * 0.45)) * mist_near;
	return 1.0 - (1.0 - f) * (1.0 - clamp(mist, 0.0, 1.0));
}

vec3 vindigo_fog_tint(float dir_y) {
	float c = clamp(dir_y, 0.0, 1.0) * 0.6366;
	float omc = clamp(1.0 - c, 0.0001, 1.0);
	float exp_k = max(global_sky_top_color.a, 1.0);
	float omc2 = omc * omc;
	return mix(global_fog_color.rgb, global_sky_top_color.rgb, 1.0 - ((abs(exp_k - 4.0) < 0.05) ? (omc2 * omc2) : pow(omc, exp_k)));
}

vec3 vindigo_fog_color_eval(vec3 view_dir_w, vec3 sun_dir, float sun_glow, float rtx, float flash) {
	vec3 fc = vindigo_fog_tint(view_dir_w.y);
	float ss1 = max(dot(view_dir_w, sun_dir), 0.0);
	float ss2 = ss1 * ss1;
	float sun_shaft = clamp((ss2 * ss2 * ss1 * 0.44 + ss2 * 0.14) * sun_glow * rtx, 0.0, 0.65);
	fc = mix(fc, vec3(1.0, 0.86, 0.60), sun_shaft);
	fc += vec3(0.55, 0.68, 0.92) * (flash * 0.35);
	return fc;
}

vec3 vindigo_dyn_light(vec2 gi_uv, float rtx) {
	if (rtx <= 0.02) return vec3(0.0);
	return textureLod(global_dyn_light_map, gi_uv, 0.0).rgb * (2.0 * rtx);
}

vec4 vindigo_refl_tap_shape(vec4 r, vec3 p, float surf_y, float span) {
	float h = r.a * 48.0 - 8.0;
	vec3 alb = r.rgb * r.rgb;
	float rel_h = h - surf_y;
	float tree_mask = smoothstep(0.90, 1.08, r.g / max(r.r, 0.01)) * smoothstep(2.2, 4.2, rel_h);
	if (tree_mask > 0.01) {
		vec2 g1 = abs(fract(p.xz * 0.23 + vec2(p.z * 0.07, -p.x * 0.09)) - 0.5) * 2.0;
		vec2 g2 = abs(fract(p.xz * 0.23 + vec2(0.47, 0.53) + vec2(-p.z * 0.08, p.x * 0.06)) - 0.5) * 2.0;
		float spire = max(clamp(1.0 - max(g1.x, g1.y) * 0.85 - min(g1.x, g1.y) * 0.35, 0.0, 1.0), 
		                  clamp(1.0 - max(g2.x, g2.y) * 0.85 - min(g2.x, g2.y) * 0.35, 0.0, 1.0));
		float tier = 0.86 + 0.14 * sin((p.y - surf_y) * 3.8);
		float h_spire = surf_y + rel_h * mix(0.28, 1.04, spire * spire * tier);
		float trunk_r = min(max(g1.x, g1.y), max(g2.x, g2.y));
		float in_trunk = (1.0 - smoothstep(0.14, 0.28, trunk_r)) * smoothstep(1.1, 2.6, h - p.y);
		h = mix(h, max(h_spire, surf_y + in_trunk * rel_h * 0.75), tree_mask);
		alb = mix(alb, vec3(0.020, 0.013, 0.008), tree_mask * in_trunk * 0.88);
	}
	return vec4(alb, smoothstep(0.08, span, h - p.y));
}

vec4 vindigo_baked_reflection(vec3 world_p, vec3 refl_dir, float sun_glow, float flash, float overcast, float rtx) {
	if (rtx <= 0.05) return vec4(0.0);
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	vec2 b_min = global_gi_bounds.xy, b_inv = global_gi_bounds.zw;
	float rem = 1.0, acc_uv_w = 0.0;
	vec3 acc_alb = vec3(0.0);
	vec2 hit_uv = vec2(0.0);

	float dists[4] = {1.8, 5.0, 10.5, 18.5};
	float spans[4] = {0.72, 0.85, 0.95, 1.05};

	for(int i=0; i<4; i++) {
		if (rem <= 0.05) break;
		vec3 p = world_p + refl_dir * dists[i];
		vec2 uv = (p.xz - b_min) * b_inv;
		if (uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) {
			vec4 r = textureLod(global_refl_map, uv, 0.0);
			vec4 t = vindigo_refl_tap_shape(r, p, world_p.y, spans[i]);
			float w = t.a * rem;
			if (w > 0.005) {
				acc_alb += t.rgb * w;
				hit_uv += uv * w;
				acc_uv_w += w;
				rem *= (1.0 - w);
			}
		}
	}

	float hit_w = 1.0 - rem;
	if (hit_w <= 0.005) return vec4(0.0);

	vec2 q_uv = clamp(hit_uv / max(acc_uv_w, 0.0001), vec2(0.002), vec2(0.998));
	vec3 sky_lit = global_ambient_color.rgb * mix(1.85, 0.95, night)
	             + global_sun_color.rgb * (global_sun_color.a * (0.72 * (1.0 - overcast * 0.58) + 0.22 * night))
	             + vec3(0.60, 0.72, 0.96) * (flash * 0.55)
	             + vindigo_dyn_light(q_uv, rtx) * 1.45;
	return vec4((acc_alb / hit_w) * sky_lit, hit_w * rtx);
}

float vindigo_ign_noise(vec2 fragcoord_xy) {
	return fract(52.9829189 * fract(dot(fragcoord_xy, vec2(0.06711056, 0.00583715)))) - 0.5;
}

float vindigo_dither_amp(vec3 c) {
	float lum = max(dot(c, vec3(0.299, 0.587, 0.114)), 0.0);
	return 0.00038 + 0.0082 * ((lum + 0.03) / (lum + 0.28));
}

// ==========================================
// MATERIAL UNIFORMS
// ==========================================
group_uniforms look;
uniform float saturation_day : hint_range(0.5, 1.6) = 1.45;
uniform float saturation_night : hint_range(0.2, 1.2) = 0.6;
uniform float sky_fill : hint_range(0.0, 1.0) = 0.5;
uniform float shade_floor : hint_range(0.0, 1.0) = 0.15;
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
uniform sampler2D world_map : filter_linear_mipmap, repeat_disable, hint_default_white;
uniform vec2 world_map_min = vec2(-96.0, -96.0);
uniform vec2 world_map_inv_size = vec2(0.00390625, 0.00390625);
uniform float ao_strength : hint_range(0.0, 1.0) = 0.0;
uniform float ao_emission_weight : hint_range(0.0, 1.0) = 0.88;
uniform vec3 ao_shadow_tint = vec3(0.16, 0.24, 0.28);
uniform float dirt_path_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 dirt_tint : source_color = vec3(0.42, 0.29, 0.17);
uniform float verge_wear_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 verge_tint : source_color = vec3(0.25, 0.26, 0.13);
uniform float dirt_grain_contrast : hint_range(0.0, 1.0) = 0.42;
group_uniforms;

varying vec4 v_pos_dist; 
varying vec3 v_view_dir; 
varying vec4 v_uvs;      
varying vec2 v_cloud_uv;
varying vec3 v_wn;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	
	vec3 view_rel = world_pos - MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float dist2_w = dot(view_rel, view_rel);
	float inv_dw = inversesqrt(max(dist2_w, 0.0001));
	
	v_pos_dist = vec4(world_pos, dist2_w * inv_dw);
	v_view_dir = view_rel * inv_dw; 

	vec2 w_uv = (world_pos.xz - world_map_min) * world_map_inv_size;
	vec2 gi_uv = clamp((world_pos.xz - global_gi_bounds.xy) * global_gi_bounds.zw, vec2(0.002), vec2(0.998));
	v_uvs = vec4(w_uv, gi_uv);

	float wlen2 = dot(global_wind.rg, global_wind.rg);
	vec2 wdir = (wlen2 > 0.01) ? (global_wind.rg * inversesqrt(wlen2)) : vec2(0.86, 0.51);
	vec2 cloud_move = (global_cloud_uv.w > 0.5) ? (global_cloud_uv.xy * 1.8) : (wdir * (TIME * cloud_shadow_speed * 0.32));
	v_cloud_uv = (world_pos.xz + vec2(12.0, -10.0)) * (0.026 * cloud_shadow_scale) + cloud_move;
}

void fragment() {
	vec3 world_pos = v_pos_dist.xyz;
	float dist_w = v_pos_dist.w;
	
	float night = global_ambient_color.a;
	float rtx = global_rtx_strength;
	vec3 sun_dir = global_sun_dir.rgb;
	float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);
	float flash = max(global_wind.a, 0.0);

	float fa = 0.0;
	if (ENABLE_VOLUMETRIC_FOG) {
		fa = vindigo_fog_amount(dist_w, world_pos, night, mist_strength, mist_top_y, mist_depth, mist_patchiness);
	}

	if (ENABLE_VOLUMETRIC_FOG && fa >= 0.998) {
		vec3 fc_early = vindigo_fog_color_eval(v_view_dir, sun_dir, sun_glow, rtx, flash);
		ALBEDO = vec3(0.0);
		EMISSION = max(fc_early + vec3(vindigo_ign_noise(FRAGCOORD.xy) * vindigo_dither_amp(fc_early)), vec3(0.0));
		ROUGHNESS = 1.0; 
	} else {
		vec3 col = vec3(0.38, 0.435, 0.231); 
		vec4 wm = texture(world_map, v_uvs.xy); 
		
		float eff_dirt = 0.0, eff_verge = 0.0;
		if (ENABLE_SPLATMAP_TERRAIN && (wm.r > 0.004 || wm.g > 0.004)) {
			float tr_n1 = vindigo_cloud_noise_lut(world_pos.xz * 0.22 + vec2(4.7, -8.3));
			float tr_n2 = vindigo_cloud_noise_lut(world_pos.xz * 0.85 + vec2(-11.2, 3.1));
			float trail_patch = tr_n1 * 0.65 + tr_n2 * 0.35;
			eff_dirt = wm.r * smoothstep(0.28, 0.70, trail_patch + wm.r * 0.30 - 0.14);
			eff_verge = clamp(wm.g * smoothstep(0.20, 0.62, tr_n1 * 0.70 + 0.25) + (wm.r - eff_dirt) * 0.45, 0.0, 1.0);
			float soil_grain = mix(1.0 - dirt_grain_contrast * 0.45, 1.0 + dirt_grain_contrast * 0.35, wm.b);
			col = mix(col, verge_tint * soil_grain, eff_verge * verge_wear_strength);
			col = mix(col, mix(dirt_tint, verge_tint * 1.15, (1.0 - eff_dirt) * 0.35 + (1.0 - tr_n2) * 0.18) * soil_grain, eff_dirt * dirt_path_strength);
		}

		float puddle_mask = 0.0, fresnel = 0.0, film_fresnel = 0.0;
		vec3 puddle_refl = vec3(0.0);
		float wet = global_wet_rtx, rain = global_weather.r, overcast = global_weather.a;

		if (ENABLE_WETNESS_PUDDLES && wet > 0.01) {
			col *= mix(1.0, 0.64, wet * (0.42 + 0.42 * eff_dirt + 0.22 * eff_verge)); 
			float flat_mask = smoothstep(0.76, 0.90, v_wn.y);
			
			if (flat_mask > 0.01) {
				float basin = vindigo_cloud_noise_lut(world_pos.xz * 0.16 + vec2(3.1, -7.4)) * 0.62 + eff_dirt * 0.20 + (1.0 - wm.a) * 0.08;
				float thresh = mix(1.02, 0.45, wet);
				puddle_mask = flat_mask * smoothstep(thresh, thresh + 0.06, basin);

				if (puddle_mask > 0.01) {
					vec3 n_eff = v_wn;
					if (ENABLE_RAIN_RIPPLES && rain > 0.05 && dist_w < 11.0) {
						vec2 rp = world_pos.xz * 1.45, f = fract(rp) - 0.5;
						vec3 hash_p = fract(vec3(floor(rp).xyx) * 0.1031);
						hash_p += dot(hash_p, hash_p.yzx + 33.33);
						float seed = fract((hash_p.x + hash_p.y) * hash_p.z);
						float ring_t = fract(TIME * 1.9 + seed), d2_r = dot(f, f);
						if (d2_r > 0.0001) {
							float inv_r = inversesqrt(d2_r);
							float pulse = max(1.0 - abs(d2_r * inv_r - ring_t * 0.44) * 24.0, 0.0);
							vec2 r_grad = f * (inv_r * (pulse * pulse) * (1.0 - ring_t) * rain * 0.18);
							n_eff = normalize(v_wn + vec3(r_grad.x, 0.0, r_grad.y));
						}
					}
					
					vec3 refl = reflect(v_view_dir, n_eff);
					vec3 sky_r = vindigo_fog_tint(max(refl.y, 0.02));
					
					if (ENABLE_BAKED_REFLECTIONS && dist_w < 24.0 && rtx > 0.05) {
						vec4 baked = vindigo_baked_reflection(world_pos, refl, sun_glow, flash, overcast, rtx);
						sky_r = mix(sky_r, baked.rgb, clamp(baked.a * 0.96, 0.0, 0.96));
					}
					
					float sun_glint = pow(max(dot(refl, sun_dir), 0.0), 32.0) * 0.95 * sun_glow;
					fresnel = mix(0.26, 0.94, pow(max(1.0 - max(dot(n_eff, -v_view_dir), 0.05), 0.0), 2.5)) * puddle_mask;
					puddle_refl = sky_r * (1.05 + flash * 0.85) + vec3(1.0, 0.94, 0.80) * sun_glint;
					col *= mix(1.0, 0.48, puddle_mask); 
				}
			}
			film_fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0) * wet * (0.12 + 0.18 * smoothstep(0.35, 0.92, v_wn.y)) * (1.0 - puddle_mask);
		}

		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(luma), col, mix(saturation_day + wet * 0.16, saturation_night, night));

		float ao_occ = 0.0, contact_k = 1.0;
		if (ENABLE_CONTACT_AO) {
			ao_occ = (1.0 - wm.a) * ao_strength;
			contact_k = 1.0 - pow(max((0.50 - wm.a) * 2.0, 0.0), 2.0) * 0.52 * rtx;
			vec3 view_rel = world_pos - INV_VIEW_MATRIX[3].xyz;
			if (dot(view_rel.xz, view_rel.xz) < 3.24 && view_rel.y < -0.75) contact_k *= 0.74; 
		}
		vec3 ao_mult = mix(vec3(1.0), ao_shadow_tint, ao_occ) * contact_k;
		vec3 col_ao = col * ao_mult * (1.0 - fresnel * 0.55);

		vec3 sky_b = global_ambient_color.rgb; 
		vec3 ground_b = vec3(0.0), bolt_fill = vec3(0.0), sheen_env = vec3(0.0), sun_spots = vec3(0.0);
		
		// RESTORED: Dynamic Lightmap (Fireflies & Campfires) per-pixel lookup
		vec3 dyn_l = vec3(0.0);
		float cl_pass = 1.0; 
		
		if (ENABLE_GI_AND_SUNSPOTS) {
			float up = v_wn.y * 0.5 + 0.5;
			sky_b = global_ambient_color.rgb * (sky_fill * (0.42 + 0.78 * up) + shade_floor * 1.15);
			ground_b = vec3(0.24, 0.30, 0.13) * sun_glow * (1.0 - up * 0.55) * (0.38 * rtx) * (1.0 - overcast * 0.55);
			bolt_fill = vec3(0.62, 0.74, 0.95) * (flash * 0.24 * (0.4 + 0.6 * up));
			sheen_env = (global_ambient_color.rgb * 1.1 + vec3(0.62, 0.74, 0.95) * flash) * (film_fresnel * wm.a);
			
			// RESTORED FETCH: Allows small fireflies to map accurately on the terrain
			dyn_l = vindigo_dyn_light(v_uvs.zw, rtx);

			if (rtx > 0.05 && sun_glow > 0.04 && overcast < 0.88) {
				cl_pass = vindigo_cloud_shadow_lut(v_cloud_uv, 1.0 - night, cloud_shadow_strength, cloud_shadow_coverage);
				sun_spots = global_sun_color.rgb * (max(global_sun_color.a, 0.45) * cl_pass * 1.45 * rtx);
			}
		}
		
		ROUGHNESS = cl_pass;

		vec3 em_base = col * mix(vec3(1.0), ao_mult, ao_emission_weight) * (sky_b + ground_b + bolt_fill + sun_spots + dyn_l) + puddle_refl * fresnel * wm.a + sheen_env;
		em_base = em_base / (1.0 + em_base * (0.28 * rtx));

		vec3 fc = (fa > 0.002) ? vindigo_fog_color_eval(v_view_dir, sun_dir, sun_glow, rtx, flash) : global_fog_color.rgb;
		float omf = 1.0 - fa, d_noise = vindigo_ign_noise(FRAGCOORD.xy);
		
		vec3 alb_out = col_ao * omf;
		vec3 em_out = em_base * omf + fc * fa;
		
		ALBEDO = max(alb_out + vec3(d_noise * omf * vindigo_dither_amp(alb_out)), vec3(0.0));
		EMISSION = max(em_out + vec3(d_noise * vindigo_dither_amp(em_out)), vec3(0.0));
	}
}

void light() {
	float atten = ATTENUATION;
	if (atten > 0.005 && v_pos_dist.w < global_fog_color.a) {
		float wrap = dot(NORMAL, LIGHT) * 0.5 + 0.5;
		wrap *= wrap;
		
		if (ENABLE_GI_AND_SUNSPOTS && LIGHT_IS_DIRECTIONAL) {
			float day = clamp(1.0 - global_ambient_color.a, 0.0, 1.0);
			if (cloud_shadow_strength > 0.001 && day > 0.01) {
				atten *= ROUGHNESS; 
			}
		}
		
		vec3 spec = vec3(0.0);
		float wet_rtx = global_wet_rtx;
		if (ENABLE_WETNESS_PUDDLES && LIGHT_IS_DIRECTIONAL && atten > 0.005 && wet_rtx > 0.05) {
			vec3 h = normalize(LIGHT + VIEW);
			spec = vec3(pow(max(dot(NORMAL, h), 0.0), mix(16.0, 32.0, wet_rtx)) * wet_rtx * 0.45);
		}
		DIFFUSE_LIGHT += LIGHT_COLOR * atten * (vec3(wrap) + spec) / PI;
	}
}