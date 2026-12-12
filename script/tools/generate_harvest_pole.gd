@tool
extends SceneTree

# Generates authentic low-poly Harvest Pole mesh (res://models/game_ready/harvest_pole.tres)
# Long 2.2m wooden shaft with grip wrap and curved hook at the top tip.

const UV_WOOD_STAVE := Vector2(100.0 / 256.0, 36.0 / 128.0) # Warm oak
const UV_WOOD_DARK  := Vector2(84.0 / 256.0, 100.0 / 128.0) # Grip wrap
const UV_IRON_HOOP  := Vector2(148.0 / 256.0, 36.0 / 128.0) # Iron hook tip
const UV_WOOD_RIM   := Vector2(116.0 / 256.0, 36.0 / 128.0) # Collar ferrule

func _init() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Radial resolution
	var segs := 6

	# Height range: y = -0.55 (butt) to y = 1.55 (neck), total 2.1m
	# Grip is centered near y = 0.0
	var rings: Array[Dictionary] = [
		{"y": -0.55, "r": 0.020, "uv": UV_WOOD_STAVE},
		{"y": -0.15, "r": 0.021, "uv": UV_WOOD_STAVE},
		{"y": -0.10, "r": 0.023, "uv": UV_WOOD_DARK},  # Grip start
		{"y":  0.15, "r": 0.023, "uv": UV_WOOD_DARK},  # Grip end
		{"y":  0.18, "r": 0.021, "uv": UV_WOOD_RIM},   # Collar
		{"y":  0.80, "r": 0.018, "uv": UV_WOOD_STAVE},
		{"y":  1.40, "r": 0.015, "uv": UV_WOOD_STAVE},
		{"y":  1.52, "r": 0.014, "uv": UV_WOOD_RIM},   # Top collar ferrule
	]

	# 1. Bottom end cap
	var bot_y: float = rings[0]["y"]
	var bot_r: float = rings[0]["r"]
	for i in segs:
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var p0 := Vector3(cos(a0) * bot_r, bot_y, sin(a0) * bot_r)
		var p1 := Vector3(cos(a1) * bot_r, bot_y, sin(a1) * bot_r)
		var c := Vector3(0.0, bot_y, 0.0)
		st.set_normal(Vector3.DOWN)
		st.set_uv(UV_WOOD_STAVE)
		st.add_vertex(c)
		st.set_uv(UV_WOOD_STAVE)
		st.add_vertex(p0)
		st.set_uv(UV_WOOD_STAVE)
		st.add_vertex(p1)

	# 2. Shaft segments
	for ri in range(rings.size() - 1):
		var r0_dict := rings[ri]
		var r1_dict := rings[ri + 1]
		var y0: float = r0_dict["y"]
		var y1: float = r1_dict["y"]
		var rad0: float = r0_dict["r"]
		var rad1: float = r1_dict["r"]
		var uv: Vector2 = r0_dict["uv"]

		for i in segs:
			var a0 := float(i) * TAU / float(segs)
			var a1 := float(i + 1) * TAU / float(segs)
			var c0 := cos(a0)
			var s0 := sin(a0)
			var c1 := cos(a1)
			var s1 := sin(a1)

			var v00 := Vector3(c0 * rad0, y0, s0 * rad0)
			var v10 := Vector3(c1 * rad0, y0, s1 * rad0)
			var v01 := Vector3(c0 * rad1, y1, s0 * rad1)
			var v11 := Vector3(c1 * rad1, y1, s1 * rad1)

			var n0 := Vector3(c0, 0.0, s0).normalized()
			var n1 := Vector3(c1, 0.0, s1).normalized()
			var nm := ((n0 + n1) * 0.5).normalized()

			# Quad: v00, v10, v11, v00, v11, v01
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v00)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v10)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v11)

			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v00)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v11)
			st.set_normal(nm); st.set_uv(uv); st.add_vertex(v01)

	# 3. Hook at top (curves forward in +Z / +Y, arches over and points backward/downward)
	# Center of hook curve at neck
	var hook_neck_y: float = rings[rings.size() - 1]["y"]
	var hook_pts: Array[Vector3] = []
	var hook_rads: Array[float] = []

	var hook_steps := 8
	var hook_radius := 0.095 # ~9.5cm arch radius
	var center_y := hook_neck_y + 0.06
	var center_z := hook_radius

	# Angle sweeps from -PI/2 (bottom) up to PI/2 (apex) to 3*PI/4 (hook tip pointing down/back)
	for hi in range(hook_steps + 1):
		var t := float(hi) / float(hook_steps)
		var theta := lerpf(-PI * 0.5, PI * 0.72, t)
		var hz := center_z - cos(theta) * hook_radius
		var hy := center_y + sin(theta) * hook_radius
		# Tapers toward hook tip
		var hr := lerpf(0.013, 0.007, t)
		hook_pts.append(Vector3(0.0, hy, hz))
		hook_rads.append(hr)

	# Build swept tube along hook_pts
	for hi in range(hook_steps):
		var p0: Vector3 = hook_pts[hi]
		var p1: Vector3 = hook_pts[hi + 1]
		var hr0: float = hook_rads[hi]
		var hr1: float = hook_rads[hi + 1]

		var fwd := (p1 - p0).normalized()
		var up_ref := Vector3.RIGHT
		var side := fwd.cross(up_ref).normalized()
		var up := side.cross(fwd).normalized()

		var hook_uv := UV_IRON_HOOP if hi >= 2 else UV_WOOD_RIM

		for i in segs:
			var a0 := float(i) * TAU / float(segs)
			var a1 := float(i + 1) * TAU / float(segs)

			var off00 := (side * cos(a0) + up * sin(a0)) * hr0
			var off10 := (side * cos(a1) + up * sin(a1)) * hr0
			var off01 := (side * cos(a0) + up * sin(a0)) * hr1
			var off11 := (side * cos(a1) + up * sin(a1)) * hr1

			var v00 := p0 + off00
			var v10 := p0 + off10
			var v01 := p1 + off01
			var v11 := p1 + off11

			var n := ((off00 + off10 + off01 + off11) * 0.25).normalized()

			st.set_normal(n); st.set_uv(hook_uv); st.add_vertex(v00)
			st.set_normal(n); st.set_uv(hook_uv); st.add_vertex(v10)
			st.set_normal(n); st.set_uv(hook_uv); st.add_vertex(v11)

			st.set_normal(n); st.set_uv(hook_uv); st.add_vertex(v00)
			st.set_normal(n); st.set_uv(hook_uv); st.add_vertex(v11)
			st.set_normal(n); st.set_uv(hook_uv); st.add_vertex(v01)

	# Hook tip cap (conical tip)
	var tip_center: Vector3 = hook_pts[hook_pts.size() - 1]
	var tip_dir := (tip_center - hook_pts[hook_pts.size() - 2]).normalized()
	var tip_point := tip_center + tip_dir * 0.018
	var last_p: Vector3 = hook_pts[hook_pts.size() - 1]
	var last_hr: float = hook_rads[hook_rads.size() - 1]
	var last_fwd := tip_dir
	var last_side := last_fwd.cross(Vector3.RIGHT).normalized()
	var last_up := last_side.cross(last_fwd).normalized()

	for i in segs:
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var p0 := last_p + (last_side * cos(a0) + last_up * sin(a0)) * last_hr
		var p1 := last_p + (last_side * cos(a1) + last_up * sin(a1)) * last_hr
		var n := ((p0 - last_p) + (p1 - last_p) + tip_dir * 0.5).normalized()

		st.set_normal(n); st.set_uv(UV_IRON_HOOP); st.add_vertex(p0)
		st.set_normal(n); st.set_uv(UV_IRON_HOOP); st.add_vertex(p1)
		st.set_normal(n); st.set_uv(UV_IRON_HOOP); st.add_vertex(tip_point)

	st.index()
	var mesh := st.commit()
	var save_path := "res://models/game_ready/harvest_pole.tres"
	var err := ResourceSaver.save(mesh, save_path)
	if err == OK:
		print("[GenerateHarvestPole] Successfully generated and saved to %s (faces=%d)" % [save_path, mesh.get_faces().size() / 3])
	else:
		push_error("[GenerateHarvestPole] Failed to save mesh: %d" % err)

	quit()
