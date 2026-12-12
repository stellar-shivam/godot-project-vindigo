shader_type sky;

uniform vec3 sky_top_color : source_color = vec3(0.385, 0.454, 0.55);
uniform vec3 sky_horizon_color : source_color = vec3(0.646, 0.656, 0.67);
uniform float sky_curve : hint_range(0.0, 1.0) = 0.15;
uniform vec3 ground_horizon_color : source_color = vec3(0.646, 0.656, 0.67);
uniform vec3 ground_bottom_color : source_color = vec3(0.2, 0.169, 0.133);
uniform float ground_curve : hint_range(0.0, 1.0) = 0.02;
uniform float sun_angle_max = 0.5235;
uniform float sun_curve : hint_range(0.0, 1.0) = 0.15;

// CLOUDS
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.45;
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float cloud_speed = 0.02;
uniform float cloud_scale = 1.0;

global uniform sampler2D global_cloud_noise : filter_linear, repeat_enable, hint_default_white;
global uniform vec4 global_weather;       // r=rain, g=wetness, b=wind_strength, a=overcast
global uniform vec4 global_wind;          // rg=wind_dir.xz, b=wind_phase, a=lightning_flash
global uniform vec4 global_sun_dir;       // rgb=dir toward sun, a=sun_glow
global uniform float global_rtx_strength;
global uniform vec4 global_cloud_uv;      // xy=integrated cloud UV offset, z=wind_angle_rad

// Fast periodic hash without mod() instructions
float hash(vec2 p) {
	p -= floor(p * 0.00346020761) * 289.0;
	p = fract(p * vec2(233.14, 113.14));
	p += dot(p, p.yx + 19.19);
	return fract(p.x * p.y);
}

// Mobile-friendly 2D value noise
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);

	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));

	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void sky() {
	float ey = clamp(EYEDIR.y, -1.0, 1.0);
	float ay = abs(ey);
	// Rational asin approximation avoids expensive per-pixel acos() across fullscreen sky
	float v_norm = 1.0 - sqrt(max(1.0 - ay, 0.0)) * (0.9999573 - 0.1350365 * ay + 0.0472760 * ay * ay - 0.0119235 * ay * ay * ay);
	float oms = clamp(1.0 - v_norm, 0.0, 1.0);
	float oms2 = oms * oms;
	float sky_exp = 1.0 / max(sky_curve, 0.0001);
	float sky_blend = (abs(sky_exp - 4.0) < 0.05) ? (1.0 - oms2 * oms2) : clamp(1.0 - pow(max(oms, 0.0001), sky_exp), 0.0, 1.0);
	vec3 sky_color = mix(sky_horizon_color, sky_top_color, sky_blend);

	if (ey < 0.0) {
		float g_exp = 1.0 / max(ground_curve, 0.0001);
		float gc = oms;
		float gc2 = gc * gc;
		float g_pow = (abs(g_exp - 10.0) < 0.1) ? ((gc2 * gc2) * (gc2 * gc2) * gc2) : pow(max(gc, 0.0001), g_exp);
		sky_color = mix(ground_horizon_color, ground_bottom_color, clamp(1.0 - g_pow, 0.0, 1.0));
	}

	float overcast = clamp(global_weather.a, 0.0, 1.0);
	float flash = max(global_wind.a, 0.0);
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float clear_sun = smoothstep(0.0, 0.06, global_sun_dir.a) * (1.0 - overcast * 0.90);

	// --- SUN & MOON (drawn behind clouds so clouds softly veil the sun) ---
	float ed = 0.0;
	if (LIGHT0_ENABLED) {
		float d_sun = dot(LIGHT0_DIRECTION, EYEDIR);
		ed = max(d_sun, 0.0);
		float cos_lim = cos(sun_angle_max);
		if (d_sun > cos_lim) {
			float sun_angle = acos(clamp(d_sun, -1.0, 1.0));
			float glow_blend = clamp((sun_angle - LIGHT0_SIZE) / max(sun_angle_max - LIGHT0_SIZE, 0.0001), 0.0, 1.0);
			float glow = clamp(pow(max(1.0 - glow_blend, 0.0001), 1.0 / max(sun_curve, 0.0001)), 0.0, 1.0);
			float disc = smoothstep(LIGHT0_SIZE + 0.002, LIGHT0_SIZE, sun_angle);
			float total_sun = max(glow, disc);
			sky_color += LIGHT0_COLOR * (total_sun * LIGHT0_ENERGY);
		}
		// B1: Wide analytical solar corona & golden-hour horizon scatter behind clouds
		if (clear_sun > 0.01 && ed > 0.10) {
			float ed2 = ed * ed;
			float ed4 = ed2 * ed2;
			float ed8 = ed4 * ed4;
			float ed32 = ed8 * ed8 * ed8 * ed8;
			float sun_low = clamp(1.0 - LIGHT0_DIRECTION.y * 2.2, 0.0, 1.0);
			float hor_band = smoothstep(0.48, -0.05, EYEDIR.y);
			float corona_back = ed4 * 0.22 + ed8 * 0.38 + ed32 * 0.65;
			float hor_scatter = ed4 * 0.35 * sun_low * hor_band;
			sky_color += mix(LIGHT0_COLOR, vec3(1.0, 0.82, 0.48), 0.45 * sun_low) * ((corona_back + hor_scatter) * clear_sun * mix(0.75, 1.0, rtx) * LIGHT0_ENERGY);
		}
	}

	float cov = mix(cloud_coverage, 0.94, overcast);

	// --- STYLIZED DOME CLOUDS & THUNDERSTORM DECK ---
	float cloud_alpha = 0.0;
	if (EYEDIR.y > 0.01 && (cov > 0.005 || overcast > 0.05)) {
		float hor_luma = dot(sky_horizon_color, vec3(0.299, 0.587, 0.114));
		float day_amb = smoothstep(0.14, 0.58, sqrt(max(hor_luma, 0.0)));

		// Subtle crisp stars on clear nights behind clouds
		if (day_amb < 0.45 && overcast < 0.85 && EYEDIR.y > 0.04) {
			vec2 suv = EYEDIR.xz / (EYEDIR.y + 0.35) * 44.0;
			vec2 sid = floor(suv);
			vec2 sf = fract(suv) - 0.5;
			float sh = hash(sid);
			if (sh > 0.966) {
				float sd2 = dot(sf, sf);
				float star = max(1.0 - sd2 * 64.0, 0.0);
				float star2 = star * star;
				float twinkle = 0.68 + 0.32 * sin(TIME * 2.1 + sh * 317.0);
				float night_star_mask = (1.0 - day_amb / 0.45) * (1.0 - overcast) * smoothstep(0.04, 0.25, EYEDIR.y);
				vec3 star_col = mix(vec3(0.75, 0.86, 1.0), vec3(1.0, 0.94, 0.82), fract(sh * 53.0));
				sky_color += star_col * (star2 * twinkle * night_star_mask * 0.78);
			}
		}

		// Curved dome projection prevents horizon stretching near EYEDIR.y -> 0
		vec2 cloud_uv = EYEDIR.xz / (EYEDIR.y + 0.16) * (cloud_scale * 3.0);
		float wl2 = dot(global_wind.rg, global_wind.rg);
		vec2 wind_dir = (wl2 > 0.01) ? (global_wind.rg * inversesqrt(wl2)) : vec2(0.86, 0.51);
		vec2 move = (global_cloud_uv.w > 0.5) ? global_cloud_uv.xy : (wind_dir * (TIME * cloud_speed * 0.08));

		vec2 p1 = cloud_uv + move;
		float n = textureLod(global_cloud_noise, p1 * 0.015625, 0.0).r;
		float edge = mix(0.76, 0.24, cov);
		float edge_soft = mix(0.065, 0.135, overcast);
		float cloud_mask = smoothstep(edge, edge + edge_soft, n);
		float horizon_fade = smoothstep(0.02, 0.24, EYEDIR.y);
		cloud_mask *= horizon_fade;

		if (cloud_mask > 0.001 || flash > 0.02) {
			vec3 sun_lit = vec3(1.0);
			float sun_lining = 0.0;
			if (LIGHT0_ENABLED) {
				float sun_low = 1.0 - clamp(LIGHT0_DIRECTION.y, 0.0, 1.0);
				sun_lit = mix(vec3(1.0), LIGHT0_COLOR, 0.38 * sun_low);
				float ed = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
				float ed2 = ed * ed;
				sun_lining = (ed2 * ed2 * ed2) * LIGHT0_ENERGY * day_amb * 0.22 * (1.0 - overcast * 0.7);
			}

			vec3 day_lit = clamp(cloud_color * sun_lit * vec3(0.96, 0.98, 1.0) + LIGHT0_COLOR * sun_lining, vec3(0.0), vec3(1.15));
			day_lit = mix(day_lit, vec3(0.48, 0.53, 0.60), overcast * 0.66);
			vec3 day_shad = mix(sky_horizon_color, sky_top_color, 0.24) * cloud_color * 0.90;
			day_shad = mix(day_shad, vec3(0.28, 0.32, 0.39), overcast * 0.72);

			vec3 night_lit = mix(sky_horizon_color * 1.20 + vec3(0.0012, 0.0018, 0.0032), vec3(0.08, 0.10, 0.15), overcast * 0.55);
			vec3 night_shad = mix(mix(sky_top_color, sky_horizon_color, 0.30), vec3(0.03, 0.04, 0.065), overcast * 0.70);

			vec3 c_lit = mix(night_lit, day_lit, day_amb);
			vec3 c_shad = mix(night_shad, day_shad, day_amb);

			float vol = smoothstep(edge - 0.035, edge + mix(0.105, 0.16, overcast), n);
			vec3 dynamic_cloud_color = mix(c_shad, c_lit, vol);

			float bolt_glow = 0.0;
			if (flash > 0.01) {
				vec2 dir_h = normalize(EYEDIR.xz + vec2(0.0001));
				vec2 storm_dir = normalize(vec2(-wind_dir.y * 0.55 - wind_dir.x * 0.83, wind_dir.x * 0.55 - wind_dir.y * 0.83));
				float front_cone = smoothstep(-0.2, 0.92, dot(dir_h, storm_dir));
				float sheet = (0.35 + 0.65 * vol) * front_cone * flash;
				dynamic_cloud_color += vec3(0.72, 0.84, 1.0) * sheet;

				if (flash > 0.12 && EYEDIR.y > 0.015 && EYEDIR.y < 0.46) {
					float side_off = dot(dir_h, vec2(-storm_dir.y, storm_dir.x));
					float zig = (vnoise(vec2(EYEDIR.y * 19.0 + 2.3, 1.7)) - 0.5) * 0.085
							  + (vnoise(vec2(EYEDIR.y * 47.0, 5.1)) - 0.5) * 0.032;
					float dist_bolt = abs(side_off - zig);
					float y_mask = smoothstep(0.015, 0.07, EYEDIR.y) * (1.0 - smoothstep(0.22, 0.44, EYEDIR.y));
					bolt_glow = (exp(-dist_bolt * 220.0) * 1.45 + exp(-dist_bolt * 28.0) * 0.44 + exp(-dist_bolt * 8.5) * (0.18 * rtx)) * y_mask * front_cone * flash;
				}
			}

			float opacity = mix(0.50, 0.92, day_amb);
			cloud_alpha = cloud_mask * mix(opacity, 0.97, overcast);
			sky_color = mix(sky_color, clamp(dynamic_cloud_color, 0.0, 1.3), cloud_alpha);
			sky_color += vec3(0.88, 0.94, 1.0) * (bolt_glow * 1.55);
		}
	}

	// --- A1 + B1: CREPUSCULAR SKY GOD RAYS & FORWARD CORONA BLOOM (0 extra passes) ---
	if (LIGHT0_ENABLED && rtx > 0.01 && clear_sun > 0.01 && ed > 0.08 && EYEDIR.y > -0.08) {
		vec3 ref_up = (abs(LIGHT0_DIRECTION.y) < 0.96) ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
		vec3 s_right = normalize(cross(ref_up, LIGHT0_DIRECTION));
		vec3 s_up = cross(LIGHT0_DIRECTION, s_right);
		vec2 d_sun = vec2(dot(EYEDIR, s_right), dot(EYEDIR, s_up));
		float d2 = dot(d_sun, d_sun);
		vec2 dir2d = d_sun * inversesqrt(max(d2, 1e-5));
		float r_ang = sqrt(d2);

		vec2 ray_drift = vec2(TIME * 0.025, -TIME * 0.018);
		float rn1 = vnoise(dir2d * 6.5 + ray_drift);
		float rn2 = vnoise(dir2d * 14.0 - ray_drift * 1.4);
		float rays = clamp((rn1 * 0.62 + rn2 * 0.38 - 0.32) * 2.15, 0.0, 1.0);
		rays *= rays;

		float ed2 = ed * ed;
		float ed4 = ed2 * ed2;
		float ed8 = ed4 * ed4;
		float ed32 = ed8 * ed8 * ed8 * ed8;
		float disc_guard = smoothstep(0.012, 0.080, r_ang);
		float cloud_block = 1.0 - cloud_alpha * 0.58;
		float edge_scatter = mix(0.75, 1.15, clamp(cloud_alpha * (1.0 - cloud_alpha) * 4.0, 0.0, 1.0));
		float ray_lum = rays * ed4 * disc_guard * cloud_block * edge_scatter * 0.24;
		float sun_bloom = (ed8 * 0.14 + ed32 * 0.38) * (1.0 - cloud_alpha * 0.62);

		float above_hor = smoothstep(-0.07, 0.12, EYEDIR.y);
		vec3 bloom_col = mix(vec3(1.0, 0.85, 0.56), LIGHT0_COLOR, 0.55);
		sky_color += bloom_col * ((ray_lum + sun_bloom) * above_hor * clear_sun * rtx * LIGHT0_ENERGY);
	}

	// --- GAMMA-CALIBRATED DITHERING / COLOR BANDING FIX (IGN) ---
	float ign = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float d = ign - 0.5;
	vec3 d_step = vec3(0.00035) + 0.0085 * sqrt(max(sky_color, vec3(0.0)));
	sky_color = max(sky_color + d * d_step, vec3(0.0));

	COLOR = sky_color;
}
