// Shared Project Vindigo shader globals and zero-overhead atmosphere/lighting helpers.
// Included by terrain, grass, tree, house, stick, and water shaders.
// Stage-agnostic: never reference stage built-ins (VERTEX, NORMAL, FRAGCOORD) directly here.

global uniform sampler2D global_albedo_texture : source_color, filter_nearest_mipmap, repeat_enable;
global uniform sampler2D global_cloud_noise : filter_linear, repeat_enable, hint_default_white;
global uniform sampler2D global_gi_map : filter_linear, repeat_disable, hint_default_white;
global uniform sampler2D global_dyn_light_map : filter_linear, repeat_enable, hint_default_black;
global uniform sampler2D global_refl_map : filter_linear, repeat_disable, hint_default_black;

global uniform vec4 global_ambient_color; // rgb = sky fill colour | a = night factor (0 day .. 1 night)
global uniform vec4 global_fog_color;     // rgb = fog colour      | a = fog end distance (m)
global uniform vec4 global_sky_top_color; // rgb = sky top colour  | a = sky gradient exponent (1 / sky_curve)
global uniform vec4 global_weather;       // r=rain, g=wetness, b=wind_strength, a=overcast
global uniform vec4 global_wind;          // rg=wind_dir.xz, b=wind_phase, a=lightning_flash
global uniform vec4 global_sun_dir;       // rgb=dir toward sun, a=sun_glow
global uniform vec4 global_sun_color;     // rgb=linear sun/moon light_color, a=energy
global uniform float global_rtx_strength;
global uniform vec4 global_gi_bounds;     // xy=world_min_xz, zw=inv_world_size_xz
global uniform vec4 global_cloud_uv;      // xy=integrated cloud UV offset, z=wind_angle_rad, w=valid
global uniform vec4 global_flashlight_pos;// xyz=world pos, w=energy
global uniform vec4 global_flashlight_dir;// xyz=forward dir, w=inv_range
global uniform vec4 global_cull_params;   // x=grass_start, y=grass_end, z=tree_start, w=tree_end
global uniform float global_wet_rtx;
global uniform float global_dyn_light_active;
global uniform vec4 global_dyn_light_bounds; // Classic/Q0: xy=min_xz, zw=inv_sz | Polar: xy=center_xz
global uniform vec4 global_dyn_light_params; // x=mode (0=Classic,1=Cascaded64,2=Polar64), y=half_px, z=polar_inv_rmax
global uniform vec4 global_dyn_light_c1;     // Q1 mid-near: xy=min_xz, zw=inv_sz
global uniform vec4 global_dyn_light_c2;     // Q2 mid-forward: xy=min_xz, zw=inv_sz
global uniform vec4 global_dyn_light_c3;     // Q3 far-horizon: xy=min_xz, zw=inv_sz
global uniform vec4 global_sh_sky;          // rgb=sky hemisphere ambient
global uniform vec4 global_sh_ground;       // rgb=ground hemisphere bounce
global uniform vec4 global_sh_dir;          // xyz=sun/light bounce direction, w=bounce strength
global uniform sampler2D global_terrain_normal_height : filter_linear_mipmap, repeat_enable;
global uniform sampler2D global_models_normal_height : filter_linear_mipmap, repeat_enable;
global uniform float global_normal_mapping_active;
global uniform sampler2D global_swaying_grass_pbr : filter_linear_mipmap, repeat_enable;
global uniform float global_dyn_ao_active;
global uniform vec4 global_tmu_opt; // x=reserved, y=grass_pbr_dist, z=world_pbr_dist, w=reserved
global uniform vec4 global_campfire_melt; // xyz=campfire pos, w=melt_radius
global uniform sampler2D global_snow_trail_map : filter_linear, repeat_enable, hint_default_black;
global uniform vec4 global_snow_trail_bounds; // xy=world_min_xz, zw=inv_world_size_xz

vec3 vindigo_macro_tint(vec2 p) {
	float m = sin(p.x * 0.11 + sin(p.y * 0.07) * 2.0) * sin(p.y * 0.09 + 1.3);
	return mix(vec3(0.82, 1.0, 0.95), vec3(1.12, 1.04, 0.72), m * 0.5 + 0.5);
}

// 1-fetch hardware-bilinear lookup into baked 64-cell periodic value noise (0..1)
float vindigo_cloud_noise_lut(vec2 uv) {
	return textureLod(global_cloud_noise, uv * 0.015625, 0.0).r;
}

float vindigo_cloud_shadow_lut(vec2 uv, float day, float strength, float coverage) {
	float n = vindigo_cloud_noise_lut(uv + 0.35 * sin(uv.yx * 1.45 + 0.6));
	float cov = mix(coverage, 0.86, clamp(global_weather.a, 0.0, 1.0));
	float edge = 0.72 - cov * 0.38;
	float sh = smoothstep(edge, edge + 0.20, n);
	return 1.0 - sh * strength * day;
}

float vindigo_fog_dist_only(float depth) {
	float fend = max(global_fog_color.a, 1.0);
	return smoothstep(fend * 0.65, fend, depth);
}

float vindigo_fog_amount_fast(float depth, float patch, float wp_y, float night, float mist_strength, float mist_top_y, float mist_depth, float mist_patchiness) {
	float fend = max(global_fog_color.a, 1.0);
	float mist_near = smoothstep(4.5, 22.0, depth);
	float f = smoothstep(fend * 0.65, fend, depth);
	if (f <= 0.0005 && mist_near <= 0.0005) {
		return 0.0;
	}
	float height_factor = smoothstep(0.0, 1.0, clamp((mist_top_y - wp_y) / mist_depth, 0.0, 1.0));
	float mist_boost = 1.0 + clamp(global_weather.g, 0.0, 1.0) * 0.35;
	float strength = mist_strength * mist_boost * mix(1.0 - mist_patchiness, 1.0 + mist_patchiness, patch);
	float mist = height_factor * strength * mix(0.18, 0.85, max(night, global_weather.a * 0.45)) * mist_near;
	return 1.0 - (1.0 - f) * (1.0 - clamp(mist, 0.0, 1.0));
}

float vindigo_fog_amount(float depth, vec3 wp, float night, float mist_strength, float mist_top_y, float mist_depth, float mist_patchiness) {
	float fend = max(global_fog_color.a, 1.0);
	float mist_near = smoothstep(4.5, 22.0, depth);
	float f = smoothstep(fend * 0.65, fend, depth);
	if (f <= 0.0005 && mist_near <= 0.0005) {
		return 0.0;
	}
	float height_factor = smoothstep(0.0, 1.0, clamp((mist_top_y - wp.y) / mist_depth, 0.0, 1.0));
	float patch = sin(wp.x * 0.12) * cos(wp.z * 0.12) * 0.5 + 0.5;
	float mist_boost = 1.0 + clamp(global_weather.g, 0.0, 1.0) * 0.35;
	float strength = mist_strength * mist_boost * mix(1.0 - mist_patchiness, 1.0 + mist_patchiness, patch);
	float mist = height_factor * strength * mix(0.18, 0.85, max(night, global_weather.a * 0.45)) * mist_near;
	return 1.0 - (1.0 - f) * (1.0 - clamp(mist, 0.0, 1.0));
}

vec3 vindigo_fog_tint(float dir_y) {
	if (dir_y <= 0.001) {
		return global_fog_color.rgb;
	}
	float c = clamp(dir_y, 0.0, 1.0) * 0.6366;
	float omc = clamp(1.0 - c, 0.0001, 1.0);
	float exp_k = max(global_sky_top_color.a, 1.0);
	float omc2 = omc * omc;
	float pw = (abs(exp_k - 4.0) < 0.05) ? (omc2 * omc2) : pow(omc, exp_k);
	return mix(global_fog_color.rgb, global_sky_top_color.rgb, 1.0 - pw);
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

vec3 vindigo_flashlight_gi(vec3 world_p, float rtx) {
	if (global_flashlight_pos.w <= 0.01 || rtx <= 0.02) {
		return vec3(0.0);
	}
	vec3 fp = world_p - global_flashlight_pos.xyz;
	float fd2 = dot(fp, fp);
	float d_proj = dot(fp, global_flashlight_dir.xyz);
	if (fd2 < 576.0 && d_proj > 0.0) {
		float f_inv = inversesqrt(max(fd2, 0.0001));
		float f_cos = d_proj * f_inv;
		if (f_cos > 0.52) {
			float f_rad = max(1.0 - (fd2 * f_inv) * global_flashlight_dir.w * 0.85, 0.0);
			float f_cone = smoothstep(0.52, 0.90, f_cos);
			return vec3(1.0, 0.92, 0.78) * (f_rad * f_rad * f_cone * 0.36 * rtx);
		}
	}
	return vec3(0.0);
}

// Ultra-lite Level-1 Spherical Harmonics ambient bounce (3 MAD cycles, 0 texture fetches)
mediump vec3 vindigo_eval_sh(mediump vec3 normal) {
	mediump float up = clamp(normal.y * 0.5 + 0.5, 0.0, 1.0);
	mediump vec3 hemi = mix(global_sh_ground.rgb, global_sh_sky.rgb, up);
	mediump float sun_bounce = max(dot(normal, global_sh_dir.xyz), 0.0);
	return hemi + global_sh_sky.rgb * (sun_bounce * global_sh_dir.w);
}

vec4 vindigo_dyn_sample_quad(vec2 rel, vec2 q_off, float half_px) {
	vec2 uv = q_off + clamp(rel * 0.5, vec2(half_px), vec2(0.5 - half_px));
	return textureLod(global_dyn_light_map, uv, 0.0);
}

// Dynamic light & AO probe lookup supporting Classic 32m, 4-Cascade 64x64 (±88m), and Polar 64x64 (±88m).
// Returns vec4(rgb_dyn_light, a_dyn_ao) with single-tap fast path across >=85% of pixels.
mediump vec4 vindigo_dyn_probe_world(vec3 world_p, float rtx) {
	float mode = global_dyn_light_params.x;
	float half_px = max(global_dyn_light_params.y, 0.001953125);
	vec4 p = vec4(0.0, 0.0, 0.0, 1.0);
	float edge_fade = 1.0;

	if (mode < 0.5) {
		vec2 rel_uv = (world_p.xz - global_dyn_light_bounds.xy) * global_dyn_light_bounds.zw;
		vec2 edge = smoothstep(vec2(0.03), vec2(0.11), rel_uv) * (1.0 - smoothstep(vec2(0.89), vec2(0.97), rel_uv));
		edge_fade = edge.x * edge.y;
		if (edge_fade <= 0.001) {
			return vec4(0.0, 0.0, 0.0, 1.0);
		}
		vec2 dyn_uv = world_p.xz * global_dyn_light_bounds.zw;
		p = textureLod(global_dyn_light_map, dyn_uv, 0.0);
	} else if (mode < 1.5) {
		vec2 r0 = (world_p.xz - global_dyn_light_bounds.xy) * global_dyn_light_bounds.zw;
		vec2 e0 = smoothstep(vec2(0.03), vec2(0.16), r0) * (1.0 - smoothstep(vec2(0.84), vec2(0.97), r0));
		float w0 = e0.x * e0.y;
		if (w0 >= 0.999) {
			p = vindigo_dyn_sample_quad(r0, vec2(0.0, 0.0), half_px);
		} else {
			vec2 r1 = (world_p.xz - global_dyn_light_c1.xy) * global_dyn_light_c1.zw;
			vec2 e1 = smoothstep(vec2(0.03), vec2(0.16), r1) * (1.0 - smoothstep(vec2(0.84), vec2(0.97), r1));
			float w1 = e1.x * e1.y;
			vec4 p1;
			if (w1 >= 0.999) {
				p1 = vindigo_dyn_sample_quad(r1, vec2(0.5, 0.0), half_px);
			} else {
				vec2 r2 = (world_p.xz - global_dyn_light_c2.xy) * global_dyn_light_c2.zw;
				vec2 e2 = smoothstep(vec2(0.03), vec2(0.16), r2) * (1.0 - smoothstep(vec2(0.84), vec2(0.97), r2));
				float w2 = e2.x * e2.y;
				vec4 p2;
				if (w2 >= 0.999) {
					p2 = vindigo_dyn_sample_quad(r2, vec2(0.0, 0.5), half_px);
				} else {
					vec2 r3 = (world_p.xz - global_dyn_light_c3.xy) * global_dyn_light_c3.zw;
					vec2 e3 = smoothstep(vec2(0.03), vec2(0.14), r3) * (1.0 - smoothstep(vec2(0.86), vec2(0.97), r3));
					float w3 = e3.x * e3.y;
					vec4 p3 = (w3 > 0.001) ? vindigo_dyn_sample_quad(r3, vec2(0.5, 0.5), half_px) : vec4(0.0, 0.0, 0.0, 1.0);
					if (w2 > 0.001) {
						p2 = mix(p3, vindigo_dyn_sample_quad(r2, vec2(0.0, 0.5), half_px), w2);
						edge_fade = mix(w3, 1.0, w2);
					} else {
						p2 = p3;
						edge_fade = w3;
					}
				}
				if (w1 > 0.001) {
					p1 = mix(p2, vindigo_dyn_sample_quad(r1, vec2(0.5, 0.0), half_px), w1);
					edge_fade = mix(edge_fade, 1.0, w1);
				} else {
					p1 = p2;
				}
			}
			if (w0 > 0.001) {
				p = mix(p1, vindigo_dyn_sample_quad(r0, vec2(0.0, 0.0), half_px), w0);
				edge_fade = mix(edge_fade, 1.0, w0);
			} else {
				p = p1;
			}
		}
		if (edge_fade <= 0.001) {
			return vec4(0.0, 0.0, 0.0, 1.0);
		}
	} else {
		vec2 d_p = world_p.xz - global_dyn_light_bounds.xy;
		float r_len = length(d_p);
		float t_r = sqrt(clamp(r_len * max(global_dyn_light_params.z, 0.001), 0.0, 1.0));
		edge_fade = 1.0 - smoothstep(0.88, 0.99, t_r);
		if (edge_fade <= 0.001) {
			return vec4(0.0, 0.0, 0.0, 1.0);
		}
		float u_p = (r_len > 0.001) ? (atan(d_p.y, d_p.x) * 0.15915494 + 0.5) : 0.5;
		float v_p = clamp(t_r, half_px, 1.0 - half_px);
		p = textureLod(global_dyn_light_map, vec2(u_p, v_p), 0.0);
	}

	mediump vec3 l_rgb = (rtx > 0.02 && global_dyn_light_active > 0.5) ? ((p.rgb * p.rgb) * (3.0 * rtx * edge_fade)) : vec3(0.0);
	mediump float ao_a = (global_dyn_ao_active > 0.5) ? mix(1.0, p.a, edge_fade) : 1.0;
	return vec4(l_rgb, ao_a);
}

// Dynamic real-time campfire + night firefly + winter GI probe lookup (sqrt(HDR/3) packed)
// Accepts global_gi_bounds UV and maps it into the active dynamic clipmap.
vec3 vindigo_dyn_light(vec2 gi_uv, float rtx) {
	if (rtx <= 0.02 || global_dyn_light_active <= 0.5) {
		return vec3(0.0);
	}
	vec2 wp_xz = global_gi_bounds.xy + gi_uv / max(global_gi_bounds.zw, vec2(0.000001));
	return vindigo_dyn_probe_world(vec3(wp_xz.x, 0.0, wp_xz.y), rtx).rgb;
}

mediump vec3 vindigo_dyn_light_world(vec3 world_p, float rtx) {
	if (rtx <= 0.02 || global_dyn_light_active <= 0.5) {
		return vec3(0.0);
	}
	return vindigo_dyn_probe_world(world_p, rtx).rgb;
}

mediump float vindigo_dyn_ao_world(vec3 world_p) {
	if (global_dyn_ao_active <= 0.5) {
		return 1.0;
	}
	return vindigo_dyn_probe_world(world_p, 0.0).a;
}

// Normal-aware dynamic light & campfire directional bounce (0 extra texture fetches).
// Sculpts trunks, boulders, snowbanks, and eaves around campfire & lateral winter GI.
mediump vec3 vindigo_eval_dyn_l(mediump vec3 dyn_rgb, vec3 world_p, mediump vec3 wn, mediump float rtx) {
	if (rtx <= 0.02 || dot(dyn_rgb, vec3(1.0)) <= 0.002) {
		return vec3(0.0);
	}
	mediump float bounce_dir = clamp(0.78 - max(wn.y, 0.0) * 0.24, 0.50, 1.0);
	if (global_campfire_melt.w > 0.05) {
		vec3 fire_pos = global_campfire_melt.xyz + vec3(0.0, 0.85, 0.0);
		vec3 to_fire = fire_pos - world_p;
		float d2 = dot(to_fire, to_fire);
		if (d2 < 324.0) {
			float inv_d = inversesqrt(max(d2, 0.08));
			mediump float ndf = max(dot(wn, to_fire * inv_d), 0.0);
			mediump float near_w = 1.0 - smoothstep(49.0, 324.0, d2);
			mediump float fire_dir = clamp(0.32 + 0.96 * ndf + max(wn.y, 0.0) * 0.24, 0.32, 1.32);
			return dyn_rgb * mix(bounce_dir, fire_dir, near_w);
		}
	}
	return dyn_rgb * bounce_dir;
}

// Zero-perf 4-tap ray probe into baked terrain_refl_map (sqrt-encoded linear RGB + normalized top height [-8..+40m]).
// Converts rounded tree domes into pointed evergreen conifer silhouettes + dark trunk stems at 0 extra texture reads.
// Returns vec4(lit_reflected_color, occlusion_weight_over_sky).
vec4 vindigo_refl_tap_shape(vec4 r, vec3 p, float surf_y, float span) {
	float h = r.a * 48.0 - 8.0;
	vec3 alb = r.rgb * r.rgb;
	float rel_h = h - surf_y;
	float green_dom = smoothstep(0.90, 1.08, r.g / max(r.r, 0.01));
	float tree_mask = green_dom * smoothstep(2.2, 4.2, rel_h);
	if (tree_mask > 0.01) {
		vec2 g1 = abs(fract(p.xz * 0.23 + vec2(p.z * 0.07, -p.x * 0.09)) - 0.5) * 2.0;
		vec2 g2 = abs(fract(p.xz * 0.23 + vec2(0.47, 0.53) + vec2(-p.z * 0.08, p.x * 0.06)) - 0.5) * 2.0;
		float s1 = clamp(1.0 - max(g1.x, g1.y) * 0.85 - min(g1.x, g1.y) * 0.35, 0.0, 1.0);
		float s2 = clamp(1.0 - max(g2.x, g2.y) * 0.85 - min(g2.x, g2.y) * 0.35, 0.0, 1.0);
		float spire = max(s1, s2);
		float tier = 0.86 + 0.14 * sin((p.y - surf_y) * 3.8);
		float h_spire = surf_y + rel_h * mix(0.28, 1.04, spire * spire * tier);
		float trunk_r = min(max(g1.x, g1.y), max(g2.x, g2.y));
		float in_trunk = (1.0 - smoothstep(0.14, 0.28, trunk_r)) * smoothstep(1.1, 2.6, h - p.y);
		h = mix(h, max(h_spire, surf_y + in_trunk * rel_h * 0.75), tree_mask);
		alb = mix(alb, vec3(0.020, 0.013, 0.008), tree_mask * in_trunk * 0.88);
	}
	float w = smoothstep(0.08, span, h - p.y);
	return vec4(alb, w);
}

vec4 vindigo_baked_reflection(vec3 world_p, vec3 refl_dir, float sun_glow, float flash, float overcast, float rtx) {
	if (rtx <= 0.05) {
		return vec4(0.0);
	}
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	vec2 b_min = global_gi_bounds.xy;
	vec2 b_inv = global_gi_bounds.zw;

	float rem = 1.0;
	vec3 acc_alb = vec3(0.0);
	vec2 hit_uv = vec2(0.0);
	float acc_uv_w = 0.0;

	// Tap 1: close bank / verge grass / nearby tree trunks (1.8m)
	vec3 p1 = world_p + refl_dir * 1.8;
	vec2 uv1 = (p1.xz - b_min) * b_inv;
	if (uv1.x >= 0.0 && uv1.x <= 1.0 && uv1.y >= 0.0 && uv1.y <= 1.0) {
		vec4 r1 = textureLod(global_refl_map, uv1, 0.0);
		vec4 t1 = vindigo_refl_tap_shape(r1, p1, world_p.y, 0.72);
		float w1 = t1.a * rem;
		if (w1 > 0.005) {
			acc_alb += t1.rgb * w1;
			hit_uv += uv1 * w1;
			acc_uv_w += w1;
			rem *= (1.0 - w1);
		}
	}

	// Tap 2: near treeline, bushes & puddle-framing shrubs (5.0m)
	if (rem > 0.05) {
		vec3 p2 = world_p + refl_dir * 5.0;
		vec2 uv2 = (p2.xz - b_min) * b_inv;
		if (uv2.x >= 0.0 && uv2.x <= 1.0 && uv2.y >= 0.0 && uv2.y <= 1.0) {
			vec4 r2 = textureLod(global_refl_map, uv2, 0.0);
			vec4 t2 = vindigo_refl_tap_shape(r2, p2, world_p.y, 0.90);
			float w2 = t2.a * rem;
			if (w2 > 0.005) {
				acc_alb += t2.rgb * w2;
				hit_uv += uv2 * w2;
				acc_uv_w += w2;
				rem *= (1.0 - w2);
			}
		}
	}

	// Tap 3 & Tap 4: mid/far shore treeline
	if (true) {
		if (rem > 0.05) {
			vec3 p3 = world_p + refl_dir * 10.5;
			vec2 uv3 = (p3.xz - b_min) * b_inv;
			if (uv3.x >= 0.0 && uv3.x <= 1.0 && uv3.y >= 0.0 && uv3.y <= 1.0) {
				vec4 r3 = textureLod(global_refl_map, uv3, 0.0);
				vec4 t3 = vindigo_refl_tap_shape(r3, p3, world_p.y, 0.95);
				float w3 = t3.a * rem;
				if (w3 > 0.005) {
					acc_alb += t3.rgb * w3;
					hit_uv += uv3 * w3;
					acc_uv_w += w3;
					rem *= (1.0 - w3);
				}
			}
		}

		if (rem > 0.05) {
			vec3 p4 = world_p + refl_dir * 18.5;
			vec2 uv4 = (p4.xz - b_min) * b_inv;
			if (uv4.x >= 0.0 && uv4.x <= 1.0 && uv4.y >= 0.0 && uv4.y <= 1.0) {
				vec4 r4 = textureLod(global_refl_map, uv4, 0.0);
				vec4 t4 = vindigo_refl_tap_shape(r4, p4, world_p.y, 1.05);
				float w4 = t4.a * rem;
				if (w4 > 0.005) {
					acc_alb += t4.rgb * w4;
					hit_uv += uv4 * w4;
					acc_uv_w += w4;
					rem *= (1.0 - w4);
				}
			}
		}
	}

	float hit_w = 1.0 - rem;
	if (hit_w <= 0.005) {
		return vec4(0.0);
	}

	vec2 q_uv = clamp(hit_uv / max(acc_uv_w, 0.0001), vec2(0.002), vec2(0.998));
	vec3 refl_dyn = vindigo_dyn_light(q_uv, rtx);
	vec3 sky_lit = global_ambient_color.rgb * mix(1.85, 0.95, night)
	             + global_sun_color.rgb * (global_sun_color.a * (0.72 * (1.0 - overcast * 0.58) + 0.22 * night))
	             + vec3(0.60, 0.72, 0.96) * (flash * 0.55)
	             + refl_dyn * 1.45;
	vec3 lit_refl = (acc_alb / hit_w) * sky_lit;
	return vec4(lit_refl, hit_w * rtx);
}

float vindigo_ign_noise(vec2 fragcoord_xy) {
	return fract(52.9829189 * fract(dot(fragcoord_xy, vec2(0.06711056, 0.00583715)))) - 0.5;
}

// Fast sqrt-free sRGB perceptual quantization amplitude to eliminate 8-bit banding.
float vindigo_dither_amp(vec3 c) {
	float lum = max(dot(c, vec3(0.299, 0.587, 0.114)), 0.0);
	return 0.00038 + 0.0082 * ((lum + 0.03) / (lum + 0.28));
}

// Wrap-free, quadrant-bleed-free custom-mipmap sample from a 2x2 PBR atlas.
// Derivatives are evaluated on continuous unwrapped UVs by caller so fract() tile boundaries
// never trigger high-LOD spikes, and half-texel inset + clamped LOD prevent neighbor bleed.
vec4 vindigo_sample_pbr_atlas(sampler2D atlas_tex, vec2 atlas_offset, vec2 tile_uv, vec2 duv_dx, vec2 duv_dy) {
	vec2 full_sz = vec2(textureSize(atlas_tex, 0));
	vec2 quad_sz = full_sz * 0.5;
	vec2 dx_q = duv_dx * quad_sz;
	vec2 dy_q = duv_dy * quad_sz;
	float rho2 = max(dot(dx_q, dx_q), dot(dy_q, dy_q));
	float max_safe_lod = max(log2(max(quad_sz.x, 8.0)) - 3.0, 0.0);
	float lod = clamp(0.5 * log2(max(rho2, 1.0)), 0.0, max_safe_lod);
	float safe_texel = exp2(min(lod + 1.0, max_safe_lod + 1.0));
	vec2 pad = min(vec2(0.5) * safe_texel / full_sz, vec2(0.0625));
	vec2 span = vec2(0.5) - 2.0 * pad;
	vec2 uv = atlas_offset + pad + fract(tile_uv) * span;
	return textureLod(atlas_tex, uv, lod);
}

// Continuous U repeat + mip-safe clamped V sample for dedicated blade/ribbon PBR maps.
vec4 vindigo_sample_pbr_tile_u_clamp_v(sampler2D tex, vec2 tile_uv, vec2 duv_dx, vec2 duv_dy) {
	vec2 tex_sz = vec2(textureSize(tex, 0));
	vec2 dx_t = duv_dx * tex_sz;
	vec2 dy_t = duv_dy * tex_sz;
	float rho2 = max(dot(dx_t, dx_t), dot(dy_t, dy_t));
	float max_safe_lod = max(log2(max(tex_sz.y, 4.0)) - 2.0, 0.0);
	float lod = clamp(0.5 * log2(max(rho2, 1.0)), 0.0, max_safe_lod);
	float pad_v = min(0.5 * exp2(min(lod + 1.0, max_safe_lod + 1.0)) / tex_sz.y, 0.125);
	vec2 uv = vec2(tile_uv.x, clamp(tile_uv.y, pad_v, 1.0 - pad_v));
	return textureLod(tex, uv, lod);
}

// Zero-log2/exp2/textureSize/dFdx/unskew 60-deg Trixel PBR lookup inside a 64x64 atlas (32x32 quadrants).
vec4 vindigo_sample_trixel_atlas(sampler2D atlas_tex, vec2 atlas_offset, vec2 tile_uv, float tri_res) {
	vec2 s = tile_uv * tri_res;
	s += vec2((s.x + s.y) * 0.3660254);
	vec2 i = floor(s);
	vec2 f = s - i;
	float upper = step(f.x, f.y);
	vec2 uv_q = vec2(
		fract(i.x * 0.0625) * 0.5 + (upper + 0.5) * 0.015625,
		fract(i.y * 0.03125) * 0.5 + 0.0078125
	);
	return textureLod(atlas_tex, atlas_offset + uv_q, 0.0);
}

// 60-degree equilateral triangle lattice -> returns unskewed triangle centroid for non-repeating V strips.
vec2 _vindigo_trixel_grid(vec2 p) {
	vec2 s = p + (p.x + p.y) * 0.3660254;
	vec2 i = floor(s);
	vec2 f = s - i;
	float upper = step(f.x, f.y);
	vec2 sc = i + mix(vec2(0.666667, 0.333333), vec2(0.333333, 0.666667), upper);
	return sc - (sc.x + sc.y) * 0.2113249;
}

// Zero-log2/exp2/textureSize/dFdx Trixel PBR lookup for dedicated 64x32 grass strip.
vec4 vindigo_sample_trixel_grass(sampler2D tex, vec2 tile_uv) {
	const float TRIXEL_G_RES = 10.0;
	vec2 p_c = _vindigo_trixel_grid(tile_uv * TRIXEL_G_RES);
	vec2 t_uv = fract(p_c * (1.0 / TRIXEL_G_RES));
	vec2 uv = vec2((floor(t_uv.x * 63.999) + 0.5) * (1.0 / 64.0), (floor(clamp(t_uv.y, 0.0, 0.999) * 31.999) + 0.5) * (1.0 / 32.0));
	return textureLod(tex, uv, 0.0);
}
