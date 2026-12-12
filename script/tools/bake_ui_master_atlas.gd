extends SceneTree

const MASTER_PATH := "res://texture/ui_master_atlas.png"
const ATLAS_SZ := 1024

func _init() -> void:
	print("--- Baking Master UI Atlas (1024x1024 RGBA8) ---")
	var img := Image.create(ATLAS_SZ, ATLAS_SZ, false, Image.FORMAT_RGBA8)
	
	# 1. Joystick Base (256x256 at 0, 0)
	_draw_circle_ring(img, 0, 0, 256, 256,
		Color(0.12, 0.10, 0.08, 0.65), # Fill
		Color(0.85, 0.72, 0.50, 0.40), # Rim
		0.86, 0.04
	)
	
	# 2. Joystick Tip (128x128 at 256, 0)
	_draw_circle_ring(img, 256, 0, 128, 128,
		Color(0.24, 0.20, 0.16, 0.85),
		Color(0.96, 0.88, 0.72, 0.80),
		0.78, 0.06
	)
	
	# 3. Touch Badges (128x128 each at row y=0 and y=256)
	var touch_badges = {
		"touch_hand": Vector2i(384, 0),
		"touch_sprint": Vector2i(512, 0),
		"touch_crouch": Vector2i(640, 0),
		"touch_jump": Vector2i(768, 0),
		"touch_gear": Vector2i(896, 0),
		"touch_close": Vector2i(0, 256),
		"touch_flashlight": Vector2i(128, 256),
	}
	
	for kind in touch_badges:
		var pos: Vector2i = touch_badges[kind]
		_bake_touch_badge(img, pos.x, pos.y, 128, kind.replace("touch_", ""))
		
	# 4. 9-Slice Panels & Slots (128x128 each at y=256)
	# Warm default panel (256, 256)
	_bake_9slice_panel(img, 256, 256, 128, 128,
		Color(0.115, 0.098, 0.082, 0.88), # Dark wood/glass fill
		Color(0.78, 0.66, 0.48, 0.45),    # Warm border
		22.0, 3.5
	)
	# Health subtle red panel (768, 256)
	_bake_9slice_panel(img, 768, 256, 128, 128,
		Color(0.125, 0.092, 0.085, 0.88),
		Color(0.92, 0.36, 0.38, 0.45),
		22.0, 3.5
	)
	# Hotbar Slot (384, 256)
	_bake_9slice_panel(img, 384, 256, 128, 128,
		Color(0.14, 0.12, 0.10, 0.85),
		Color(0.85, 0.72, 0.50, 0.55),
		20.0, 4.0
	)
	
	# 5. Bars (256x64 and 256x32)
	# Bar track (512, 256, 256, 64)
	_bake_9slice_bar(img, 512, 256, 256, 64,
		Color(0.055, 0.045, 0.038, 0.75),
		Color(0.78, 0.66, 0.48, 0.35),
		12.0, 2.5
	)
	# Bar fill white (512, 320, 256, 64)
	_bake_9slice_bar(img, 512, 320, 256, 64,
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 1.0),
		10.0, 0.0
	)
	
	# Pre-colored bar fills (y=384, height=32, 256 wide)
	# Health fill (0, 384)
	_bake_9slice_bar(img, 0, 384, 256, 32,
		Color(0.92, 0.32, 0.34, 0.98), Color(1.0, 0.55, 0.58, 0.90), 8.0, 1.5
	)
	# Food fill (256, 384)
	_bake_9slice_bar(img, 256, 384, 256, 32,
		Color(0.96, 0.62, 0.28, 0.98), Color(1.0, 0.80, 0.50, 0.90), 8.0, 1.5
	)
	# Water fill (512, 384)
	_bake_9slice_bar(img, 512, 384, 256, 32,
		Color(0.32, 0.78, 0.96, 0.98), Color(0.65, 0.90, 1.0, 0.90), 8.0, 1.5
	)
	# Stamina fill (768, 384)
	_bake_9slice_bar(img, 768, 384, 256, 32,
		Color(0.96, 0.78, 0.36, 0.98), Color(1.0, 0.92, 0.60, 0.90), 8.0, 1.5
	)
	
	# 6. Knob & Aim dot (y=256)
	_draw_circle_ring(img, 896, 256, 64, 64,
		Color(0.98, 0.92, 0.78, 1.0), Color(0.55, 0.42, 0.24, 1.0), 0.82, 0.12
	)
	# White pixel & Aim Plus Crosshair (960, 256, 64, 64)
	_draw_crosshair_plus(img, 960, 256, 64, 64,
		Color(1.0, 1.0, 1.0, 0.95), Color(0.02, 0.02, 0.02, 0.85)
	)
	# Safe 8x8 pure white patch at 1016, 312
	for py in range(312, 320):
		for px in range(1016, 1024):
			img.set_pixel(px, py, Color.WHITE)
			
	# 7. Pre-colored 64x64 HUD Glyphs (y=448)
	var glyphs = {
		"heart": { "pos": Vector2i(0, 448), "col": Color(0.92, 0.32, 0.34, 1.0) },
		"apple": { "pos": Vector2i(64, 448), "col": Color(0.96, 0.62, 0.28, 1.0) },
		"droplet": { "pos": Vector2i(128, 448), "col": Color(0.36, 0.80, 0.97, 1.0) },
		"thermo": { "pos": Vector2i(192, 448), "col": Color(0.60, 0.85, 0.62, 1.0) },
		"bolt": { "pos": Vector2i(256, 448), "col": Color(0.96, 0.78, 0.36, 1.0) },
		"stick": { "pos": Vector2i(320, 448), "col": Color(0.82, 0.70, 0.52, 1.0) },
		"pole": { "pos": Vector2i(384, 448), "col": Color(0.86, 0.76, 0.58, 1.0) },
		"bucket": { "pos": Vector2i(448, 448), "col": Color(0.80, 0.68, 0.50, 1.0) },
		"cooked_fruit": { "pos": Vector2i(512, 448), "col": Color(0.95, 0.56, 0.25, 1.0) },
		"backpack": { "pos": Vector2i(576, 448), "col": Color(0.82, 0.62, 0.42, 1.0) },
		"hand": { "pos": Vector2i(640, 448), "col": Color(0.965, 0.935, 0.86, 1.0) },
		"flashlight": { "pos": Vector2i(704, 448), "col": Color(0.96, 0.82, 0.40, 1.0) },
	}
	
	for k in glyphs:
		var info: Dictionary = glyphs[k]
		var p: Vector2i = info["pos"]
		var c: Color = info["col"]
		_bake_hud_glyph_colored(img, p.x, p.y, 64, k, c)
		
	# Also bake white versions at legacy y=384 (64x64) for fallback
	var legacy_glyphs = ["heart", "apple", "droplet", "thermo", "bolt", "stick", "pole", "bucket", "cooked_fruit", "backpack", "hand", "flashlight"]
	for i in legacy_glyphs.size():
		var k = legacy_glyphs[i]
		# Only if not conflicting with bar fills! Wait, bar fills occupy y=384!
		# Let's put legacy white glyphs at y=512 (64x64)!
		_bake_hud_glyph_colored(img, i * 64, 512, 64, k, Color.WHITE)
		
	var err = img.save_png(MASTER_PATH)
	if err == OK:
		print("SUCCESS: Master atlas baked to %s" % MASTER_PATH)
	else:
		print("ERROR saving master atlas: %d" % err)
	quit(0)

# --- Drawing Helpers ---

static func _sd_segment(p: Vector2, a: Vector2, b: Vector2, r: float) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / maxf(ba.dot(ba), 0.0001), 0.0, 1.0)
	return (pa - ba * h).length() - r

static func _sd_box(p: Vector2, half_ext: Vector2) -> float:
	var d := Vector2(absf(p.x) - half_ext.x, absf(p.y) - half_ext.y)
	return Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0)

static func _draw_crosshair_plus(img: Image, ox: int, oy: int, w: int, h: int, fill_col: Color, border_col: Color) -> void:
	var half_w := float(w) * 0.5
	var half_h := float(h) * 0.5
	var aa := 2.0 / half_w
	var border_w := 0.08
	for py in h:
		var v := (float(py) + 0.5) / half_h - 1.0
		for px in w:
			# Skip the reserved 8x8 pure white patch at top-right (px >= 56, py >= 56)
			if px >= 56 and py >= 56:
				continue
			var u := (float(px) + 0.5) / half_w - 1.0
			var p := Vector2(u, v)
			# Plus arms: horizontal bar + vertical bar
			var d_h := _sd_box(p, Vector2(0.52, 0.095)) - 0.02
			var d_v := _sd_box(p, Vector2(0.095, 0.52)) - 0.02
			var d: float = minf(d_h, d_v)
			
			var border_alpha := clampf(1.0 - smoothstep(-aa, aa, d), 0.0, 1.0)
			var fill_alpha := clampf(1.0 - smoothstep(-aa, aa, d + border_w), 0.0, 1.0)
			
			if border_alpha > 0.005:
				var c := border_col
				c.a *= border_alpha
				if fill_alpha > 0.005:
					c = c.lerp(fill_col, fill_alpha)
					c.a = maxf(c.a, fill_col.a * fill_alpha)
				img.set_pixel(ox + px, oy + py, c)

static func _draw_circle_ring(img: Image, ox: int, oy: int, w: int, h: int, fill: Color, rim: Color, r_frac: float, rim_thick: float) -> void:
	var half_w := float(w) * 0.5
	var half_h := float(h) * 0.5
	var aa := 2.2 / half_w
	for py in h:
		var v := (float(py) + 0.5) / half_h - 1.0
		for px in w:
			var u := (float(px) + 0.5) / half_w - 1.0
			var r := Vector2(u, v).length()
			if r > 1.0:
				continue
			var mask := clampf(1.0 - smoothstep(r_frac - aa, r_frac + aa, r), 0.0, 1.0)
			var rim_mask := clampf(1.0 - absf(r - r_frac) / maxf(rim_thick, 0.01), 0.0, 1.0)
			var col := fill.lerp(rim, rim_mask * 0.85)
			col.a *= mask
			if col.a > 0.003:
				img.set_pixel(ox + px, oy + py, col)

static func _bake_touch_badge(img: Image, ox: int, oy: int, sz: int, kind: String) -> void:
	var half := float(sz) * 0.5
	var glyph_fn := _get_touch_glyph_sdf(kind)
	var is_small := (kind == "close")
	
	for py in sz:
		var v := (float(py) + 0.5) / half - 1.0
		for px in sz:
			var u := (float(px) + 0.5) / half - 1.0
			var r := Vector2(u, v).length()
			if r > 0.99:
				continue
				
			var fill_r := 0.86
			var fill_mask := clampf(1.0 - smoothstep(fill_r - 0.025, fill_r + 0.025, r), 0.0, 1.0)
			var rim_band := clampf(1.0 - absf(r - (fill_r - 0.025)) * 24.0, 0.0, 1.0)
			var sh_a := clampf(1.0 - smoothstep(fill_r - 0.04, 0.96, Vector2(u, v - 0.035).length()), 0.0, 1.0) * 0.34
			var sheen := clampf(0.55 - v * 0.32, 0.15, 0.85)
			var bg_c := Color(0.16, 0.135, 0.11, 0.72).lerp(Color(0.28, 0.24, 0.19, 0.82), sheen)
			if is_small:
				bg_c = Color(0.26, 0.13, 0.11, 0.88)
			var rim_c := Color(0.95, 0.88, 0.74, 0.75)
			
			var g_dist: float = float(glyph_fn.call(u * 1.18, v * 1.18))
			var glyph_mask := clampf(1.0 - smoothstep(-0.035, 0.035, g_dist), 0.0, 1.0)
			var glyph_c := Color(0.98, 0.955, 0.88, 0.98)
			
			var out_c := Color(0.04, 0.03, 0.02, sh_a)
			if fill_mask > 0.001:
				var base_alpha := maxf(out_c.a, bg_c.a * fill_mask)
				out_c = Color(bg_c.r, bg_c.g, bg_c.b, base_alpha)
			if rim_band > 0.001:
				out_c = out_c.lerp(Color(rim_c.r, rim_c.g, rim_c.b, maxf(out_c.a, rim_c.a)), rim_band)
			if glyph_mask > 0.001:
				out_c = out_c.lerp(Color(glyph_c.r, glyph_c.g, glyph_c.b, maxf(out_c.a, glyph_c.a)), glyph_mask)
				
			if out_c.a > 0.004:
				img.set_pixel(ox + px, oy + py, out_c)

static func _bake_9slice_panel(img: Image, ox: int, oy: int, w: int, h: int, fill: Color, border: Color, radius: float, border_w: float) -> void:
	for py in h:
		for px in w:
			var p := Vector2(float(px) + 0.5, float(py) + 0.5)
			var half_size := Vector2(float(w) * 0.5, float(h) * 0.5)
			var p_center := p - half_size
			var inner_half := half_size - Vector2(radius, radius)
			var d := _sd_box(p_center, inner_half) - radius
			
			var mask := clampf(1.0 - smoothstep(-1.2, 1.2, d), 0.0, 1.0)
			if mask <= 0.001:
				continue
			var b_mask := clampf(1.0 - absf(d + border_w * 0.5) / (border_w * 0.5 + 0.8), 0.0, 1.0)
			var c := fill.lerp(border, b_mask)
			c.a *= mask
			img.set_pixel(ox + px, oy + py, c)

static func _bake_9slice_bar(img: Image, ox: int, oy: int, w: int, h: int, fill: Color, border: Color, radius: float, border_w: float) -> void:
	_bake_9slice_panel(img, ox, oy, w, h, fill, border, radius, border_w)

static func _bake_hud_glyph_colored(img: Image, ox: int, oy: int, sz: int, kind: String, col: Color) -> void:
	var half := float(sz) * 0.5
	var glyph_fn := _get_hud_glyph_sdf(kind)
	var aa := 2.2 / half
	for py in sz:
		var v := (float(py) + 0.5) / half - 1.0
		for px in sz:
			var u := (float(px) + 0.5) / half - 1.0
			var d: float = float(glyph_fn.call(u, v))
			var a := clampf(1.0 - smoothstep(-aa, aa, d), 0.0, 1.0)
			if a > 0.004:
				var c := Color(col.r, col.g, col.b, col.a * a)
				img.set_pixel(ox + px, oy + py, c)

static func _get_touch_glyph_sdf(kind: String) -> Callable:
	match kind:
		"flashlight":
			return func(u: float, v: float) -> float:
				var cs := 0.70710678
				var rx := u * cs - v * cs
				var ry := u * cs + v * cs
				var p := Vector2(rx, ry)
				var handle := _sd_box(p - Vector2(-0.18, 0.0), Vector2(0.24, 0.11)) - 0.03
				var head := _sd_segment(p, Vector2(0.06, 0.0), Vector2(0.22, 0.0), lerpf(0.11, 0.21, clampf((p.x - 0.06) / 0.16, 0.0, 1.0)))
				var r1 := _sd_segment(p, Vector2(0.36, 0.0), Vector2(0.56, 0.0), 0.04)
				var r2 := _sd_segment(p, Vector2(0.33, -0.14), Vector2(0.52, -0.25), 0.036)
				var r3 := _sd_segment(p, Vector2(0.33, 0.14), Vector2(0.52, 0.25), 0.036)
				return minf(minf(handle, head), minf(r1, minf(r2, r3)))
		"sprint":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var c1 := minf(
					_sd_segment(p, Vector2(-0.34, -0.28), Vector2(-0.08, 0.0), 0.068),
					_sd_segment(p, Vector2(-0.34, 0.28), Vector2(-0.08, 0.0), 0.068)
				)
				var c2 := minf(
					_sd_segment(p, Vector2(0.02, -0.30), Vector2(0.30, 0.0), 0.068),
					_sd_segment(p, Vector2(0.02, 0.30), Vector2(0.30, 0.0), 0.068)
				)
				return minf(c1, c2)
		"crouch":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var top_ch := minf(
					_sd_segment(p, Vector2(-0.28, -0.34), Vector2(0.0, -0.10), 0.062),
					_sd_segment(p, Vector2(0.28, -0.34), Vector2(0.0, -0.10), 0.062)
				)
				var bot_ch := minf(
					_sd_segment(p, Vector2(-0.30, -0.06), Vector2(0.0, 0.18), 0.062),
					_sd_segment(p, Vector2(0.30, -0.06), Vector2(0.0, 0.18), 0.062)
				)
				var base_bar := _sd_segment(p, Vector2(-0.26, 0.42), Vector2(0.26, 0.42), 0.055)
				return minf(minf(top_ch, bot_ch), base_bar)
		"jump":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var c1 := minf(
					_sd_segment(p, Vector2(-0.30, 0.14), Vector2(0.0, -0.14), 0.068),
					_sd_segment(p, Vector2(0.30, 0.14), Vector2(0.0, -0.14), 0.068)
				)
				var c2 := minf(
					_sd_segment(p, Vector2(-0.30, 0.38), Vector2(0.0, 0.10), 0.068),
					_sd_segment(p, Vector2(0.30, 0.38), Vector2(0.0, 0.10), 0.068)
				)
				return minf(c1, c2)
		"gear":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var r := p.length()
				var ring := absf(r - 0.42) - 0.10
				var ang := atan2(p.y, p.x)
				var tooth := cos(ang * 6.0) * 0.12
				var gear_r := 0.44 + tooth
				var teeth := r - gear_r
				return maxf(minf(ring, teeth), -(r - 0.22))
		"close":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var d1 := _sd_segment(p, Vector2(-0.34, -0.34), Vector2(0.34, 0.34), 0.08)
				var d2 := _sd_segment(p, Vector2(-0.34, 0.34), Vector2(0.34, -0.34), 0.08)
				return minf(d1, d2)
		"hand", _:
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var palm := _sd_box(p - Vector2(0.0, 0.10), Vector2(0.22, 0.24)) - 0.06
				var thumb := _sd_segment(p, Vector2(-0.20, 0.16), Vector2(-0.38, -0.06), 0.08)
				var f1 := _sd_segment(p, Vector2(-0.14, -0.08), Vector2(-0.14, -0.48), 0.065)
				var f2 := _sd_segment(p, Vector2(-0.04, -0.08), Vector2(-0.04, -0.56), 0.065)
				var f3 := _sd_segment(p, Vector2(0.06, -0.08), Vector2(0.06, -0.52), 0.065)
				var f4 := _sd_segment(p, Vector2(0.16, -0.08), Vector2(0.16, -0.42), 0.065)
				return minf(minf(palm, thumb), minf(minf(f1, f2), minf(f3, f4)))

static func _get_hud_glyph_sdf(kind: String) -> Callable:
	match kind:
		"heart":
			return func(u: float, v: float) -> float:
				var x := absf(u) * 1.10
				var y := (-v) * 1.10 + 0.60
				if y + x > 1.0:
					return Vector2(x - 0.25, y - 0.75).length() - 0.35355
				var d1 := Vector2(x, y - 1.0).length()
				var m := 0.5 * maxf(x + y, 0.0)
				var d2 := Vector2(x - m, y - m).length()
				return minf(d1, d2) * (1.0 if x > y else -1.0)
		"apple":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var body := minf((p - Vector2(-0.22, 0.06)).length() - 0.48, (p - Vector2(0.22, 0.06)).length() - 0.48)
				body = maxf(body, (p.y - 0.62) * 0.9)
				var stem := _sd_segment(p, Vector2(0.0, -0.34), Vector2(0.14, -0.74), 0.085)
				var leaf := _sd_segment(p, Vector2(0.10, -0.58), Vector2(0.46, -0.68), 0.11)
				return minf(body, minf(stem, leaf))
		"droplet":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var base_c := (p - Vector2(0.0, 0.24)).length() - 0.52
				var cone := _sd_segment(p, Vector2(0.0, -0.70), Vector2(0.0, 0.20), lerpf(0.06, 0.50, clampf((p.y + 0.70) / 0.90, 0.0, 1.0)))
				return minf(base_c, cone)
		"thermo":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var tube := _sd_segment(p, Vector2(0.0, -0.68), Vector2(0.0, 0.36), 0.20)
				var bulb := (p - Vector2(0.0, 0.46)).length() - 0.36
				var ticks := minf(
					_sd_segment(p, Vector2(0.26, -0.45), Vector2(0.46, -0.45), 0.055),
					minf(
						_sd_segment(p, Vector2(0.26, -0.18), Vector2(0.42, -0.18), 0.055),
						_sd_segment(p, Vector2(0.26, 0.09), Vector2(0.46, 0.09), 0.055)
					)
				)
				return minf(minf(tube, bulb), ticks)
		"bolt":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var s1 := _sd_segment(p, Vector2(0.22, -0.78), Vector2(-0.34, 0.02), 0.14)
				var s2 := _sd_segment(p, Vector2(-0.34, 0.02), Vector2(0.26, 0.02), 0.13)
				var s3 := _sd_segment(p, Vector2(0.26, 0.02), Vector2(-0.22, 0.78), 0.14)
				return minf(s1, minf(s2, s3))
		"stick":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var main_b := _sd_segment(p, Vector2(-0.62, 0.56), Vector2(0.62, -0.56), 0.13)
				var twig1 := _sd_segment(p, Vector2(-0.08, 0.08), Vector2(0.06, -0.46), 0.08)
				var twig2 := _sd_segment(p, Vector2(0.18, -0.16), Vector2(0.58, -0.02), 0.08)
				return minf(main_b, minf(twig1, twig2))
		"pole":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var shaft := _sd_segment(p, Vector2(-0.45, 0.65), Vector2(0.40, -0.55), 0.09)
				var hook := _sd_segment(p, Vector2(0.40, -0.55), Vector2(0.20, -0.72), 0.09)
				return minf(shaft, hook)
		"bucket":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var rim := _sd_segment(p, Vector2(-0.42, -0.32), Vector2(0.42, -0.32), 0.08)
				var left_wall := _sd_segment(p, Vector2(-0.40, -0.30), Vector2(-0.28, 0.44), 0.08)
				var right_wall := _sd_segment(p, Vector2(0.40, -0.30), Vector2(0.28, 0.44), 0.08)
				var bottom := _sd_segment(p, Vector2(-0.28, 0.44), Vector2(0.28, 0.44), 0.08)
				var handle := _sd_segment(p, Vector2(-0.35, -0.32), Vector2(0.0, -0.68), 0.055)
				var handle2 := _sd_segment(p, Vector2(0.35, -0.32), Vector2(0.0, -0.68), 0.055)
				return minf(minf(rim, bottom), minf(minf(left_wall, right_wall), minf(handle, handle2)))
		"flashlight":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var handle := _sd_box(p - Vector2(-0.16, 0.0), Vector2(0.22, 0.10)) - 0.02
				var head := _sd_segment(p, Vector2(0.06, 0.0), Vector2(0.25, 0.0), lerpf(0.10, 0.22, clampf((p.x - 0.06) / 0.19, 0.0, 1.0)))
				var beam := _sd_segment(p, Vector2(0.38, 0.0), Vector2(0.55, 0.0), 0.05)
				return minf(handle, minf(head, beam))
		"cooked_fruit":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var body := (p - Vector2(0.0, 0.10)).length() - 0.44
				var steam1 := _sd_segment(p, Vector2(-0.12, -0.42), Vector2(-0.06, -0.68), 0.05)
				var steam2 := _sd_segment(p, Vector2(0.12, -0.42), Vector2(0.18, -0.68), 0.05)
				return minf(body, minf(steam1, steam2))
		"backpack":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var pack := _sd_box(p - Vector2(0.0, 0.06), Vector2(0.34, 0.38)) - 0.06
				var flap := _sd_box(p - Vector2(0.0, -0.16), Vector2(0.30, 0.12)) - 0.03
				var strap := _sd_segment(p, Vector2(-0.18, -0.40), Vector2(0.18, -0.40), 0.05)
				return minf(pack, minf(flap, strap))
		"hand", _:
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var palm := _sd_box(p - Vector2(0.0, 0.10), Vector2(0.22, 0.24)) - 0.06
				var thumb := _sd_segment(p, Vector2(-0.20, 0.16), Vector2(-0.38, -0.06), 0.08)
				var f1 := _sd_segment(p, Vector2(-0.14, -0.08), Vector2(-0.14, -0.48), 0.065)
				var f2 := _sd_segment(p, Vector2(-0.04, -0.08), Vector2(-0.04, -0.56), 0.065)
				var f3 := _sd_segment(p, Vector2(0.06, -0.08), Vector2(0.06, -0.52), 0.065)
				var f4 := _sd_segment(p, Vector2(0.16, -0.08), Vector2(0.16, -0.42), 0.065)
				return minf(minf(palm, thumb), minf(minf(f1, f2), minf(f3, f4)))
