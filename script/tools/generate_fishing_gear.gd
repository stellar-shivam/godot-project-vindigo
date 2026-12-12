@tool
extends SceneTree

# Generates authentic low-poly fishing gear matching models_color-pallete-real.png:
# 1. res://models/game_ready/fishing_rod.tres (Tapered bamboo rod + cork grip + reel + guides)
# 2. res://models/game_ready/fish_trout.tres (Sleek river trout, silver-blue & ivory)
# 3. res://models/game_ready/fish_perch.tres (Plump golden lake perch)
# 4. res://models/game_ready/fish_cooked.tres (Crispy roasted fish on a skewer)

const UV_CORK_GRIP   := Vector2(108.0 / 256.0, 16.0 / 128.0) # Warm cork / leather
const UV_ROD_BLANK   := Vector2(148.0 / 256.0, 16.0 / 128.0) # Honey bamboo / hewn wood
const UV_IRON_METAL  := Vector2(60.0 / 256.0, 100.0 / 128.0) # Reel casing / guides
const UV_WHITE_LINE  := Vector2(232.0 / 256.0, 16.0 / 128.0) # Line / eyelet ceramic
const UV_FISH_SILVER := Vector2(212.0 / 256.0, 16.0 / 128.0) # Sky-blue / silver trout back
const UV_FISH_GOLD   := Vector2(124.0 / 256.0, 16.0 / 128.0) # Warm golden perch
const UV_FISH_BELLY  := Vector2(232.0 / 256.0, 16.0 / 128.0) # Ivory belly
const UV_FISH_FIN    := Vector2(100.0 / 256.0, 36.0 / 128.0) # Fin webbing
const UV_ROASTED     := Vector2(148.0 / 256.0, 16.0 / 128.0) # Crispy roasted meat
const UV_CHARRED     := Vector2(192.5 / 256.0, 0.5 / 128.0)  # Charred grill marks

func _init() -> void:
	print("--- Generating Fishing Gear Assets ---")
	_generate_fishing_rod()
	_generate_fish_trout()
	_generate_fish_perch()
	_generate_fish_cooked()
	print("--- Fishing Gear Generation Complete ---")
	quit(0)


func _generate_fishing_rod() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 5

	# Tapered shaft rings
	var rings: Array[Dictionary] = [
		{"y": -0.32, "r": 0.019, "uv": UV_CORK_GRIP},
		{"y":  0.12, "r": 0.019, "uv": UV_CORK_GRIP}, # Grip top
		{"y":  0.15, "r": 0.016, "uv": UV_IRON_METAL},# Reel seat collar
		{"y":  0.60, "r": 0.013, "uv": UV_ROD_BLANK},
		{"y":  1.10, "r": 0.009, "uv": UV_ROD_BLANK},
		{"y":  1.65, "r": 0.005, "uv": UV_ROD_BLANK}, # Tip
		{"y":  1.68, "r": 0.006, "uv": UV_IRON_METAL},# Tip guide ferrule
	]

	# Bottom butt cap
	var bot_y: float = rings[0]["y"]
	var bot_r: float = rings[0]["r"]
	for i in segs:
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var p0 := Vector3(cos(a0) * bot_r, bot_y, sin(a0) * bot_r)
		var p1 := Vector3(cos(a1) * bot_r, bot_y, sin(a1) * bot_r)
		st.set_normal(Vector3.DOWN); st.set_uv(UV_CORK_GRIP)
		st.add_vertex(Vector3(0.0, bot_y, 0.0)); st.add_vertex(p0); st.add_vertex(p1)

	# Shaft cylinder segments
	for ri in range(rings.size() - 1):
		var y0: float = rings[ri]["y"]
		var y1: float = rings[ri + 1]["y"]
		var r0: float = rings[ri]["r"]
		var r1: float = rings[ri + 1]["r"]
		var uv: Vector2 = rings[ri]["uv"]
		for i in segs:
			var a0 := float(i) * TAU / float(segs)
			var a1 := float(i + 1) * TAU / float(segs)
			var v00 := Vector3(cos(a0) * r0, y0, sin(a0) * r0)
			var v10 := Vector3(cos(a1) * r0, y0, sin(a1) * r0)
			var v01 := Vector3(cos(a0) * r1, y1, sin(a0) * r1)
			var v11 := Vector3(cos(a1) * r1, y1, sin(a1) * r1)
			var nm := Vector3(cos((a0 + a1) * 0.5), 0.0, sin((a0 + a1) * 0.5)).normalized()
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v00)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v10)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v11)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v00)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v11)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v01)

	# Spinning Reel (Cylinder spool attached at y = -0.05, +Z side)
	var reel_center := Vector3(0.0, -0.05, 0.045)
	var reel_r := 0.038
	var reel_w := 0.042
	_add_box(st, reel_center, Vector3(0.016, 0.07, 0.035), UV_IRON_METAL) # Stem mount
	_add_box(st, reel_center + Vector3(0.0, -0.02, 0.022), Vector3(reel_w, reel_r * 2.0, reel_r * 2.0), UV_IRON_METAL) # Spool
	_add_box(st, reel_center + Vector3(reel_w * 0.5 + 0.01, -0.02, 0.035), Vector3(0.018, 0.04, 0.012), UV_CORK_GRIP) # Handle crank

	# 3 Line Eyelet Guides (+Z forward)
	for gy in [0.45, 0.95, 1.45]:
		_add_box(st, Vector3(0.0, gy, 0.018), Vector3(0.008, 0.022, 0.014), UV_IRON_METAL)
		_add_box(st, Vector3(0.0, gy + 0.005, 0.022), Vector3(0.004, 0.012, 0.004), UV_WHITE_LINE)

	st.index()
	var mesh := st.commit()
	var err := ResourceSaver.save(mesh, "res://models/game_ready/fishing_rod.tres")
	print("Saved fishing_rod.tres -> ", err)


func _generate_fish_trout() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Streamlined trout body centered at origin (length ~0.46m along Z axis)
	# Cross sections: Nose(0.23), Head(0.15), Mid(0.0), Belly(-0.12), TailPeduncle(-0.20), TailFin(-0.25)
	var sections: Array[Dictionary] = [
		{"z":  0.22, "w": 0.008, "h_top": 0.012, "h_bot": -0.010, "uv": UV_FISH_SILVER},
		{"z":  0.14, "w": 0.042, "h_top": 0.045, "h_bot": -0.038, "uv": UV_FISH_SILVER},
		{"z":  0.02, "w": 0.055, "h_top": 0.065, "h_bot": -0.055, "uv": UV_FISH_SILVER},
		{"z": -0.10, "w": 0.046, "h_top": 0.052, "h_bot": -0.042, "uv": UV_FISH_SILVER},
		{"z": -0.18, "w": 0.018, "h_top": 0.024, "h_bot": -0.020, "uv": UV_FISH_SILVER},
		{"z": -0.22, "w": 0.008, "h_top": 0.012, "h_bot": -0.010, "uv": UV_FISH_SILVER},
	]

	for i in range(sections.size() - 1):
		var s0: Dictionary = sections[i]
		var s1: Dictionary = sections[i + 1]
		var z0: float = s0["z"]; var z1: float = s1["z"]
		var w0: float = s0["w"]; var w1: float = s1["w"]
		var ht0: float = s0["h_top"]; var ht1: float = s1["h_top"]
		var hb0: float = s0["h_bot"]; var hb1: float = s1["h_bot"]

		# 4-quad lateral hull: Top, Left, Right, Belly
		var top0 := Vector3(0.0, ht0, z0); var top1 := Vector3(0.0, ht1, z1)
		var bot0 := Vector3(0.0, hb0, z0); var bot1 := Vector3(0.0, hb1, z1)
		var l0 := Vector3(-w0, (ht0 + hb0) * 0.5, z0); var l1 := Vector3(-w1, (ht1 + hb1) * 0.5, z1)
		var r0 := Vector3( w0, (ht0 + hb0) * 0.5, z0); var r1 := Vector3( w1, (ht1 + hb1) * 0.5, z1)

		# Top-Left quad (Back)
		_add_quad(st, top0, l0, l1, top1, Vector3(-0.7, 0.7, 0.0).normalized(), UV_FISH_SILVER)
		# Top-Right quad (Back)
		_add_quad(st, top0, top1, r1, r0, Vector3(0.7, 0.7, 0.0).normalized(), UV_FISH_SILVER)
		# Bottom-Left quad (Belly)
		_add_quad(st, l0, bot0, bot1, l1, Vector3(-0.7, -0.7, 0.0).normalized(), UV_FISH_BELLY)
		# Bottom-Right quad (Belly)
		_add_quad(st, bot0, r0, r1, bot1, Vector3(0.7, -0.7, 0.0).normalized(), UV_FISH_BELLY)

	# Tail fin (Forked caudal fin)
	var tf0 := Vector3(0.0, 0.07, -0.28)
	var tf_mid := Vector3(0.0, 0.00, -0.25)
	var tf1 := Vector3(0.0, -0.06, -0.28)
	var ped := Vector3(0.0, 0.00, -0.22)
	_add_tri(st, ped, tf0, tf_mid, Vector3.LEFT, UV_FISH_FIN)
	_add_tri(st, ped, tf_mid, tf0, Vector3.RIGHT, UV_FISH_FIN)
	_add_tri(st, ped, tf_mid, tf1, Vector3.LEFT, UV_FISH_FIN)
	_add_tri(st, ped, tf1, tf_mid, Vector3.RIGHT, UV_FISH_FIN)

	# Dorsal fin on back
	var df_base0 := Vector3(0.0, 0.065, 0.04)
	var df_tip := Vector3(0.0, 0.105, -0.01)
	var df_base1 := Vector3(0.0, 0.052, -0.06)
	_add_tri(st, df_base0, df_tip, df_base1, Vector3.LEFT, UV_FISH_FIN)
	_add_tri(st, df_base0, df_base1, df_tip, Vector3.RIGHT, UV_FISH_FIN)

	# Obsidian eye beads
	_add_box(st, Vector3(-0.038, 0.018, 0.14), Vector3(0.008, 0.010, 0.010), UV_IRON_METAL)
	_add_box(st, Vector3( 0.038, 0.018, 0.14), Vector3(0.008, 0.010, 0.010), UV_IRON_METAL)

	st.index()
	var mesh := st.commit()
	var err := ResourceSaver.save(mesh, "res://models/game_ready/fish_trout.tres")
	print("Saved fish_trout.tres -> ", err)


func _generate_fish_perch() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Golden lake perch: deeper arched back, rounder belly, spiny dorsal fan
	var sections: Array[Dictionary] = [
		{"z":  0.19, "w": 0.008, "h_top": 0.012, "h_bot": -0.010},
		{"z":  0.12, "w": 0.046, "h_top": 0.058, "h_bot": -0.045},
		{"z":  0.00, "w": 0.062, "h_top": 0.082, "h_bot": -0.068}, # High arch
		{"z": -0.11, "w": 0.048, "h_top": 0.056, "h_bot": -0.046},
		{"z": -0.17, "w": 0.019, "h_top": 0.026, "h_bot": -0.020},
		{"z": -0.21, "w": 0.008, "h_top": 0.012, "h_bot": -0.010},
	]

	for i in range(sections.size() - 1):
		var s0: Dictionary = sections[i]; var s1: Dictionary = sections[i + 1]
		var z0: float = s0["z"]; var z1: float = s1["z"]
		var w0: float = s0["w"]; var w1: float = s1["w"]
		var ht0: float = s0["h_top"]; var ht1: float = s1["h_top"]
		var hb0: float = s0["h_bot"]; var hb1: float = s1["h_bot"]

		var top0 := Vector3(0.0, ht0, z0); var top1 := Vector3(0.0, ht1, z1)
		var bot0 := Vector3(0.0, hb0, z0); var bot1 := Vector3(0.0, hb1, z1)
		var l0 := Vector3(-w0, (ht0 + hb0) * 0.5, z0); var l1 := Vector3(-w1, (ht1 + hb1) * 0.5, z1)
		var r0 := Vector3( w0, (ht0 + hb0) * 0.5, z0); var r1 := Vector3( w1, (ht1 + hb1) * 0.5, z1)

		_add_quad(st, top0, l0, l1, top1, Vector3(-0.7, 0.7, 0.0).normalized(), UV_FISH_GOLD)
		_add_quad(st, top0, top1, r1, r0, Vector3(0.7, 0.7, 0.0).normalized(), UV_FISH_GOLD)
		_add_quad(st, l0, bot0, bot1, l1, Vector3(-0.7, -0.7, 0.0).normalized(), UV_FISH_BELLY)
		_add_quad(st, bot0, r0, r1, bot1, Vector3(0.7, -0.7, 0.0).normalized(), UV_FISH_BELLY)

	# Spiny fan dorsal fin
	var df_b0 := Vector3(0.0, 0.082, 0.02)
	var df_sp1 := Vector3(0.0, 0.135, -0.01)
	var df_sp2 := Vector3(0.0, 0.125, -0.05)
	var df_b1 := Vector3(0.0, 0.056, -0.09)
	_add_tri(st, df_b0, df_sp1, df_b1, Vector3.LEFT, UV_FISH_FIN)
	_add_tri(st, df_b0, df_b1, df_sp1, Vector3.RIGHT, UV_FISH_FIN)
	_add_tri(st, df_sp1, df_sp2, df_b1, Vector3.LEFT, UV_FISH_FIN)
	_add_tri(st, df_sp1, df_b1, df_sp2, Vector3.RIGHT, UV_FISH_FIN)

	# Rounded fan caudal tail
	var ped := Vector3(0.0, 0.0, -0.21)
	var tf0 := Vector3(0.0, 0.065, -0.27)
	var tf1 := Vector3(0.0, -0.055, -0.27)
	_add_tri(st, ped, tf0, tf1, Vector3.LEFT, UV_FISH_FIN)
	_add_tri(st, ped, tf1, tf0, Vector3.RIGHT, UV_FISH_FIN)

	# Eyes
	_add_box(st, Vector3(-0.040, 0.022, 0.12), Vector3(0.009, 0.011, 0.011), UV_IRON_METAL)
	_add_box(st, Vector3( 0.040, 0.022, 0.12), Vector3(0.009, 0.011, 0.011), UV_IRON_METAL)

	st.index()
	var mesh := st.commit()
	var err := ResourceSaver.save(mesh, "res://models/game_ready/fish_perch.tres")
	print("Saved fish_perch.tres -> ", err)


func _generate_fish_cooked() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Roasted fish on skewer:
	# 1. Wooden bamboo skewer running through fish (y = 0, along Z from 0.30 to -0.35)
	_add_box(st, Vector3(0.0, 0.0, -0.02), Vector3(0.014, 0.014, 0.65), UV_ROD_BLANK)

	# 2. Toasted golden fish body
	var sections: Array[Dictionary] = [
		{"z":  0.18, "w": 0.010, "h_top": 0.015, "h_bot": -0.012},
		{"z":  0.11, "w": 0.042, "h_top": 0.050, "h_bot": -0.042},
		{"z":  0.00, "w": 0.052, "h_top": 0.066, "h_bot": -0.056},
		{"z": -0.10, "w": 0.042, "h_top": 0.048, "h_bot": -0.040},
		{"z": -0.18, "w": 0.012, "h_top": 0.018, "h_bot": -0.015},
	]

	for i in range(sections.size() - 1):
		var s0: Dictionary = sections[i]; var s1: Dictionary = sections[i + 1]
		var z0: float = s0["z"]; var z1: float = s1["z"]
		var w0: float = s0["w"]; var w1: float = s1["w"]
		var ht0: float = s0["h_top"]; var ht1: float = s1["h_top"]
		var hb0: float = s0["h_bot"]; var hb1: float = s1["h_bot"]

		var top0 := Vector3(0.0, ht0, z0); var top1 := Vector3(0.0, ht1, z1)
		var bot0 := Vector3(0.0, hb0, z0); var bot1 := Vector3(0.0, hb1, z1)
		var l0 := Vector3(-w0, 0.0, z0); var l1 := Vector3(-w1, 0.0, z1)
		var r0 := Vector3( w0, 0.0, z0); var r1 := Vector3( w1, 0.0, z1)

		_add_quad(st, top0, l0, l1, top1, Vector3(-0.7, 0.7, 0.0).normalized(), UV_ROASTED)
		_add_quad(st, top0, top1, r1, r0, Vector3(0.7, 0.7, 0.0).normalized(), UV_ROASTED)
		_add_quad(st, l0, bot0, bot1, l1, Vector3(-0.7, -0.7, 0.0).normalized(), UV_ROASTED)
		_add_quad(st, bot0, r0, r1, bot1, Vector3(0.7, -0.7, 0.0).normalized(), UV_ROASTED)

	# 3. Charred grill mark strips across top flank
	for gz in [0.06, 0.0, -0.06]:
		_add_box(st, Vector3(0.0, 0.065, gz), Vector3(0.075, 0.008, 0.014), UV_CHARRED)

	st.index()
	var mesh := st.commit()
	var err := ResourceSaver.save(mesh, "res://models/game_ready/fish_cooked.tres")
	print("Saved fish_cooked.tres -> ", err)


# --- Geometry Helpers ---
func _add_box(st: SurfaceTool, center: Vector3, sz: Vector3, uv: Vector2) -> void:
	var h := sz * 0.5
	var p000 := center + Vector3(-h.x, -h.y, -h.z)
	var p001 := center + Vector3(-h.x, -h.y,  h.z)
	var p010 := center + Vector3(-h.x,  h.y, -h.z)
	var p011 := center + Vector3(-h.x,  h.y,  h.z)
	var p100 := center + Vector3( h.x, -h.y, -h.z)
	var p101 := center + Vector3( h.x, -h.y,  h.z)
	var p110 := center + Vector3( h.x,  h.y, -h.z)
	var p111 := center + Vector3( h.x,  h.y,  h.z)

	_add_quad(st, p011, p111, p110, p010, Vector3.UP, uv)       # Top
	_add_quad(st, p000, p100, p101, p001, Vector3.DOWN, uv)     # Bottom
	_add_quad(st, p001, p101, p111, p011, Vector3.FORWARD, uv)  # Front
	_add_quad(st, p100, p000, p010, p110, Vector3.BACK, uv)     # Back
	_add_quad(st, p000, p001, p011, p010, Vector3.LEFT, uv)     # Left
	_add_quad(st, p101, p100, p110, p111, Vector3.RIGHT, uv)    # Right

func _add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, norm: Vector3, uv: Vector2) -> void:
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v0)
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v1)
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v2)
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v0)
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v2)
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v3)

func _add_tri(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, norm: Vector3, uv: Vector2) -> void:
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v0)
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v1)
	st.set_normal(norm); st.set_uv(uv); st.add_vertex(v2)
