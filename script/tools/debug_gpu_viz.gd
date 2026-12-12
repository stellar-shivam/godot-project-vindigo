extends Node
class_name DebugGpuViz
## Runtime GPU visualization helper for gl_compatibility (GLES3):
##   - "overdraw": additive hit-counter pass + screen-space hue-shifting heatmap
##   - "micro":    barycentric wireframe + dFdx/dFdy screen-space triangle area (< 2x2 px = RED)

var _mode: String = "off"
var _saved_entries: Array[Dictionary] = []
var _bary_mesh_cache: Dictionary = {} # int(mesh_rid_id) -> ArrayMesh
var _overdraw_mat: ShaderMaterial = null
var _micro_mat: ShaderMaterial = null
var _heatmap_layer: CanvasLayer = null
var _saved_env: Environment = null
var _saved_bg_mode: int = 0
var _saved_bg_col := Color.BLACK


func get_mode() -> String:
	return _mode


func toggle_mode(target: String, scene_root: Node) -> String:
	if _mode == target or target == "off":
		_restore_all()
		_mode = "off"
		return _mode
	if _mode != "off":
		_restore_all()
	_mode = target
	_apply_mode(target, scene_root)
	return _mode


func _apply_mode(target: String, scene_root: Node) -> void:
	if scene_root == null:
		return
	_ensure_materials()
	_saved_entries.clear()

	var targets: Array[Node] = []
	var terrain := scene_root.get_node_or_null("terrain12x12")
	if terrain != null:
		_collect_mesh_nodes(terrain, targets)
	var fb := scene_root.get_node_or_null("FoliageBatches")
	if fb != null:
		_collect_mesh_nodes(fb, targets)
	var cg := scene_root.get_node_or_null("ClipmapGrass")
	if cg != null:
		_collect_mesh_nodes(cg, targets)

	if target == "overdraw":
		var vp := scene_root.get_viewport()
		if vp != null and vp.world_3d != null and vp.world_3d.environment != null:
			_saved_env = vp.world_3d.environment
			_saved_bg_mode = _saved_env.background_mode
			_saved_bg_col = _saved_env.background_color
			_saved_env.background_mode = Environment.BG_COLOR
			_saved_env.background_color = Color.BLACK
		for n in targets:
			if n is GeometryInstance3D:
				var gi := n as GeometryInstance3D
				_saved_entries.append({"node": gi, "mat": gi.material_override, "mesh": null})
				gi.material_override = _overdraw_mat
		_show_heatmap_layer(scene_root, true)
	elif target == "micro":
		for n in targets:
			if n is MultiMeshInstance3D:
				var mmi := n as MultiMeshInstance3D
				if mmi.multimesh == null or mmi.multimesh.mesh == null:
					continue
				var orig_mesh := mmi.multimesh.mesh
				var bary := _get_bary_mesh(orig_mesh)
				if bary != null:
					_saved_entries.append({"node": mmi, "mat": mmi.material_override, "mesh": orig_mesh})
					mmi.multimesh.mesh = bary
					mmi.material_override = _micro_mat
			elif n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.mesh == null:
					continue
				var orig_mesh := mi.mesh
				var bary := _get_bary_mesh(orig_mesh)
				if bary != null:
					_saved_entries.append({"node": mi, "mat": mi.material_override, "mesh": orig_mesh})
					mi.mesh = bary
					mi.material_override = _micro_mat


func _restore_all() -> void:
	_show_heatmap_layer(null, false)
	if _saved_env != null and is_instance_valid(_saved_env):
		_saved_env.background_mode = _saved_bg_mode as Environment.BGMode
		_saved_env.background_color = _saved_bg_col
		_saved_env = null
	for entry in _saved_entries:
		var n: Variant = entry.get("node")
		if not is_instance_valid(n):
			continue
		var mat: Material = entry.get("mat") as Material
		var orig_mesh: Mesh = entry.get("mesh") as Mesh
		if n is GeometryInstance3D:
			(n as GeometryInstance3D).material_override = mat
		if orig_mesh != null:
			if n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null:
				(n as MultiMeshInstance3D).multimesh.mesh = orig_mesh
			elif n is MeshInstance3D:
				(n as MeshInstance3D).mesh = orig_mesh
	_saved_entries.clear()


func _collect_mesh_nodes(root: Node, out: Array[Node]) -> void:
	for ch in root.get_children():
		if ch is MultiMeshInstance3D:
			var mmi := ch as MultiMeshInstance3D
			if mmi.visible and mmi.multimesh != null and mmi.multimesh.mesh != null:
				out.append(mmi)
		elif ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			if mi.visible and mi.mesh != null:
				out.append(mi)
		_collect_mesh_nodes(ch, out)


func _get_bary_mesh(src: Mesh) -> ArrayMesh:
	var key := src.get_instance_id()
	if _bary_mesh_cache.has(key):
		return _bary_mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bary_cols := [Color(1.0, 0.0, 0.0, 1.0), Color(0.0, 1.0, 0.0, 1.0), Color(0.0, 0.0, 1.0, 1.0)]
	var added := false

	for s_idx in src.get_surface_count():
		if src.surface_get_primitive_type(s_idx) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := src.surface_get_arrays(s_idx)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			for i in range(0, verts.size() - 2, 3):
				for k in 3:
					st.set_color(bary_cols[k])
					st.add_vertex(verts[i + k])
				added = true
		else:
			for i in range(0, indices.size() - 2, 3):
				for k in 3:
					st.set_color(bary_cols[k])
					st.add_vertex(verts[indices[i + k]])
				added = true

	if not added:
		return null
	var out := st.commit()
	_bary_mesh_cache[key] = out
	return out


func _show_heatmap_layer(scene_root: Node, enable: bool) -> void:
	if not enable:
		if _heatmap_layer != null and is_instance_valid(_heatmap_layer):
			_heatmap_layer.queue_free()
			_heatmap_layer = null
		return
	if _heatmap_layer != null and is_instance_valid(_heatmap_layer):
		return

	_heatmap_layer = CanvasLayer.new()
	_heatmap_layer.name = "_OverdrawHeatmapLayer"
	_heatmap_layer.layer = 50

	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
void fragment() {
	float hits = texture(screen_tex, SCREEN_UV).r * 32.0;
	if (hits < 0.25) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.85);
	} else {
		float t = clamp((hits - 1.0) / 11.0, 0.0, 1.0);
		vec3 c;
		if (t < 0.25) {
			c = mix(vec3(0.05, 0.25, 0.90), vec3(0.0, 0.88, 0.92), t / 0.25);
		} else if (t < 0.50) {
			c = mix(vec3(0.0, 0.88, 0.92), vec3(0.15, 0.94, 0.20), (t - 0.25) / 0.25);
		} else if (t < 0.75) {
			c = mix(vec3(0.15, 0.94, 0.20), vec3(1.0, 0.82, 0.08), (t - 0.50) / 0.25);
		} else {
			c = mix(vec3(1.0, 0.82, 0.08), vec3(1.0, 0.08, 0.55), (t - 0.75) / 0.25);
		}
		COLOR = vec4(c, 0.92);
	}
}"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	rect.material = mat
	_heatmap_layer.add_child(rect)
	scene_root.add_child(_heatmap_layer)


func _ensure_materials() -> void:
	if _overdraw_mat == null:
		var sh_od := Shader.new()
		sh_od.code = """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;
void fragment() {
	ALBEDO = vec3(0.03125, 0.0, 0.0);
}"""
		_overdraw_mat = ShaderMaterial.new()
		_overdraw_mat.shader = sh_od

	if _micro_mat == null:
		var sh_mi := Shader.new()
		sh_mi.code = """shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
varying vec3 v_bary;
void vertex() {
	v_bary = COLOR.rgb;
}
void fragment() {
	vec2 dx = dFdx(v_bary.rg);
	vec2 dy = dFdy(v_bary.rg);
	float jac = abs(dx.x * dy.y - dx.y * dy.x);
	float tri_area_px = 0.5 / max(jac, 0.000001);
	vec3 fw = max(fwidth(v_bary), vec3(0.0001));
	vec3 edge_d = smoothstep(vec3(0.0), fw * 1.35, v_bary);
	float edge = 1.0 - min(edge_d.x, min(edge_d.y, edge_d.z));

	vec3 fill_col;
	if (tri_area_px <= 4.0) {
		fill_col = vec3(1.0, 0.06, 0.04); // < 2x2 pixels: RED
	} else if (tri_area_px <= 16.0) {
		fill_col = mix(vec3(1.0, 0.65, 0.05), vec3(0.12, 0.55, 0.20), (tri_area_px - 4.0) / 12.0);
	} else {
		fill_col = vec3(0.05, 0.12, 0.08);
	}
	vec3 wire_col = (tri_area_px <= 4.0) ? vec3(1.0, 0.35, 0.30) : vec3(0.20, 0.95, 0.45);
	ALBEDO = mix(fill_col, wire_col, edge);
}"""
		_micro_mat = ShaderMaterial.new()
		_micro_mat.shader = sh_mi
