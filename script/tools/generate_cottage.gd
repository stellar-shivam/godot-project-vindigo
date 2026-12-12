@tool
extends SceneTree

# Exact UV coordinates in res://texture/models_color-pallete-real.png (256x128)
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
    print("[CottageBuilder] Starting cottage mesh generation...")
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    
    # House local frame:
    # Origin is at (0, 0, 0)
    # Floor top is at Y = 0.20
    # X spans -2.10 to +2.10 (width 4.2m)
    # Z spans -2.85 to +3.20 (depth 6.05m):
    #   Room: Z from -2.80 to +1.80 (depth 4.60m)
    #   Porch: Z from +1.80 to +3.20 (depth 1.40m)
    
    # 1. Foundation skirting (embedded down to Y = -1.10 to prevent hill gaps)
    _add_box(st, Vector3(0.0, -0.45, 0.20), Vector3(4.28, 1.30, 6.05), UV_STONE_BRACE)
    
    # 2. Main Floor Deck & Porch
    # Perimeter floor beam rim
    _add_box(st, Vector3(0.0, 0.10, 0.20), Vector3(4.36, 0.20, 6.15), UV_WOOD_DARK)
    
    # Floor plank strips (longitudinal planks)
    var num_planks := 16
    var plank_w := 4.24 / float(num_planks)
    for px_idx in num_planks:
        var px := -2.12 + (float(px_idx) + 0.5) * plank_w
        var uv_p := UV_PLANK_WIDE if (px_idx % 2 == 0) else UV_PLANK_PORCH
        _add_box(st, Vector3(px, 0.21, 0.20), Vector3(plank_w - 0.015, 0.04, 6.05), uv_p)
        
    # 3. Corner Timber Columns (Cabin + Porch)
    var post_w := 0.22
    var post_h := 2.25
    var post_y := 0.20 + post_h * 0.5
    # 4 Main room corners
    _add_box(st, Vector3(-2.00, post_y, -2.75), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
    _add_box(st, Vector3(2.00, post_y, -2.75), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
    _add_box(st, Vector3(-2.00, post_y, 1.80), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
    _add_box(st, Vector3(2.00, post_y, 1.80), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
    # 2 Porch front corner posts
    _add_box(st, Vector3(-2.00, post_y, 3.12), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
    _add_box(st, Vector3(2.00, post_y, 3.12), Vector3(post_w, post_h, post_w), UV_WOOD_POST)
    
    # 4. Top Wall Plates / Eave Beams (Y = 2.40)
    var beam_y := 2.42
    var beam_sz := 0.18
    # Left & Right long eave beams spanning full cottage + porch (Z = -2.85 to +3.20)
    _add_box(st, Vector3(-2.00, beam_y, 0.18), Vector3(beam_sz, beam_sz, 6.15), UV_WOOD_DARK)
    _add_box(st, Vector3(2.00, beam_y, 0.18), Vector3(beam_sz, beam_sz, 6.15), UV_WOOD_DARK)
    # Back transverse beam
    _add_box(st, Vector3(0.0, beam_y, -2.75), Vector3(4.00, beam_sz, beam_sz), UV_WOOD_DARK)
    # Front-wall transverse beam (room / porch divider)
    _add_box(st, Vector3(0.0, beam_y, 1.80), Vector3(4.00, beam_sz, beam_sz), UV_WOOD_DARK)
    # Porch front header beam
    _add_box(st, Vector3(0.0, beam_y, 3.12), Vector3(4.00, beam_sz, beam_sz), UV_WOOD_DARK)

    # 5. Porch Railings (Left & Right sides of porch)
    _add_box(st, Vector3(-2.00, 0.88, 2.46), Vector3(0.12, 0.10, 1.15), UV_WOOD_POST)
    _add_box(st, Vector3(2.00, 0.88, 2.46), Vector3(0.12, 0.10, 1.15), UV_WOOD_POST)
    _add_box(st, Vector3(-2.00, 0.54, 2.46), Vector3(0.08, 0.58, 0.08), UV_WOOD_POST)
    _add_box(st, Vector3(2.00, 0.54, 2.46), Vector3(0.08, 0.58, 0.08), UV_WOOD_POST)

    # 6. Solid Back Wall (Z = -2.75)
    _add_box(st, Vector3(0.0, 1.30, -2.75), Vector3(3.90, 2.15, 0.14), UV_PLANK_PORCH)
    for by in [0.80, 1.40, 2.00]:
        _add_box(st, Vector3(0.0, by, -2.77), Vector3(3.88, 0.08, 0.04), UV_WOOD_DARK)

    # 7. Solid Left Wall (X = -2.00, Z from -2.75 to +1.80, len = 4.55m)
    _add_box(st, Vector3(-2.00, 1.30, -0.475), Vector3(0.14, 2.15, 4.55), UV_PLANK_PORCH)
    for by in [0.80, 1.40, 2.00]:
        _add_box(st, Vector3(-2.02, by, -0.475), Vector3(0.04, 0.08, 4.53), UV_WOOD_DARK)

    # 8. Right Wall with Cottage Window (X = +2.00)
    # Window centered at Z = -0.50, Y = 1.05 to 1.95 (width 1.10m, height 0.90m)
    # Looking out towards the clearing and campfire!
    # Wall section below window (Y = 0.20 to 1.05, height 0.85)
    _add_box(st, Vector3(2.00, 0.625, -0.475), Vector3(0.14, 0.85, 4.55), UV_PLANK_PORCH)
    # Wall section above window (Y = 1.95 to 2.37, height 0.42)
    _add_box(st, Vector3(2.00, 2.16, -0.475), Vector3(0.14, 0.42, 4.55), UV_PLANK_PORCH)
    # Wall section rear of window (Z = -2.75 to -1.05, len = 1.70)
    _add_box(st, Vector3(2.00, 1.50, -1.90), Vector3(0.14, 0.90, 1.70), UV_PLANK_PORCH)
    # Wall section front of window (Z = +0.05 to +1.80, len = 1.75)
    _add_box(st, Vector3(2.00, 1.50, 0.925), Vector3(0.14, 0.90, 1.75), UV_PLANK_PORCH)

    # Window wooden sill and casing
    _add_box(st, Vector3(2.00, 1.03, -0.50), Vector3(0.24, 0.08, 1.24), UV_WOOD_DARK) # Sill
    _add_box(st, Vector3(2.00, 1.97, -0.50), Vector3(0.20, 0.08, 1.24), UV_WOOD_DARK) # Top lintel
    _add_box(st, Vector3(2.00, 1.50, -1.07), Vector3(0.18, 0.88, 0.08), UV_WOOD_DARK) # Left frame
    _add_box(st, Vector3(2.00, 1.50, 0.07), Vector3(0.18, 0.88, 0.08), UV_WOOD_DARK)  # Right frame
    # Window inner cream sash & cross mullions (+)
    _add_box(st, Vector3(2.00, 1.50, -0.50), Vector3(0.10, 0.86, 0.04), UV_CHALK_WHITE) # Vertical
    _add_box(st, Vector3(2.00, 1.50, -0.50), Vector3(0.10, 0.04, 1.06), UV_CHALK_WHITE) # Horizontal
    # Window glass pane
    _add_box(st, Vector3(2.00, 1.50, -0.50), Vector3(0.04, 0.84, 1.04), UV_GLASS)

    # 9. Front Wall with Open Doorway (Z = 1.80)
    # Doorway in center: X from -0.55 to +0.55 (width 1.10m), Y from 0.20 to 2.10 (height 1.90m)
    # Left wall section (X = -2.00 to -0.55, width 1.45m)
    _add_box(st, Vector3(-1.275, 1.30, 1.80), Vector3(1.45, 2.15, 0.14), UV_PLANK_PORCH)
    # Right wall section (X = +0.55 to +2.00, width 1.45m)
    _add_box(st, Vector3(1.275, 1.30, 1.80), Vector3(1.45, 2.15, 0.14), UV_PLANK_PORCH)
    # Wall above door (X = -0.55 to +0.55, Y = 2.10 to 2.37, height 0.27m)
    _add_box(st, Vector3(0.0, 2.235, 1.80), Vector3(1.10, 0.27, 0.14), UV_PLANK_PORCH)
    
    # Door frame trim (left post, right post, header beam)
    _add_box(st, Vector3(-0.58, 1.15, 1.80), Vector3(0.10, 1.90, 0.20), UV_WOOD_DARK)
    _add_box(st, Vector3(0.58, 1.15, 1.80), Vector3(0.10, 1.90, 0.20), UV_WOOD_DARK)
    _add_box(st, Vector3(0.0, 2.12, 1.80), Vector3(1.26, 0.10, 0.20), UV_WOOD_DARK)
    # Door threshold
    _add_box(st, Vector3(0.0, 0.22, 1.80), Vector3(1.10, 0.04, 0.18), UV_WOOD_DARK)
    
    # Rustic wooden door panel swung slightly ajar inward into the room
    var door_pivot := Vector3(-0.48, 1.15, 1.74)
    var door_w := 0.98
    var door_rot := -deg_to_rad(65.0)
    var door_dir := Vector3(cos(door_rot), 0.0, sin(door_rot))
    var door_center := door_pivot + door_dir * (door_w * 0.5)
    var door_xf := Transform3D(Basis(Vector3.UP, door_rot), door_center)
    _add_box_xform(st, door_xf, Vector3(door_w, 1.84, 0.06), UV_DOOR_WOOD)
    # Door iron handle
    var handle_pos := door_pivot + door_dir * (door_w * 0.85) + Vector3(0.0, -0.15, 0.0)
    _add_box(st, handle_pos, Vector3(0.05, 0.14, 0.08), UV_STONE_BRACE)

    # 10. Front and Rear Triangular Gables
    # Rear Gable at Z = -2.75 from Y = 2.40 to ridge Y = 3.75
    _add_gable(st, -2.75, 2.40, 3.75, 2.00, UV_PLANK_PORCH, Vector3(0, 0, -1))
    # Mid Gable above front wall at Z = 1.80
    _add_gable(st, 1.80, 2.40, 3.75, 2.00, UV_PLANK_PORCH, Vector3(0, 0, 1))

    # 11. Pitched Gabled Roof (Spans from rear overhang Z = -3.10 to porch front overhang Z = +3.50)
    var z_rear_eave := -3.10
    var z_front_eave := 3.50
    var ridge_y := 3.78
    var eave_y := 2.26
    var eave_x := 2.42
    
    # Left roof slope (X: -2.42 to 0.0)
    _add_roof_slope(st, -eave_x, 0.0, eave_y, ridge_y, z_rear_eave, z_front_eave, UV_ROOF_WOOD, true)
    # Right roof slope (X: 0.0 to +2.42)
    _add_roof_slope(st, 0.0, eave_x, ridge_y, eave_y, z_rear_eave, z_front_eave, UV_ROOF_WOOD, false)
    
    # Ridge beam capping the apex
    _add_box(st, Vector3(0.0, ridge_y + 0.05, (z_rear_eave + z_front_eave) * 0.5), Vector3(0.18, 0.12, (z_front_eave - z_rear_eave) + 0.04), UV_WOOD_DARK)
    
    # Fascia trim along the gable eaves
    _add_fascia_trim(st, z_rear_eave, eave_x, eave_y, ridge_y, UV_WOOD_DARK)
    _add_fascia_trim(st, z_front_eave, eave_x, eave_y, ridge_y, UV_WOOD_DARK)

    # Commit mesh
    var mesh: ArrayMesh = st.commit()
    print("[CottageBuilder] Mesh created! Vertex count: ", mesh.get_faces().size() * 3, " Tris: ", mesh.get_faces().size() / 3)
    print("[CottageBuilder] AABB: ", mesh.get_aabb())
    
    # Save as .tres
    var res_path := "res://models/game_ready/cottage.tres"
    var err := ResourceSaver.save(mesh, res_path)
    if err == OK:
        print("[CottageBuilder] Successfully saved cottage mesh to: ", res_path)
    else:
        print("[CottageBuilder] ERROR saving cottage mesh: ", err)
    quit(0)


func _add_box(st: SurfaceTool, center: Vector3, size: Vector3, uv_pt: Vector2) -> void:
    _add_box_xform(st, Transform3D(Basis.IDENTITY, center), size, uv_pt)


func _add_box_xform(st: SurfaceTool, xf: Transform3D, size: Vector3, uv_pt: Vector2) -> void:
    var hx := size.x * 0.5
    var hy := size.y * 0.5
    var hz := size.z * 0.5
    var pts := [
        Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz),
        Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)
    ]
    var faces := [
        [0, 1, 2, 3, Vector3(0, 0, -1)], # Back
        [5, 4, 7, 6, Vector3(0, 0, 1)],  # Front
        [4, 0, 3, 7, Vector3(-1, 0, 0)], # Left
        [1, 5, 6, 2, Vector3(1, 0, 0)],  # Right
        [3, 2, 6, 7, Vector3(0, 1, 0)],  # Top
        [4, 5, 1, 0, Vector3(0, -1, 0)]  # Bottom
    ]
    for f in faces:
        var n: Vector3 = (xf.basis * (f[4] as Vector3)).normalized()
        var p0: Vector3 = xf * pts[f[0]]
        var p1: Vector3 = xf * pts[f[1]]
        var p2: Vector3 = xf * pts[f[2]]
        var p3: Vector3 = xf * pts[f[3]]
        
        # Two triangles for the quad (CW winding for Godot 4)
        st.set_normal(n)
        st.set_uv(uv_pt)
        st.add_vertex(p0)
        st.set_normal(n)
        st.set_uv(uv_pt)
        st.add_vertex(p1)
        st.set_normal(n)
        st.set_uv(uv_pt)
        st.add_vertex(p2)
        
        st.set_normal(n)
        st.set_uv(uv_pt)
        st.add_vertex(p0)
        st.set_normal(n)
        st.set_uv(uv_pt)
        st.add_vertex(p2)
        st.set_normal(n)
        st.set_uv(uv_pt)
        st.add_vertex(p3)


func _add_gable(st: SurfaceTool, z_pos: float, y_base: float, y_peak: float, half_w: float, uv_pt: Vector2, normal: Vector3) -> void:
    var p_left := Vector3(-half_w, y_base, z_pos)
    var p_right := Vector3(half_w, y_base, z_pos)
    var p_peak := Vector3(0.0, y_peak, z_pos)
    
    if normal.z < 0:
        # Facing -Z (rear)
        st.set_normal(normal)
        st.set_uv(uv_pt)
        st.add_vertex(p_right)
        st.set_normal(normal)
        st.set_uv(uv_pt)
        st.add_vertex(p_left)
        st.set_normal(normal)
        st.set_uv(uv_pt)
        st.add_vertex(p_peak)
    else:
        # Facing +Z (front)
        st.set_normal(normal)
        st.set_uv(uv_pt)
        st.add_vertex(p_left)
        st.set_normal(normal)
        st.set_uv(uv_pt)
        st.add_vertex(p_right)
        st.set_normal(normal)
        st.set_uv(uv_pt)
        st.add_vertex(p_peak)


func _add_roof_slope(st: SurfaceTool, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, uv_pt: Vector2, is_left: bool) -> void:
    var p0 := Vector3(x0, y0, z0) # Eave rear
    var p1 := Vector3(x1, y1, z0) # Ridge rear
    var p2 := Vector3(x1, y1, z1) # Ridge front
    var p3 := Vector3(x0, y0, z1) # Eave front
    
    var v_edge := (p1 - p0).normalized()
    var v_len := (p3 - p0).normalized()
    var n := (v_len.cross(v_edge)).normalized()
    if is_left:
        n = (v_edge.cross(v_len)).normalized()
    if n.y < 0.0:
        n = -n
        
    # Top face
    st.set_normal(n)
    st.set_uv(uv_pt)
    st.add_vertex(p0)
    st.set_normal(n)
    st.set_uv(uv_pt)
    st.add_vertex(p1)
    st.set_normal(n)
    st.set_uv(uv_pt)
    st.add_vertex(p2)
    
    st.set_normal(n)
    st.set_uv(uv_pt)
    st.add_vertex(p0)
    st.set_normal(n)
    st.set_uv(uv_pt)
    st.add_vertex(p2)
    st.set_normal(n)
    st.set_uv(uv_pt)
    st.add_vertex(p3)
    
    # Underside ceiling (visible from porch / inside)
    var n_under := -n
    st.set_normal(n_under)
    st.set_uv(uv_pt)
    st.add_vertex(p0)
    st.set_normal(n_under)
    st.set_uv(uv_pt)
    st.add_vertex(p2)
    st.set_normal(n_under)
    st.set_uv(uv_pt)
    st.add_vertex(p1)
    
    st.set_normal(n_under)
    st.set_uv(uv_pt)
    st.add_vertex(p0)
    st.set_normal(n_under)
    st.set_uv(uv_pt)
    st.add_vertex(p3)
    st.set_normal(n_under)
    st.set_uv(uv_pt)
    st.add_vertex(p2)


func _add_fascia_trim(st: SurfaceTool, z_pos: float, half_w: float, eave_y: float, ridge_y: float, uv_pt: Vector2) -> void:
    var p_left_eave := Vector3(-half_w, eave_y, z_pos)
    var p_peak := Vector3(0.0, ridge_y, z_pos)
    var p_right_eave := Vector3(half_w, eave_y, z_pos)
    
    var board_th := 0.12
    _add_box(st, (p_left_eave + p_peak) * 0.5, Vector3(half_w, board_th, board_th), uv_pt)
    _add_box(st, (p_right_eave + p_peak) * 0.5, Vector3(half_w, board_th, board_th), uv_pt)
