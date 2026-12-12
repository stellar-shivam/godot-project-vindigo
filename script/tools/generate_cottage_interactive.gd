@tool
extends SceneTree

# Generates modular cottage, interactive door, and interactive window meshes
const UV_PLANK_WIDE := Vector2(108.0 / 256.0, 16.0 / 128.0)    # Floor planks (#5d4a37)
const UV_PLANK_PORCH := Vector2(124.0 / 256.0, 16.0 / 128.0)   # Honey siding & porch (#70573b)
const UV_WOOD_POST := Vector2(148.0 / 256.0, 16.0 / 128.0)     # Timber columns / beams (#35281f)
const UV_WOOD_DARK := Vector2(156.0 / 256.0, 16.0 / 128.0)     # Dark timber headers / trim (#4a3624)
const UV_STONE_BRACE := Vector2(168.0 / 256.0, 16.0 / 128.0)   # Foundation stone (#363433)
const UV_ROOF_WOOD := Vector2(132.0 / 256.0, 16.0 / 128.0)     # Weathered roof shingles (#2b231c)
const UV_CHALK_WHITE := Vector2(244.0 / 256.0, 16.0 / 128.0)   # Window frame & trim (#beb394)
const UV_GLASS := Vector2(28.0 / 256.0, 122.0 / 128.0)         # Sky blue window glass (#6e9ecb)
const UV_DOOR_WOOD := Vector2(116.0 / 256.0, 36.0 / 128.0)     # Warm door panel (#d69d5b)

func _init():
	print("[CottageBuilder] Starting interactive cottage mesh generation...")
	_build_cottage_shell()
	_build_cottage_door()
	_build_cottage_window()
	print("[CottageBuilder] All interactive cottage meshes generated successfully!")
	quit(0)


func _build_cottage_shell() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	# 1. Foundation skirting
	_add_box(st, Vector3(0.0, -0.45, 0.20), Vector3(4.28, 1.30, 6.05), UV_STONE_BRACE)
	
	# 2. Main Floor Deck & Porch
	_add_box(st, Vector3(0.0, 0.10, 0.20), Vector3(4.36, 0.20, 6.15), UV_WOOD_DARK)
	var num_planks := 16
	var plank_w := 4.24 / float(num_planks)
	for px_idx in num_planks:
		var px := -2.12 + (float(px_idx) + 0.5) * plank_w
		var uv_p := UV_PLANK_WIDE if (px_idx % 2 == 0) else UV_PLANK_PORCH
		_add_box(st, Vector3(px, 0.21, 0.20), Vector3(plank_w - 0.015, 0.04, 6.05), uv_p)
		
	# 3. Corner Timber Columns
	var post_w := 0.22
	var post_h := 2.25
	var post_y := 0.20 + post_h * 0.5
	_add_box(st, Vector3(-2.00, post_y, -2.75), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
	_add_box(st, Vector3(2.00, post_y, -2.75), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
	_add_box(st, Vector3(-2.00, post_y, 1.80), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
	_add_box(st, Vector3(2.00, post_y, 1.80), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
	_add_box(st, Vector3(-2.00, post_y, 3.12), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
	_add_box(st, Vector3(2.00, post_y, 3.12), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
	
	# 4. Top Wall Plates / Eave Beams
	var beam_y := 2.42
	var beam_sz := 0.18
	_add_box(st, Vector3(-2.00, beam_y, 0.18), Vector3(beam_sz, beam_sz, 6.15), UV_WOOD_DARK)
	_add_box(st, Vector3(2.00, beam_y, 0.18), Vector3(beam_sz, beam_sz, 6.15), UV_WOOD_DARK)
	_add_box(st, Vector3(0.0, beam_y, -2.75), Vector3(4.00, beam_sz, beam_sz), UV_WOOD_DARK)
	_add_box(st, Vector3(0.0, beam_y, 1.80), Vector3(4.00, beam_sz, beam_sz), UV_WOOD_DARK)
	_add_box(st, Vector3(0.0, beam_y, 3.12), Vector3(4.00, beam_sz, beam_sz), UV_WOOD_DARK)

	# 5. Porch Railings
	_add_box(st, Vector3(-2.00, 0.88, 2.46), Vector3(0.12, 0.10, 1.15), UV_WOOD_POST)
	_add_box(st, Vector3(2.00, 0.88, 2.46), Vector3(0.12, 0.10, 1.15), UV_WOOD_POST)
	_add_box(st, Vector3(-2.00, 0.54, 2.46), Vector3(0.08, 0.58, 0.08), UV_WOOD_POST)
	_add_box(st, Vector3(2.00, 0.54, 2.46), Vector3(0.08, 0.58, 0.08), UV_WOOD_POST)

	# 6. Solid Back Wall
	_add_box(st, Vector3(0.0, 1.30, -2.75), Vector3(3.90, 2.15, 0.14), UV_PLANK_PORCH)
	for by in [0.80, 1.40, 2.00]:
		_add_box(st, Vector3(0.0, by, -2.77), Vector3(3.88, 0.08, 0.04), UV_WOOD_DARK)

	# 7. Solid Left Wall
	_add_box(st, Vector3(-2.00, 1.30, -0.475), Vector3(0.14, 2.15, 4.55), UV_PLANK_PORCH)
	for by in [0.80, 1.40, 2.00]:
		_add_box(st, Vector3(-2.02, by, -0.475), Vector3(0.04, 0.08, 4.53), UV_WOOD_DARK)

	# 8. Right Wall with Cottage Window Opening (X = +2.00)
	# Below window
	_add_box(st, Vector3(2.00, 0.625, -0.475), Vector3(0.14, 0.85, 4.55), UV_PLANK_PORCH)
	# Above window
	_add_box(st, Vector3(2.00, 2.16, -0.475), Vector3(0.14, 0.42, 4.55), UV_PLANK_PORCH)
	# Rear of window
	_add_box(st, Vector3(2.00, 1.50, -1.90), Vector3(0.14, 0.90, 1.70), UV_PLANK_PORCH)
	# Front of window
	_add_box(st, Vector3(2.00, 1.50, 0.925), Vector3(0.14, 0.90, 1.75), UV_PLANK_PORCH)

	# Window casing (frame)
	_add_box(st, Vector3(2.00, 1.03, -0.50), Vector3(0.24, 0.08, 1.24), UV_WOOD_DARK) # Sill
	_add_box(st, Vector3(2.00, 1.97, -0.50), Vector3(0.20, 0.08, 1.24), UV_WOOD_DARK) # Top lintel
	_add_box(st, Vector3(2.00, 1.50, -1.07), Vector3(0.18, 0.88, 0.08), UV_WOOD_DARK) # Left frame
	_add_box(st, Vector3(2.00, 1.50, 0.07), Vector3(0.18, 0.88, 0.08), UV_WOOD_DARK)  # Right frame

	# 9. Front Wall with Open Doorway (Z = 1.80)
	_add_box(st, Vector3(-1.275, 1.30, 1.80), Vector3(1.45, 2.15, 0.14), UV_PLANK_PORCH)
	_add_box(st, Vector3(1.275, 1.30, 1.80), Vector3(1.45, 2.15, 0.14), UV_PLANK_PORCH)
	_add_box(st, Vector3(0.0, 2.235, 1.80), Vector3(1.10, 0.27, 0.14), UV_PLANK_PORCH)
	
	# Door frame trim & threshold
	_add_box(st, Vector3(-0.58, 1.15, 1.80), Vector3(0.10, 1.90, 0.20), UV_WOOD_DARK)
	_add_box(st, Vector3(0.58, 1.15, 1.80), Vector3(0.10, 1.90, 0.20), UV_WOOD_DARK)
	_add_box(st, Vector3(0.0, 2.12, 1.80), Vector3(1.26, 0.10, 0.20), UV_WOOD_DARK)
	_add_box(st, Vector3(0.0, 0.22, 1.80), Vector3(1.10, 0.04, 0.18), UV_WOOD_DARK)

	# 10. Front and Rear Triangular Gables
	_add_gable(st, -2.75, 2.40, 3.75, 2.00, UV_PLANK_PORCH, Vector3(0, 0, -1))
	_add_gable(st, 1.80, 2.40, 3.75, 2.00, UV_PLANK_PORCH, Vector3(0, 0, 1))

	# 11. Pitched Gabled Roof
	var z_rear_eave := -3.10
	var z_front_eave := 3.50
	var ridge_y := 3.78
	var eave_y := 2.26
	var eave_x := 2.42
	_add_roof_slope(st, -eave_x, 0.0, eave_y, ridge_y, z_rear_eave, z_front_eave, UV_ROOF_WOOD, true)
	_add_roof_slope(st, 0.0, eave_x, ridge_y, eave_y, z_rear_eave, z_front_eave, UV_ROOF_WOOD, false)
	_add_box(st, Vector3(0.0, ridge_y + 0.05, (z_rear_eave + z_front_eave) * 0.5), Vector3(0.18, 0.12, (z_front_eave - z_rear_eave) + 0.04), UV_WOOD_DARK)
	_add_fascia_trim(st, z_rear_eave, eave_x, eave_y, ridge_y, UV_WOOD_DARK)
	_add_fascia_trim(st, z_front_eave, eave_x, eave_y, ridge_y, UV_WOOD_DARK)

	var mesh: ArrayMesh = st.commit()
	ResourceSaver.save(mesh, "res://models/game_ready/cottage.tres")


func _build_cottage_door() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	# Hinge pivot at local (0, 0, 0).
	# Door panel extends along +X (width 1.04m, height 1.84m, depth 0.06m)
	var door_w := 1.04
	var door_h := 1.84
	var door_d := 0.06
	_add_box(st, Vector3(door_w * 0.5, 0.0, 0.0), Vector3(door_w, door_h, door_d), UV_DOOR_WOOD)
	
	# Iron handle
	_add_box(st, Vector3(door_w * 0.88, -0.10, 0.0), Vector3(0.05, 0.16, 0.10), UV_STONE_BRACE)
	
	# Top & bottom battens
	_add_box(st, Vector3(door_w * 0.5, 0.65, 0.0), Vector3(door_w - 0.04, 0.12, door_d + 0.02), UV_WOOD_DARK)
	_add_box(st, Vector3(door_w * 0.5, -0.65, 0.0), Vector3(door_w - 0.04, 0.12, door_d + 0.02), UV_WOOD_DARK)
	# Diagonal brace
	_add_box(st, Vector3(door_w * 0.5, 0.0, 0.0), Vector3(door_w - 0.10, 0.10, door_d + 0.02), UV_WOOD_DARK)

	var mesh: ArrayMesh = st.commit()
	ResourceSaver.save(mesh, "res://models/game_ready/cottage_door.tres")


func _build_cottage_window() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	# Hinge pivot at local (0, 0, 0).
	# Window sash extends along +Z (depth 1.04m, height 0.84m, thickness 0.06m)
	var win_len := 1.04
	var win_h := 0.84
	
	# Outer cream wooden frame
	_add_box(st, Vector3(0.0, 0.0, win_len * 0.5), Vector3(0.08, win_h, 0.06), UV_CHALK_WHITE) # Hinge rail
	_add_box(st, Vector3(0.0, 0.0, win_len - 0.03), Vector3(0.08, win_h, 0.06), UV_CHALK_WHITE) # Opening rail
	_add_box(st, Vector3(0.0, win_h * 0.5 - 0.03, win_len * 0.5), Vector3(0.08, 0.06, win_len), UV_CHALK_WHITE) # Top rail
	_add_box(st, Vector3(0.0, -win_h * 0.5 + 0.03, win_len * 0.5), Vector3(0.08, 0.06, win_len), UV_CHALK_WHITE) # Bottom rail
	
	# Center cross mullions
	_add_box(st, Vector3(0.0, 0.0, win_len * 0.5), Vector3(0.07, win_h - 0.06, 0.04), UV_CHALK_WHITE)
	_add_box(st, Vector3(0.0, 0.0, win_len * 0.5), Vector3(0.07, 0.04, win_len - 0.06), UV_CHALK_WHITE)
	
	# Translucent sky-blue glass pane
	_add_box(st, Vector3(0.0, 0.0, win_len * 0.5), Vector3(0.02, win_h - 0.08, win_len - 0.08), UV_GLASS)

	var mesh: ArrayMesh = st.commit()
	ResourceSaver.save(mesh, "res://models/game_ready/cottage_window.tres")


func _add_box(st: SurfaceTool, center: Vector3, size: Vector3, uv_pt: Vector2) -> void:
	_add_box_xform(st, Transform3D(Basis.IDENTITY, center), size, uv_pt)


func _add_box_xform(st: SurfaceTool, xf: Transform3D, size: Vector3, uv_pt: Vector2) -> void:
	var hx := size.x * 0.5; var hy := size.y * 0.5; var hz := size.z * 0.5
	var faces := [
		[Vector3(hx, hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(0, 0, 1)],
		[Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(0, 0, -1)],
		[Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-1, 0, 0)],
		[Vector3(hx, hy, -hz), Vector3(hx, hy, hz), Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(1, 0, 0)],
		[Vector3(-hx, hy, -hz), Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(0, 1, 0)],
		[Vector3(-hx, -hy, hz), Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(0, -1, 0)]
	]
	for face in faces:
		var n: Vector3 = xf.basis * (face[4] as Vector3)
		var v0: Vector3 = xf * (face[0] as Vector3)
		var v1: Vector3 = xf * (face[1] as Vector3)
		var v2: Vector3 = xf * (face[2] as Vector3)
		var v3: Vector3 = xf * (face[3] as Vector3)
		_add_quad(st, v0, v1, v2, v3, n, uv_pt)


func _add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, norm: Vector3, uv_pt: Vector2) -> void:
	st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v0)
	st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v1)
	st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v2)
	st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v0)
	st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v2)
	st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v3)


func _add_gable(st: SurfaceTool, z_pos: float, y_base: float, y_ridge: float, x_half: float, uv_pt: Vector2, norm: Vector3) -> void:
	var v_left := Vector3(-x_half, y_base, z_pos)
	var v_right := Vector3(x_half, y_base, z_pos)
	var v_apex := Vector3(0.0, y_ridge, z_pos)
	if norm.z > 0.0:
		st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v_left)
		st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v_right)
		st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v_apex)
	else:
		st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v_right)
		st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v_left)
		st.set_normal(norm); st.set_uv(uv_pt); st.add_vertex(v_apex)


func _add_roof_slope(st: SurfaceTool, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, uv_pt: Vector2, is_left: bool) -> void:
	var v0 := Vector3(x0, y0, z1)
	var v1 := Vector3(x0, y0, z0)
	var v2 := Vector3(x1, y1, z0)
	var v3 := Vector3(x1, y1, z1)
	var edge1 := (v1 - v0).normalized()
	var edge2 := (v3 - v0).normalized()
	var norm := edge1.cross(edge2).normalized()
	if is_left and norm.y < 0.0: norm = -norm
	if not is_left and norm.y < 0.0: norm = -norm
	_add_quad(st, v0, v1, v2, v3, norm, uv_pt)


func _add_fascia_trim(st: SurfaceTool, z_pos: float, eave_x: float, eave_y: float, ridge_y: float, uv_pt: Vector2) -> void:
	var t_thick := 0.08
	var t_width := 0.14
	var left_len := Vector2(eave_x, ridge_y - eave_y).length()
	var left_angle := atan2(ridge_y - eave_y, eave_x)
	var left_mid := Vector3(-eave_x * 0.5, (eave_y + ridge_y) * 0.5, z_pos)
	var left_xf := Transform3D(Basis(Vector3.FORWARD, left_angle), left_mid)
	_add_box_xform(st, left_xf, Vector3(left_len, t_width, t_thick), uv_pt)
	var right_mid := Vector3(eave_x * 0.5, (eave_y + ridge_y) * 0.5, z_pos)
	var right_xf := Transform3D(Basis(Vector3.FORWARD, -left_angle), right_mid)
	_add_box_xform(st, right_xf, Vector3(left_len, t_width, t_thick), uv_pt)
