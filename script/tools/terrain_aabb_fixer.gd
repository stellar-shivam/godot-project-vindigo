@tool
class_name TerrainAABBFixer
extends Node3D
## Puts a tight, correct culling box (custom_aabb) on every terrain chunk.
##
## Attach this to the node that holds your chunks (Terrain6x6). You do NOT need to know the
## chunk size or height: the box is measured from the real vertices of each chunk's mesh,
## in the chunk's own local space, so it follows wherever the chunk is placed.
##
## NOTE: overlapping chunk boxes are NOT a bug. If 'fix' reports that 0 meshes had a wrong
## box, Godot's automatic boxes were already exact and you can simply use reset_chunk_aabbs.
##
## Buttons:
##   fix_chunk_aabbs   - measure every chunk and apply the box
##   reset_chunk_aabbs - remove custom boxes (back to Godot's automatic ones)
##   check_overlaps    - report chunks whose boxes overlap each other (changes nothing)
##
## Save the scene (Ctrl+S) afterwards. There is no undo for these buttons.

## Only MeshInstance3D nodes whose name starts with this are processed. Empty = every MeshInstance3D.
@export var chunk_prefix: String = "Chunk_"
## Extra room added on every side so edges never get culled early. 0.25 m is plenty.
@export var padding: float = 0.25
## Overlap smaller than this (metres, horizontally) is ignored by check_overlaps.
## Neighbouring chunks overlap by about 2 x padding, which is harmless.
@export var overlap_tolerance: float = 0.6
## Print one line per chunk.
@export var verbose: bool = false

@export_category("Actions")
@export var fix_chunk_aabbs: bool = false:
	set(val):
		if val:
			_fix_aabbs()
		fix_chunk_aabbs = false

@export var reset_chunk_aabbs: bool = false:
	set(val):
		if val:
			_reset_aabbs()
		reset_chunk_aabbs = false

@export var check_overlaps: bool = false:
	set(val):
		if val:
			_check_overlaps()
		check_overlaps = false

# Scratch values used while measuring one mesh.
var _min: Vector3 = Vector3.ZERO
var _max: Vector3 = Vector3.ZERO
var _found: bool = false


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------
func _fix_aabbs() -> void:
	if not is_inside_tree():
		return
	var chunks := _collect_chunks()
	if chunks.is_empty():
		push_warning("TerrainAABBFixer: no MeshInstance3D named '%s*' found under this node." % chunk_prefix)
		return

	var fixed := 0
	var skipped := 0
	var was_wrong := 0
	var widths: Array[float] = []
	var depths: Array[float] = []
	var heights: Array[float] = []

	for chunk in chunks:
		if chunk.mesh == null:
			push_warning("TerrainAABBFixer: '%s' has no mesh, skipped." % chunk.name)
			skipped += 1
			continue

		var box := _measure_mesh(chunk.mesh)
		if not _found:
			push_warning("TerrainAABBFixer: '%s' has no usable vertices, skipped." % chunk.name)
			skipped += 1
			continue

		# Compare with what the mesh itself claims, to show how broken it was.
		var claimed := chunk.mesh.get_aabb()
		var off_by := maxf(
			(claimed.position - box.position).length(),
			(claimed.size - box.size).length())
		if off_by > 0.5:
			was_wrong += 1

		chunk.custom_aabb = box.grow(maxf(padding, 0.0))
		fixed += 1
		widths.append(box.size.x)
		depths.append(box.size.z)
		heights.append(box.size.y)

		if verbose:
			print("  %s: size %s, local origin %s (mesh claimed size %s)" % [
				chunk.name, _fmt(box.size), _fmt(box.position), _fmt(claimed.size)])

	_mark_scene_dirty()

	print("TerrainAABBFixer: fixed %d chunks (%d skipped)." % [fixed, skipped])
	if fixed > 0:
		print("  Detected typical chunk size: %.1f x %.1f m, height of terrain inside a chunk: %.1f m (median)." % [
			_median(widths), _median(depths), _median(heights)])
		print("  %d of %d meshes had a wrong built-in bounding box before this fix." % [was_wrong, fixed])
		print("  Save the scene (Ctrl+S). Run 'check_overlaps' to verify.")


func _reset_aabbs() -> void:
	var count := 0
	for chunk in _collect_chunks():
		chunk.custom_aabb = AABB()
		count += 1
	_mark_scene_dirty()
	print("TerrainAABBFixer: removed custom boxes from %d chunks." % count)


func _check_overlaps() -> void:
	var chunks := _collect_chunks()
	var boxes: Array[AABB] = []
	var names: Array[String] = []
	for chunk in chunks:
		# get_aabb() returns custom_aabb when set, otherwise the mesh box: exactly what culling uses.
		boxes.append(chunk.global_transform * chunk.get_aabb())
		names.append(str(chunk.name))

	var bad := 0
	var worst := 0.0
	var worst_pair := ""
	for i in boxes.size():
		for j in range(i + 1, boxes.size()):
			var inter := boxes[i].intersection(boxes[j])
			if inter.size.x > overlap_tolerance and inter.size.z > overlap_tolerance:
				bad += 1
				var amount := minf(inter.size.x, inter.size.z)
				if amount > worst:
					worst = amount
					worst_pair = "%s <-> %s" % [names[i], names[j]]
				if bad <= 10:
					print("  overlap: %s <-> %s  (%.2f x %.2f m)" % [names[i], names[j], inter.size.x, inter.size.z])

	if bad == 0:
		print("TerrainAABBFixer: no harmful overlaps between %d chunks. Culling boxes are clean." % boxes.size())
	else:
		print("TerrainAABBFixer: %d pairs of chunk boxes overlap. Largest: %s (%.2f m)." % [bad, worst_pair, worst])
		print("  This is normal and harmless when a terrain was cut into chunks using whole triangles:")
		print("  big triangles stick out past their cell, so their boxes overlap while the geometry does not.")
		print("  Godot culls every chunk on its own, so overlapping boxes cost nothing.")


# ---------------------------------------------------------------------------
# Measuring
# ---------------------------------------------------------------------------
## Exact local-space bounds of the geometry that is actually drawn.
## Ignores vertices that no triangle uses and zero-area triangles, which are the usual reason
## a generated mesh gets a bounding box stretched towards the world origin.
## Sets _found to false if nothing usable exists.
func _measure_mesh(mesh: Mesh) -> AABB:
	_found = false
	_min = Vector3(INF, INF, INF)
	_max = Vector3(-INF, -INF, -INF)

	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var raw_verts: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not raw_verts is PackedVector3Array:
			continue
		var verts: PackedVector3Array = raw_verts
		if verts.is_empty():
			continue

		var is_triangles := true
		if mesh is ArrayMesh:
			is_triangles = (mesh as ArrayMesh).surface_get_primitive_type(s) == Mesh.PRIMITIVE_TRIANGLES

		var indices := PackedInt32Array()
		if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			indices = arrays[Mesh.ARRAY_INDEX]

		if indices.is_empty():
			# Not indexed: every vertex is used.
			if is_triangles:
				var i := 0
				while i + 2 < verts.size():
					_add_triangle(verts[i], verts[i + 1], verts[i + 2])
					i += 3
			else:
				for p in verts:
					_add_point(p)
		else:
			var n := verts.size()
			if is_triangles:
				var i := 0
				while i + 2 < indices.size():
					var ia := indices[i]
					var ib := indices[i + 1]
					var ic := indices[i + 2]
					i += 3
					if ia < 0 or ib < 0 or ic < 0 or ia >= n or ib >= n or ic >= n:
						continue
					_add_triangle(verts[ia], verts[ib], verts[ic])
			else:
				for index in indices:
					if index >= 0 and index < n:
						_add_point(verts[index])

	if not _found:
		return AABB()
	return AABB(_min, _max - _min)


func _add_point(p: Vector3) -> void:
	_min = _min.min(p)
	_max = _max.max(p)
	_found = true


func _add_triangle(a: Vector3, b: Vector3, c: Vector3) -> void:
	if (b - a).cross(c - a).length_squared() < 0.0000001:
		return # zero-area triangle: draws nothing, must not stretch the box
	_add_point(a)
	_add_point(b)
	_add_point(c)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
func _collect_chunks() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	_gather_chunks(self, out)
	return out


func _gather_chunks(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			if chunk_prefix == "" or child.name.begins_with(chunk_prefix):
				out.append(child)
			# Never look inside a chunk (its children are colliders, grass and trees).
		elif child is Node3D:
			_gather_chunks(child, out)


func _median(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _fmt(v: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [v.x, v.y, v.z]


## Tool scripts changing properties do not always flag the scene as modified.
## EditorInterface is looked up by name so this script still compiles in exported games.
func _mark_scene_dirty() -> void:
	if Engine.is_editor_hint() and Engine.has_singleton("EditorInterface"):
		var editor: Object = Engine.get_singleton("EditorInterface")
		if editor.has_method("mark_scene_as_unsaved"):
			editor.call("mark_scene_as_unsaved")
