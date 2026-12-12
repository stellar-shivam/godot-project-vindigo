extends RefCounted
class_name CozyTheme
## Shared Cozy Woodland Indie UI theme, stylebox builders, sliders, and anti-aliased SDF icon cache.
## Keeps SurvivalHUD, SettingsMenu, DevConsole, FpsCounter, and HUD labels visually unified.

const FONT_REGULAR_PATH := "res://font/Exo-Regular.ttf"
const FONT_BOLD_PATH := "res://font/Exo-Bold.ttf"

# Warm Frosted Pine & Hearthwood Palette
const BG_PANEL := Color(0.115, 0.098, 0.082, 0.90)
const BG_SUBPANEL := Color(0.075, 0.063, 0.052, 0.78)
const BG_PILL := Color(0.115, 0.098, 0.082, 0.72)
const BG_BUTTON := Color(0.185, 0.155, 0.125, 0.92)
const BG_TRACK := Color(0.055, 0.045, 0.038, 0.56)

const BORDER_WARM := Color(0.78, 0.66, 0.48, 0.34)
const BORDER_STRONG := Color(0.86, 0.72, 0.49, 0.60)
const SHADOW_SOFT := Color(0.03, 0.02, 0.015, 0.34)

const TEXT_CREAM := Color(0.965, 0.935, 0.86, 0.96)
const TEXT_MUTED := Color(0.84, 0.78, 0.69, 0.86)
const TEXT_SHADOW := Color(0.03, 0.02, 0.015, 0.82)

const ACCENT_HONEY := Color(0.96, 0.78, 0.36, 1.0)
const ACCENT_PINE := Color(0.60, 0.85, 0.62, 1.0)
const ACCENT_WATER := Color(0.36, 0.80, 0.97, 1.0)
const ACCENT_HEART := Color(0.92, 0.32, 0.34, 1.0)
const ACCENT_FOOD := Color(0.96, 0.62, 0.28, 1.0)

static var _font_reg: Font = null
static var _font_bld: Font = null
static var _hud_icons: Dictionary = {}
static var _touch_icons: Dictionary = {}
static var _hud_atlas_tex: ImageTexture = null
static var _touch_atlas_tex: ImageTexture = null
static var _knob_tex: Texture2D = null

const MASTER_ATLAS_PATH := "res://texture/ui_master_atlas.png"
static var _master_atlas_tex: Texture2D = null

const ATLAS_REGIONS: Dictionary = {
	# Joystick
	"joystick_base": Rect2(0, 0, 256, 256),
	"joystick_tip": Rect2(256, 0, 128, 128),
	# Touch badges (128x128)
	"touch_hand": Rect2(384, 0, 128, 128),
	"touch_sprint": Rect2(512, 0, 128, 128),
	"touch_crouch": Rect2(640, 0, 128, 128),
	"touch_jump": Rect2(768, 0, 128, 128),
	"touch_gear": Rect2(896, 0, 128, 128),
	"touch_close": Rect2(0, 256, 128, 128),
	"touch_flashlight": Rect2(128, 256, 128, 128),
	# Panel & Frames
	"panel_9slice": Rect2(256, 256, 128, 128),
	"panel_9slice_warm": Rect2(256, 256, 128, 128),
	"panel_9slice_health": Rect2(768, 256, 128, 128),
	"hotbar_slot": Rect2(384, 256, 128, 128),
	"bar_track": Rect2(512, 256, 256, 64),
	"bar_fill": Rect2(512, 320, 256, 64),
	"bar_fill_white": Rect2(512, 320, 256, 64),
	# Pre-colored bar fills (256x32)
	"bar_fill_health": Rect2(0, 384, 256, 32),
	"bar_fill_food": Rect2(256, 384, 256, 32),
	"bar_fill_water": Rect2(512, 384, 256, 32),
	"bar_fill_stamina": Rect2(768, 384, 256, 32),
	# Slider & Knob
	"slider_knob": Rect2(896, 256, 64, 64),
	"white_pixel": Rect2(1016, 312, 8, 8),
	"aim_dot": Rect2(960, 256, 64, 64),
	# Pre-colored HUD Glyphs (64x64 at y=448)
	"hud_heart": Rect2(0, 448, 64, 64),
	"hud_apple": Rect2(64, 448, 64, 64),
	"hud_droplet": Rect2(128, 448, 64, 64),
	"hud_thermo": Rect2(192, 448, 64, 64),
	"hud_bolt": Rect2(256, 448, 64, 64),
	"hud_stick": Rect2(320, 448, 64, 64),
	"hud_pole": Rect2(384, 448, 64, 64),
	"hud_bucket": Rect2(448, 448, 64, 64),
	"hud_cooked_fruit": Rect2(512, 448, 64, 64),
	"hud_backpack": Rect2(576, 448, 64, 64),
	"hud_hand": Rect2(640, 448, 64, 64),
	"hud_flashlight": Rect2(704, 448, 64, 64),
}

static func get_master_atlas() -> Texture2D:
	if _master_atlas_tex == null:
		_master_atlas_tex = load(MASTER_ATLAS_PATH) as Texture2D
	return _master_atlas_tex

static func get_atlas_texture(region_key: String) -> AtlasTexture:
	if not ATLAS_REGIONS.has(region_key):
		return null
	var at := AtlasTexture.new()
	at.atlas = get_master_atlas()
	at.region = ATLAS_REGIONS[region_key]
	at.filter_clip = true
	return at

const HUD_ICON_KINDS: PackedStringArray = ["heart", "apple", "droplet", "thermo", "bolt", "stick"]
const TOUCH_ICON_KINDS: PackedStringArray = ["flashlight", "sprint", "crouch", "jump", "gear", "close"]


static func font_regular() -> Font:
	if _font_reg == null:
		_font_reg = load(FONT_REGULAR_PATH) as Font
	return _font_reg


static func font_bold() -> Font:
	if _font_bld == null:
		_font_bld = load(FONT_BOLD_PATH) as Font
	return _font_bld


static func make_flat(bg: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_detail = 4
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	return sb


static func make_atlas_pill(
	modulate: Color = Color.WHITE,
	pad_x: int = 10,
	pad_y: int = 5,
	region_key: String = "panel_9slice_warm"
) -> StyleBoxTexture:
	var sbt := StyleBoxTexture.new()
	sbt.texture = get_master_atlas()
	if ATLAS_REGIONS.has(region_key):
		sbt.region_rect = ATLAS_REGIONS[region_key]
	elif ATLAS_REGIONS.has("panel_9slice"):
		sbt.region_rect = ATLAS_REGIONS["panel_9slice"]
	sbt.set_texture_margin_all(14.0)
	sbt.content_margin_left = pad_x
	sbt.content_margin_right = pad_x
	sbt.content_margin_top = pad_y
	sbt.content_margin_bottom = pad_y
	sbt.modulate_color = modulate
	return sbt


static func make_pill(
	bg: Color = BG_PILL,
	border: Color = BORDER_WARM,
	radius: int = 12,
	pad_x: int = 10,
	pad_y: int = 5,
	with_shadow: bool = false
) -> StyleBoxFlat:
	var sb := make_flat(bg, radius)
	sb.border_color = border
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if with_shadow:
		sb.shadow_color = SHADOW_SOFT
		sb.shadow_size = 5
		sb.shadow_offset = Vector2(0.0, 2.0)
	return sb


static func make_panel(
	bg: Color = BG_PANEL,
	border: Color = BORDER_STRONG,
	radius: int = 16,
	pad_x: int = 16,
	pad_y: int = 14,
	with_shadow: bool = false
) -> StyleBoxFlat:
	var sb := make_pill(bg, border, radius, pad_x, pad_y, with_shadow)
	if with_shadow:
		sb.shadow_size = 8
		sb.shadow_offset = Vector2(0.0, 3.0)
	return sb


static func apply_font(ctrl: Control, bold: bool = false, sz: int = 13, col: Color = TEXT_CREAM, with_shadow: bool = false) -> void:
	var f := font_bold() if bold else font_regular()
	if f != null:
		ctrl.add_theme_font_override("font", f)
	ctrl.add_theme_font_size_override("font_size", sz)
	ctrl.add_theme_color_override("font_color", col)
	if with_shadow:
		ctrl.add_theme_color_override("font_shadow_color", TEXT_SHADOW)
		ctrl.add_theme_constant_override("shadow_offset_x", 1)
		ctrl.add_theme_constant_override("shadow_offset_y", 1)
		ctrl.add_theme_constant_override("shadow_outline_size", 0)


static func apply_button(
	btn: Button,
	bg: Color = BG_BUTTON,
	border: Color = BORDER_WARM,
	font_sz: int = 13,
	radius: int = 10,
	pad_x: int = 12,
	pad_y: int = 6,
	with_shadow: bool = false
) -> void:
	var f := font_bold()
	if f != null:
		btn.add_theme_font_override("font", f)
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", TEXT_CREAM)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.88))
	btn.add_theme_color_override("font_pressed_color", ACCENT_HONEY)
	var mod_normal: Color = Color.WHITE if bg == BG_BUTTON else bg
	var mod_hover: Color = Color(1.10, 1.10, 1.10, 1.0) if bg == BG_BUTTON else bg.lightened(0.12)
	var mod_pressed: Color = Color(0.82, 0.82, 0.82, 1.0) if bg == BG_BUTTON else bg.darkened(0.12)
	btn.add_theme_stylebox_override("normal", make_atlas_pill(mod_normal, pad_x, pad_y, "panel_9slice_warm"))
	btn.add_theme_stylebox_override("hover", make_atlas_pill(mod_hover, pad_x, pad_y, "panel_9slice_warm"))
	btn.add_theme_stylebox_override("pressed", make_atlas_pill(mod_pressed, pad_x, pad_y, "panel_9slice_warm"))
	bind_button_animation(btn)


static func bind_button_animation(btn: Button) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	if btn.has_meta("has_cozy_anim"):
		return
	btn.set_meta("has_cozy_anim", true)
	btn.resized.connect(func():
		btn.pivot_offset = btn.size * 0.5
	)
	btn.button_down.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := btn.create_tween()
		tw.tween_property(btn, "scale", Vector2(0.93, 0.93), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	)
	btn.button_up.connect(func():
		var tw := btn.create_tween()
		tw.tween_property(btn, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)


static func apply_slider(slider: HSlider) -> void:
	var track := make_flat(BG_TRACK, 5)
	track.border_color = BORDER_WARM
	track.border_width_left = 1
	track.border_width_right = 1
	track.border_width_top = 1
	track.border_width_bottom = 1
	track.content_margin_top = 5
	track.content_margin_bottom = 5

	var fill := make_flat(Color(0.92, 0.72, 0.36, 0.92), 5)
	fill.content_margin_top = 5
	fill.content_margin_bottom = 5

	var knob := get_slider_knob()
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	if knob != null:
		slider.add_theme_icon_override("grabber", knob)
		slider.add_theme_icon_override("grabber_highlight", knob)


static func apply_richtext_fonts(rtl: RichTextLabel, sz: int = 12) -> void:
	var fr := font_regular()
	var fb := font_bold()
	if fr != null:
		rtl.add_theme_font_override("normal_font", fr)
	if fb != null:
		rtl.add_theme_font_override("bold_font", fb)
	rtl.add_theme_font_size_override("normal_font_size", sz)
	rtl.add_theme_font_size_override("bold_font_size", sz)


static func apply_richtext_shadow(rtl: RichTextLabel) -> void:
	rtl.add_theme_color_override("font_shadow_color", TEXT_SHADOW)
	rtl.add_theme_constant_override("shadow_offset_x", 1)
	rtl.add_theme_constant_override("shadow_offset_y", 2)
	rtl.add_theme_constant_override("shadow_outline_size", 2)


static func get_slider_knob() -> Texture2D:
	if _knob_tex != null:
		return _knob_tex
	var sz := 20
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half := float(sz) * 0.5
	for py in sz:
		for px in sz:
			var d := Vector2(float(px) + 0.5 - half, float(py) + 0.5 - half).length() / (half - 1.5)
			if d <= 1.15:
				var body_a := clampf(1.0 - smoothstep(0.86, 1.04, d), 0.0, 1.0)
				var rim_k := clampf(1.0 - absf(d - 0.80) * 6.0, 0.0, 1.0)
				var c := Color(0.98, 0.92, 0.78).lerp(Color(0.55, 0.42, 0.24), rim_k * 0.45)
				img.set_pixel(px, py, Color(c.r, c.g, c.b, body_a))
	_knob_tex = ImageTexture.create_from_image(img)
	return _knob_tex


# ---------------------------------------------------------------------------
# Anti-Aliased SDF Icons (32x32 HUD glyphs + 128x128 frosted touch buttons)
# ---------------------------------------------------------------------------
static func _sd_segment(p: Vector2, a: Vector2, b: Vector2, r: float) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / maxf(ba.dot(ba), 0.0001), 0.0, 1.0)
	return (pa - ba * h).length() - r


static func _sd_box(p: Vector2, half_ext: Vector2) -> float:
	var d := Vector2(absf(p.x) - half_ext.x, absf(p.y) - half_ext.y)
	return Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0)


static func _bake_sdf_into_tile(img: Image, offset_x: int, sz: int, sdf_fn: Callable) -> void:
	var half := float(sz) * 0.5
	var aa := 2.4 / half
	for py in sz:
		var v := (float(py) + 0.5) / half - 1.0
		for px in sz:
			var u := (float(px) + 0.5) / half - 1.0
			var d: float = float(sdf_fn.call(u, v))
			var a := clampf(1.0 - smoothstep(-aa, aa, d), 0.0, 1.0)
			if a > 0.004:
				img.set_pixel(offset_x + px, py, Color(1.0, 1.0, 1.0, a))


static func _bake_sdf_white(sz: int, sdf_fn: Callable) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	_bake_sdf_into_tile(img, 0, sz, sdf_fn)
	return ImageTexture.create_from_image(img)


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
		"hand":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var palm := _sd_box(p - Vector2(0.0, 0.10), Vector2(0.22, 0.24)) - 0.06
				var thumb := _sd_segment(p, Vector2(-0.20, 0.16), Vector2(-0.38, -0.06), 0.08)
				var f1 := _sd_segment(p, Vector2(-0.14, -0.08), Vector2(-0.14, -0.48), 0.065)
				var f2 := _sd_segment(p, Vector2(-0.04, -0.08), Vector2(-0.04, -0.56), 0.065)
				var f3 := _sd_segment(p, Vector2(0.06, -0.08), Vector2(0.06, -0.52), 0.065)
				var f4 := _sd_segment(p, Vector2(0.16, -0.08), Vector2(0.16, -0.42), 0.065)
				return minf(minf(palm, thumb), minf(minf(f1, f2), minf(f3, f4)))
		_:
			return func(u: float, v: float) -> float: return Vector2(u, v).length() - 0.7


static func _ensure_hud_atlas() -> void:
	if _hud_atlas_tex != null:
		return
	var tile_sz := 32
	var img := Image.create(tile_sz * HUD_ICON_KINDS.size(), tile_sz, false, Image.FORMAT_RGBA8)
	for i in HUD_ICON_KINDS.size():
		_bake_sdf_into_tile(img, i * tile_sz, tile_sz, _get_hud_glyph_sdf(HUD_ICON_KINDS[i]))
	_hud_atlas_tex = ImageTexture.create_from_image(img)
	for i in HUD_ICON_KINDS.size():
		var at := AtlasTexture.new()
		at.atlas = _hud_atlas_tex
		at.region = Rect2(i * tile_sz, 0, tile_sz, tile_sz)
		at.filter_clip = true
		_hud_icons[HUD_ICON_KINDS[i]] = at


static func bake_hud_icon(kind: String) -> Texture2D:
	if _hud_icons.has(kind):
		return _hud_icons[kind] as Texture2D
	var atlas_key := "hud_" + kind
	if ATLAS_REGIONS.has(atlas_key):
		var at := get_atlas_texture(atlas_key)
		if at != null:
			_hud_icons[kind] = at
			return at
	_ensure_hud_atlas()
	if _hud_icons.has(kind):
		return _hud_icons[kind] as Texture2D
	var tex := _bake_sdf_white(32, _get_hud_glyph_sdf(kind))
	_hud_icons[kind] = tex
	return tex


static func _bake_touch_badge_into_tile(img: Image, offset_x: int, sz: int, kind: String) -> void:
	var half := float(sz) * 0.5
	var glyph_fn := _get_touch_glyph_sdf(kind)
	var is_small_ui := (kind == "close")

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
			var bg_c := Color(0.16, 0.135, 0.11, 0.66).lerp(Color(0.28, 0.24, 0.19, 0.74), sheen)
			if is_small_ui:
				bg_c = Color(0.26, 0.13, 0.11, 0.86)
			var rim_c := Color(0.95, 0.88, 0.74, 0.62)

			var g_dist: float = float(glyph_fn.call(u * 1.18, v * 1.18))
			var glyph_mask := clampf(1.0 - smoothstep(-0.028, 0.028, g_dist), 0.0, 1.0)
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
				img.set_pixel(offset_x + px, py, out_c)


static func _ensure_touch_atlas() -> void:
	if _touch_atlas_tex != null:
		return
	var tile_sz := 128
	var img := Image.create(tile_sz * TOUCH_ICON_KINDS.size(), tile_sz, false, Image.FORMAT_RGBA8)
	for i in TOUCH_ICON_KINDS.size():
		_bake_touch_badge_into_tile(img, i * tile_sz, tile_sz, TOUCH_ICON_KINDS[i])
	_touch_atlas_tex = ImageTexture.create_from_image(img)
	for i in TOUCH_ICON_KINDS.size():
		var at := AtlasTexture.new()
		at.atlas = _touch_atlas_tex
		at.region = Rect2(i * tile_sz, 0, tile_sz, tile_sz)
		at.filter_clip = true
		_touch_icons[TOUCH_ICON_KINDS[i]] = at


static func bake_touch_icon(kind: String) -> Texture2D:
	if _touch_icons.has(kind):
		return _touch_icons[kind] as Texture2D
	var atlas_key := "touch_" + kind
	if ATLAS_REGIONS.has(atlas_key):
		var at := get_atlas_texture(atlas_key)
		if at != null:
			_touch_icons[kind] = at
			return at
	_ensure_touch_atlas()
	if _touch_icons.has(kind):
		return _touch_icons[kind] as Texture2D
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	_bake_touch_badge_into_tile(img, 0, sz, kind)
	var tex := ImageTexture.create_from_image(img)
	_touch_icons[kind] = tex
	return tex


static func _get_touch_glyph_sdf(kind: String) -> Callable:
	match kind:
		"flashlight":
			return func(u: float, v: float) -> float:
				# 45-deg rotated torch: handle at bottom-left, lens bezel + 3 rays at top-right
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
				# Twin crisp forward stride chevrons >>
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
				# Stacked downward chevron over low baseline (clear "tuck/duck low" symbol)
				var p := Vector2(u, v)
				var top_ch := minf(
					_sd_segment(p, Vector2(-0.28, -0.34), Vector2(0.0, -0.10), 0.062),
					_sd_segment(p, Vector2(0.28, -0.34), Vector2(0.0, -0.10), 0.062)
				)
				var bot_ch := minf(
					_sd_segment(p, Vector2(-0.28, -0.06), Vector2(0.0, 0.18), 0.062),
					_sd_segment(p, Vector2(0.28, -0.06), Vector2(0.0, 0.18), 0.062)
				)
				var floor_bar := _sd_segment(p, Vector2(-0.34, 0.36), Vector2(0.34, 0.36), 0.055)
				return minf(minf(top_ch, bot_ch), floor_bar)
		"jump":
			return func(u: float, v: float) -> float:
				# Bold upward leap arrow over gentle ground arc
				var p := Vector2(u, v)
				var shaft := _sd_segment(p, Vector2(0.0, 0.22), Vector2(0.0, -0.34), 0.065)
				var head := minf(
					_sd_segment(p, Vector2(-0.27, -0.10), Vector2(0.0, -0.38), 0.065),
					_sd_segment(p, Vector2(0.27, -0.10), Vector2(0.0, -0.38), 0.065)
				)
				var ground := _sd_segment(p, Vector2(-0.32, 0.38), Vector2(0.32, 0.38), 0.052)
				return minf(minf(shaft, head), ground)
		"gear":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var rad := p.length()
				var ang := atan2(p.y, p.x)
				var teeth := cos(ang * 8.0) * 0.08
				var outer := rad - (0.42 + teeth)
				var hole := 0.19 - rad
				return maxf(outer, hole)
		"close":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var a := _sd_segment(p, Vector2(-0.30, -0.30), Vector2(0.30, 0.30), 0.075)
				var b := _sd_segment(p, Vector2(-0.30, 0.30), Vector2(0.30, -0.30), 0.075)
				return minf(a, b)
		"hand":
			return func(u: float, v: float) -> float:
				var p := Vector2(u, v)
				var palm := _sd_box(p - Vector2(0.0, 0.10), Vector2(0.20, 0.22)) - 0.05
				var thumb := _sd_segment(p, Vector2(-0.18, 0.14), Vector2(-0.34, -0.04), 0.075)
				var f1 := _sd_segment(p, Vector2(-0.12, -0.08), Vector2(-0.12, -0.42), 0.06)
				var f2 := _sd_segment(p, Vector2(-0.03, -0.08), Vector2(-0.03, -0.48), 0.06)
				var f3 := _sd_segment(p, Vector2(0.06, -0.08), Vector2(0.06, -0.45), 0.06)
				var f4 := _sd_segment(p, Vector2(0.15, -0.08), Vector2(0.15, -0.36), 0.06)
				return minf(minf(palm, thumb), minf(minf(f1, f2), minf(f3, f4)))
		_:
			return func(u: float, v: float) -> float: return Vector2(u, v).length() - 0.35
