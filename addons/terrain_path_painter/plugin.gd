@tool
extends EditorPlugin

const MODE_SELECT := 0
const MODE_PAINT := 1
const MODE_ERASE := 2

var _baker: TerrainWorldMapBaker = null
var _mode: int = MODE_SELECT
var _brush_radius: float = 2.4
var _brush_strength: float = 0.85
var _brush_softness: float = 0.60

var _toolbar: HBoxContainer = null
var _btn_select: Button = null
var _btn_paint: Button = null
var _btn_erase: Button = null
var _spin_radius: SpinBox = null
var _spin_strength: SpinBox = null
var _spin_softness: SpinBox = null

var _cursor_node: MeshInstance3D = null
var _cursor_mat: StandardMaterial3D = null
var _last_cursor_softness: float = -1.0

var _painting: bool = false
var _stroke_erase: bool = false
var _stroke_touched: bool = false
var _stroke_before: PackedByteArray = PackedByteArray()
var _has_last_dab: bool = false
var _last_dab_pos: Vector3 = Vector3.ZERO


func _enter_tree() -> void:
	_build_toolbar()
	add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _toolbar)
	_toolbar.visible = false


func _exit_tree() -> void:
	_abort_active_session()
	_free_cursor()
	if _toolbar != null:
		remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_MENU, _toolbar)
		_toolbar.queue_free()
		_toolbar = null


func _handles(object: Object) -> bool:
	if object is TerrainWorldMapBaker:
		return true
	if object is Path3D:
		var pnode := object as Path3D
		return pnode.get_parent() is TerrainWorldMapBaker
	return false


func _edit(object: Object) -> void:
	var next_baker: TerrainWorldMapBaker = null
	if object is TerrainWorldMapBaker:
		next_baker = object as TerrainWorldMapBaker
	elif object is Path3D and (object as Path3D).get_parent() is TerrainWorldMapBaker:
		next_baker = (object as Path3D).get_parent() as TerrainWorldMapBaker

	if next_baker != _baker:
		_abort_active_session()
		_free_cursor()
		_baker = next_baker


func _make_visible(visible: bool) -> void:
	if _toolbar != null:
		_toolbar.visible = visible
	if not visible:
		_abort_active_session()
		_hide_cursor()
	elif _mode != MODE_SELECT:
		_ensure_cursor()


func _forward_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	if _baker == null or not is_instance_valid(_baker) or _mode == MODE_SELECT:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.alt_pressed and not kev.ctrl_pressed:
			if kev.keycode == KEY_BRACKETLEFT:
				_set_radius(_brush_radius - 0.3)
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			elif kev.keycode == KEY_BRACKETRIGHT:
				_set_radius(_brush_radius + 0.3)
				return EditorPlugin.AFTER_GUI_INPUT_STOP

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return EditorPlugin.AFTER_GUI_INPUT_PASS

		if mb.pressed:
			if mb.alt_pressed or mb.ctrl_pressed or mb.meta_pressed:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			_begin_stroke(viewport_camera, mb.position, mb.shift_pressed)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		elif _painting:
			_finish_stroke()
			return EditorPlugin.AFTER_GUI_INPUT_STOP

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var hit := _raycast_terrain(viewport_camera, mm.position)
		if hit.is_empty():
			_hide_cursor()
			return EditorPlugin.AFTER_GUI_INPUT_STOP if _painting else EditorPlugin.AFTER_GUI_INPUT_PASS

		var pos: Vector3 = hit["position"]
		var nrm: Vector3 = hit["normal"]
		_update_cursor(pos, nrm, (_mode == MODE_ERASE) or mm.shift_pressed)

		if _painting:
			if not _has_last_dab:
				_baker.apply_paint_dab(pos, _brush_radius, _brush_strength, _brush_softness, _stroke_erase)
				_last_dab_pos = pos
				_has_last_dab = true
				_stroke_touched = true
			else:
				var spacing: float = maxf(0.18, _brush_radius * 0.22)
				var d: float = Vector2(pos.x - _last_dab_pos.x, pos.z - _last_dab_pos.z).length()
				if d >= spacing:
					_baker.apply_paint_stroke_segment(_last_dab_pos, pos, _brush_radius, _brush_strength, _brush_softness, _stroke_erase, spacing)
					_last_dab_pos = pos
					_stroke_touched = true
			return EditorPlugin.AFTER_GUI_INPUT_STOP

	return EditorPlugin.AFTER_GUI_INPUT_PASS


# ---------------------------------------------------------------------------
# Stroke & Undo/Redo
# ---------------------------------------------------------------------------
func _begin_stroke(cam: Camera3D, screen_pos: Vector2, shift_held: bool) -> void:
	if not _baker.begin_paint_session():
		push_warning("TerrainPathPainter: assign Terrain Parent on TerrainWorldMapBaker first.")
		return
	_painting = true
	_stroke_erase = (_mode == MODE_ERASE) or shift_held
	_stroke_before = _baker.snapshot_mask_bytes()
	_stroke_touched = false
	_has_last_dab = false

	var hit := _raycast_terrain(cam, screen_pos)
	if not hit.is_empty():
		var pos: Vector3 = hit["position"]
		var nrm: Vector3 = hit["normal"]
		_update_cursor(pos, nrm, _stroke_erase)
		_baker.apply_paint_dab(pos, _brush_radius, _brush_strength, _brush_softness, _stroke_erase)
		_last_dab_pos = pos
		_has_last_dab = true
		_stroke_touched = true


func _finish_stroke() -> void:
	_painting = false
	_has_last_dab = false
	if _baker == null or not is_instance_valid(_baker):
		_stroke_before = PackedByteArray()
		return
	_baker.end_paint_session(_stroke_touched)
	if _stroke_touched:
		var after_bytes: PackedByteArray = _baker.snapshot_mask_bytes()
		if after_bytes != _stroke_before:
			var ur := get_undo_redo()
			ur.create_action("Erase Terrain Dirt Path" if _stroke_erase else "Paint Terrain Dirt Path")
			ur.add_do_method(_baker, &"restore_mask_bytes", after_bytes)
			ur.add_undo_method(_baker, &"restore_mask_bytes", _stroke_before)
			ur.commit_action(false)
	_stroke_before = PackedByteArray()
	_stroke_touched = false


func _abort_active_session() -> void:
	if _painting and _baker != null and is_instance_valid(_baker):
		_finish_stroke()
	elif _baker != null and is_instance_valid(_baker):
		_baker.end_paint_session(false)
	_painting = false
	_has_last_dab = false
	_stroke_before = PackedByteArray()


# ---------------------------------------------------------------------------
# Terrain Raycast (ignores House, WorldEndBorder & props)
# ---------------------------------------------------------------------------
func _raycast_terrain(camera: Camera3D, screen_pos: Vector2) -> Dictionary:
	if camera == null or _baker == null or _baker.terrain_parent == null:
		return {}
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	var to: Vector3 = origin + dir * 2000.0
	var ss := camera.get_world_3d().direct_space_state
	var exclude: Array[RID] = []

	for _attempt in 8:
		var q := PhysicsRayQueryParameters3D.create(origin, to)
		q.collide_with_areas = false
		q.collide_with_bodies = true
		q.exclude = exclude
		var hit := ss.intersect_ray(q)
		if hit.is_empty():
			return {}
		var col := hit.get("collider") as Node
		if _is_terrain_collider(col):
			return hit
		var rid_val: Variant = hit.get("rid")
		if rid_val is RID:
			exclude.append(rid_val as RID)
		else:
			break
	return {}


func _is_terrain_collider(collider: Node) -> bool:
	if collider == null or _baker == null or _baker.terrain_parent == null:
		return false
	var cur: Node = collider
	while cur != null:
		if cur.name.begins_with(_baker.chunk_prefix):
			return true
		if cur == _baker.terrain_parent:
			return false
		cur = cur.get_parent()
	return false


# ---------------------------------------------------------------------------
# 3D Brush Ring Cursor (never owned -> never saved in .tscn)
# ---------------------------------------------------------------------------
func _ensure_cursor() -> void:
	if _baker == null or not is_instance_valid(_baker) or not _baker.is_inside_tree():
		return
	if _cursor_node == null or not is_instance_valid(_cursor_node):
		_cursor_node = MeshInstance3D.new()
		_cursor_node.name = "_TerrainPathBrushCursor"
		_cursor_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_cursor_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_cursor_mat = StandardMaterial3D.new()
		_cursor_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_cursor_mat.no_depth_test = true
		_cursor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_cursor_mat.albedo_color = Color(1.0, 0.72, 0.25, 0.92)
		_cursor_node.material_override = _cursor_mat
		_rebuild_cursor_mesh()
		_baker.add_child(_cursor_node) # intentionally leave owner = null!
	elif _cursor_node.get_parent() != _baker:
		if _cursor_node.get_parent() != null:
			_cursor_node.get_parent().remove_child(_cursor_node)
		_baker.add_child(_cursor_node)


func _rebuild_cursor_mesh() -> void:
	if _cursor_node == null:
		return
	var st := ImmediateMesh.new()
	st.surface_begin(Mesh.PRIMITIVE_LINES)
	var segs: int = 40
	var inner_r: float = clampf(1.0 - _brush_softness, 0.05, 0.95)
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		st.surface_add_vertex(Vector3(cos(a0), 0.0, sin(a0)))
		st.surface_add_vertex(Vector3(cos(a1), 0.0, sin(a1)))
		if i % 2 == 0:
			st.surface_add_vertex(Vector3(cos(a0) * inner_r, 0.0, sin(a0) * inner_r))
			st.surface_add_vertex(Vector3(cos(a1) * inner_r, 0.0, sin(a1) * inner_r))
	st.surface_add_vertex(Vector3(-0.12, 0.0, 0.0))
	st.surface_add_vertex(Vector3(0.12, 0.0, 0.0))
	st.surface_add_vertex(Vector3(0.0, 0.0, -0.12))
	st.surface_add_vertex(Vector3(0.0, 0.0, 0.12))
	st.surface_end()
	_cursor_node.mesh = st
	_last_cursor_softness = _brush_softness


func _update_cursor(world_pos: Vector3, normal: Vector3, is_erase: bool) -> void:
	_ensure_cursor()
	if _cursor_node == null:
		return
	if not is_equal_approx(_last_cursor_softness, _brush_softness):
		_rebuild_cursor_mesh()
	var n: Vector3 = normal.normalized() if normal.length_squared() > 0.01 else Vector3.UP
	var rot := Basis(Quaternion(Vector3.UP, n))
	var xf := Transform3D(rot.scaled(Vector3(_brush_radius, 1.0, _brush_radius)), world_pos + n * 0.08)
	_cursor_node.global_transform = xf
	if _cursor_mat != null:
		_cursor_mat.albedo_color = Color(0.35, 0.85, 1.0, 0.92) if is_erase else Color(1.0, 0.72, 0.25, 0.92)
	_cursor_node.visible = true


func _hide_cursor() -> void:
	if _cursor_node != null and is_instance_valid(_cursor_node):
		_cursor_node.visible = false


func _free_cursor() -> void:
	if _cursor_node != null and is_instance_valid(_cursor_node):
		if _cursor_node.get_parent() != null:
			_cursor_node.get_parent().remove_child(_cursor_node)
		_cursor_node.queue_free()
	_cursor_node = null


# ---------------------------------------------------------------------------
# Toolbar UI
# ---------------------------------------------------------------------------
func _build_toolbar() -> void:
	_toolbar = HBoxContainer.new()
	_toolbar.add_theme_constant_override(&"separation", 4)

	var grp := ButtonGroup.new()

	_btn_select = _make_mode_btn("Select", grp, MODE_SELECT, "Normal 3D selection & Path3D editing mode")
	_btn_paint = _make_mode_btn("Paint", grp, MODE_PAINT, "Paint dirt path in 3D (Shift = Erase, [ / ] = Size)")
	_btn_erase = _make_mode_btn("Erase", grp, MODE_ERASE, "Erase painted dirt path in 3D ([ / ] = Size)")
	_btn_select.button_pressed = true

	_toolbar.add_child(_btn_select)
	_toolbar.add_child(_btn_paint)
	_toolbar.add_child(_btn_erase)
	_toolbar.add_child(VSeparator.new())

	_spin_radius = _make_spin("R:", 0.8, 12.0, 0.2, _brush_radius, "m", "Brush radius in metres ([ / ] keys)")
	_spin_radius.value_changed.connect(func(v: float) -> void: _brush_radius = v)

	_spin_strength = _make_spin("Str:", 0.1, 1.0, 0.05, _brush_strength, "", "Brush paint strength")
	_spin_strength.value_changed.connect(func(v: float) -> void: _brush_strength = v)

	_spin_softness = _make_spin("Soft:", 0.1, 0.95, 0.05, _brush_softness, "", "Brush edge softness")
	_spin_softness.value_changed.connect(func(v: float) -> void: _brush_softness = v)

	_toolbar.add_child(VSeparator.new())

	var btn_stamp := Button.new()
	btn_stamp.text = "Stamp Path"
	btn_stamp.flat = true
	btn_stamp.tooltip_text = "Stamp DirtTrailPath (Path3D) into path mask, prune grass, and rebake map"
	btn_stamp.pressed.connect(_on_stamp_path_pressed)
	_toolbar.add_child(btn_stamp)

	var btn_prune := Button.new()
	btn_prune.text = "Prune Grass"
	btn_prune.flat = true
	btn_prune.tooltip_text = "Remove grass blades overlapping painted dirt path and rebake AO"
	btn_prune.pressed.connect(_on_prune_pressed)
	_toolbar.add_child(btn_prune)

	var btn_bake := Button.new()
	btn_bake.text = "Bake"
	btn_bake.flat = true
	btn_bake.tooltip_text = "Rebake full terrain_world_map.png (AO + Path + Soil Grit)"
	btn_bake.pressed.connect(_on_bake_pressed)
	_toolbar.add_child(btn_bake)


func _make_mode_btn(text: String, grp: ButtonGroup, mode: int, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = grp
	b.flat = true
	b.tooltip_text = tip
	b.pressed.connect(func() -> void: _set_mode(mode))
	return b


func _make_spin(label_text: String, min_v: float, max_v: float, step_v: float, init_v: float, sfx: String, tip: String) -> SpinBox:
	var lbl := Label.new()
	lbl.text = label_text
	lbl.tooltip_text = tip
	_toolbar.add_child(lbl)

	var sp := SpinBox.new()
	sp.min_value = min_v
	sp.max_value = max_v
	sp.step = step_v
	sp.value = init_v
	sp.suffix = sfx
	sp.tooltip_text = tip
	sp.custom_minimum_size = Vector2(62, 0)
	_toolbar.add_child(sp)
	return sp


func _set_mode(mode: int) -> void:
	_abort_active_session()
	_mode = mode
	if _mode == MODE_SELECT:
		_hide_cursor()
	else:
		_ensure_cursor()


func _set_radius(val: float) -> void:
	_brush_radius = clampf(val, 0.8, 12.0)
	if _spin_radius != null:
		_spin_radius.set_value_no_signal(_brush_radius)


func _on_stamp_path_pressed() -> void:
	if _baker == null or not is_instance_valid(_baker):
		return
	_abort_active_session()
	if _baker._collect_path3d_nodes().is_empty():
		_baker._create_starter_path_node()
	else:
		_baker._stamp_child_paths_and_bake(_baker.auto_prune_grass_on_stamp)


func _on_prune_pressed() -> void:
	if _baker == null or not is_instance_valid(_baker):
		return
	_abort_active_session()
	var removed := _baker.prune_foliage_on_path()
	if removed > 0:
		_baker._run_bake()


func _on_bake_pressed() -> void:
	if _baker == null or not is_instance_valid(_baker):
		return
	_abort_active_session()
	_baker._run_bake()

