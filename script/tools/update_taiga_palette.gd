@tool
extends SceneTree
## Updates res://texture/models_color-pallete-real.png (256x128) to a Snowy Taiga
## master color palette while preserving all existing UV layout contracts for the
## cottage, tree trunks, player outfits, sticks, buckets, fish, and berries.

const PALETTE_PATH := "res://texture/models_color-pallete-real.png"
const BACKUP_PATH := ".antig_cache/models_color-pallete-real.orig.png"


func _init() -> void:
	var abs_pal := ProjectSettings.globalize_path(PALETTE_PATH)
	var abs_bak := ProjectSettings.globalize_path("res://" + BACKUP_PATH)
	if not FileAccess.file_exists(abs_bak):
		var orig := Image.new()
		if orig.load(abs_pal) != OK:
			push_error("Failed to load %s" % abs_pal)
			quit(1)
			return
		orig.save_png(abs_bak)
		print("[TaigaPalette] Backed up original palette to %s" % BACKUP_PATH)

	var img := Image.new()
	if img.load(abs_bak) != OK:
		push_error("Failed to load backup %s" % abs_bak)
		quit(1)
		return
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)

	# 1. Transform main foliage/ground strips (y=32..95) while keeping exact UV slots:
	# - bx=0..3: Conifer pine greens & frosted sage (replaces warm summer yellow-olive)
	# - bx=4: Dedicated Master Taiga Snow Base (#dce6f2, unused by legacy meshes)
	var main_strip_colors := {
		0: Color8(26, 45, 38, 255),     # Deep cold spruce shadow (#1a2d26)
		1: Color8(44, 69, 60, 255),     # Mid frosted boreal pine (#2c453c)
		2: Color8(84, 112, 104, 255),   # Dusty frosted sage needle (#547068)
		3: Color8(143, 166, 162, 255),  # Pale lichen/frost stem (#8fa6a2)
		4: Color8(220, 230, 242, 255),  # Master Taiga Snow Base (#dce6f2) -> u=0.2813
		8: Color8(67, 73, 82, 255),     # Cold dark granite stone (#434952)
		9: Color8(132, 141, 153, 255),  # Frosted granite mid (#848d99)
		10: Color8(204, 213, 224, 255), # Ice-dusted pale stone (#ccd5e0)
		15: Color8(230, 237, 246, 255), # Frost white accent (#e6edf6)
	}
	for bx in main_strip_colors:
		var col: Color = main_strip_colors[bx]
		var x0: int = bx * 16
		for py in range(32, 96):
			for px in range(x0, x0 + 16):
				img.set_pixel(px, py, col)

	# 2. Cool down top-left foliage/pine textured tiles (bx=0..1, y=0..31) & top-right chalk (bx=14..15)
	for py in range(0, 32):
		for px in range(0, 32):
			var p := img.get_pixel(px, py)
			var cool := Color(p.r * 0.68, p.g * 0.88, minf(p.b * 1.15 + 0.03, 1.0), 1.0)
			img.set_pixel(px, py, cool)
		for px in range(224, 256):
			var p2 := img.get_pixel(px, py)
			var g := clampf(p2.r * 0.25 + p2.g * 0.45 + p2.b * 0.30, 0.0, 1.0)
			img.set_pixel(px, py, Color(clampf(g * 0.96 + 0.14, 0.0, 1.0), clampf(g * 1.00 + 0.16, 0.0, 1.0), clampf(g * 1.05 + 0.19, 0.0, 1.0), 1.0))

	# 3. Populate dedicated Taiga Snow & Trail swatches in empty bottom slot (row 1, cols 7..13 -> x=56..111, y=104..111)
	var snow_swatches := [
		Color8(232, 240, 248, 255), # col 7: Sunlit powder snow
		Color8(196, 214, 234, 255), # col 8: Soft drift blue shadow
		Color8(147, 172, 201, 255), # col 9: Deep glacier shadow
		Color8(169, 190, 212, 255), # col 10: Compacted ice trail
		Color8(75, 83, 94, 255),    # col 11: Frozen mud/slush core
		Color8(38, 63, 53, 255),    # col 12: Winter pine needle accent
		Color8(190, 166, 128, 255), # col 13: Dry winter sedge grass tip
	]
	for idx in snow_swatches.size():
		var col_i: int = 7 + idx
		var sx: int = col_i * 8
		var sy: int = 96 + 8
		var sc: Color = snow_swatches[idx]
		for py in range(sy, sy + 8):
			for px in range(sx, sx + 8):
				img.set_pixel(px, py, sc)

	var err := img.save_png(abs_pal)
	if err != OK:
		push_error("Failed to save %s (err=%d)" % [abs_pal, err])
		quit(1)
		return
	print("[TaigaPalette] Updated master color palette at %s (snow swatch at bx=4 u=0.2813 -> #dce6f2)" % PALETTE_PATH)
	quit(0)
