@tool
class_name WaterSurface
extends Node3D
## Zero-overhead chunked lake water surface generator + fast runtime depth query.
## Builds static chunk-aligned meshes at y = water_level only where terrain dips below
## water_level + shore_padding, encoding exact water depth into UV2.x so water.gdshader
## computes shoreline feathering, foam, Beer-Lambert absorption, and sky reflections in 1 pass.

const WATER_SHADER_PATH := "res://shaders/water.gdshader"
const CELL_SIZE := 4.0

@export var terrain_parent: Node3D
@export var chunk_prefix: String = "Chunk_"
@export var water_level: float = 0.0
@export var tile_size: float = 24.0
@export_range(0.5, 4.0, 0.25) var sample_step: float = 1.0
@export_range(0.05, 1.5, 0.05) var shore_padding: float = 0.45
@export var visibility_range_end: float = 72.0
@export var visibility_range_margin: float = 6.0
@export var water_material: Material

@export var rebuild_water_action: bool = false:
	set(val):
		if val:
			rebuild_water()
		rebuild_water_action = false

# Spatial hash of low-lying terrain triangles: Vector2i -> Array[int] (triangle indices)
var _tri_verts: PackedVector3Array = PackedVector3Array()
var _cell_map: Dictionary = {}
var _index_ready: bool = false
var _water_aabbs: Array[AABB] = []
var _has_built_bounds: bool = false
var _terrain_min_xz: Vector2 = Vector2(-96.0, -96.0)
var _terrain_max_xz: Vector2 = Vector2(160.0, 160.0)


func _ready() -> void:
	add_to_group("water_surface")
	if not Engine.is_editor_hint():
		_ensure_index()
		_collect_existing_water_aabbs()


func rebuild_water() -> int:
	_clear_water_meshes()
	_index_ready = false
	_ensure_index()
	if _tri_verts.is_empty():
		push_warning("WaterSurface: no low-lying terrain chunks found under Terrain Parent.")
		return 0

	var mat := _get_or_create_material()
	var t_sz := maxf(tile_size, 8.0)
	var min_gx := floori(_terrain_min_xz.x / t_sz)
	var max_gx := floori((_terrain_max_xz.x - 0.01) / t_sz)
	var min_gz := floori(_terrain_min_xz.y / t_sz)
	var max_gz := floori((_terrain_max_xz.y - 0.01) / t_sz)
	var built := 0

	for gz in range(min_gz, max_gz + 1):
		for gx in range(min_gx, max_gx + 1):
			var x0 := maxf(float(gx) * t_sz, _terrain_min_xz.x)
			var x1 := minf(float(gx + 1) * t_sz, _terrain_max_xz.x)
			var z0 := maxf(float(gz) * t_sz, _terrain_min_xz.y)
			var z1 := minf(float(gz + 1) * t_sz, _terrain_max_xz.y)
			if x1 - x0 < 0.5 or z1 - z0 < 0.5:
				continue

			var tile_aabb := AABB(Vector3(x0, water_level - 1.0, z0), Vector3(x1 - x0, 2.0, z1 - z0))
			var mesh := _build_tile_water_mesh(tile_aabb)
			if mesh == null:
				continue

			var cx := (x0 + x1) * 0.5
			var cz := (z0 + z1) * 0.5
			var mi := MeshInstance3D.new()
			mi.name = "Water_%d_%d" % [gx, gz]
			mi.position = Vector3(cx, water_level, cz)
			mi.mesh = mesh
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			mi.visibility_range_end = visibility_range_end
			mi.visibility_range_end_margin = visibility_range_margin
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			add_child(mi)
			_set_owner(mi)
			built += 1

	_collect_existing_water_aabbs()
	return built


func _get_or_create_material() -> Material:
	if water_material != null:
		return water_material
	var sh := load(WATER_SHADER_PATH) as Shader
	var sm := ShaderMaterial.new()
	if sh != null:
		sm.shader = sh
	water_material = sm
	return sm


func _build_tile_water_mesh(tile_aabb: AABB) -> ArrayMesh:
	var min_x: float = tile_aabb.position.x
	var min_z: float = tile_aabb.position.z
	var size_x: float = maxf(tile_aabb.size.x, 1.0)
	var size_z: float = maxf(tile_aabb.size.z, 1.0)
	var cx: float = min_x + size_x * 0.5
	var cz: float = min_z + size_z * 0.5

	var nx: int = clampi(roundi(size_x / maxf(sample_step, 0.5)), 4, 48)
	var nz: int = clampi(roundi(size_z / maxf(sample_step, 0.5)), 4, 48)
	var dx: float = size_x / float(nx)
	var dz: float = size_z / float(nz)

	var stride: int = nx + 1
	var depths := PackedFloat32Array()
	depths.resize((nx + 1) * (nz + 1))

	var any_wet: bool = false
	for iz in range(nz + 1):
		var wz: float = min_z + dz * float(iz)
		var qz: float = clampf(wz, _terrain_min_xz.y + 0.004, _terrain_max_xz.y - 0.004)
		for ix in range(nx + 1):
			var wx: float = min_x + dx * float(ix)
			var qx: float = clampf(wx, _terrain_min_xz.x + 0.004, _terrain_max_xz.x - 0.004)
			var gy: float = get_terrain_height_at(qx, qz, water_level + 4.0)
			var d: float = water_level - gy
			depths[iz * stride + ix] = d
			if d > 0.01:
				any_wet = true

	if not any_wet:
		return null

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri_count: int = 0

	for iz in range(nz):
		var z0: float = (min_z + dz * float(iz)) - cz
		var z1: float = (min_z + dz * float(iz + 1)) - cz
		for ix in range(nx):
			var d00: float = depths[iz * stride + ix]
			var d10: float = depths[iz * stride + ix + 1]
			var d01: float = depths[(iz + 1) * stride + ix]
			var d11: float = depths[(iz + 1) * stride + ix + 1]
			if maxf(maxf(d00, d10), maxf(d01, d11)) <= 0.001 and minf(minf(d00, d10), minf(d01, d11)) <= -shore_padding:
				continue
			if maxf(maxf(d00, d10), maxf(d01, d11)) <= -shore_padding:
				continue

			var x0: float = (min_x + dx * float(ix)) - cx
			var x1: float = (min_x + dx * float(ix + 1)) - cx
			var p00 := Vector3(x0, 0.0, z0)
			var p10 := Vector3(x1, 0.0, z0)
			var p01 := Vector3(x0, 0.0, z1)
			var p11 := Vector3(x1, 0.0, z1)

			var uv00 := Vector2(float(ix) / float(nx), float(iz) / float(nz))
			var uv10 := Vector2(float(ix + 1) / float(nx), float(iz) / float(nz))
			var uv01 := Vector2(float(ix) / float(nx), float(iz + 1) / float(nz))
			var uv11 := Vector2(float(ix + 1) / float(nx), float(iz + 1) / float(nz))

			_emit_vert(st, p00, uv00, d00)
			_emit_vert(st, p10, uv10, d10)
			_emit_vert(st, p11, uv11, d11)

			_emit_vert(st, p00, uv00, d00)
			_emit_vert(st, p11, uv11, d11)
			_emit_vert(st, p01, uv01, d01)
			tri_count += 2

	if tri_count == 0:
		return null
	return st.commit()


func _emit_vert(st: SurfaceTool, pos: Vector3, uv: Vector2, depth: float) -> void:
	st.set_normal(Vector3.UP)
	st.set_uv(uv)
	st.set_uv2(Vector2(depth, 0.0))
	st.add_vertex(pos)


# ---------------------------------------------------------------------------
# Fast Runtime & Tool Height / Depth Queries
# ---------------------------------------------------------------------------
func _ensure_index() -> void:
	if _index_ready:
		return
	_index_ready = true
	_tri_verts.clear()
	_cell_map.clear()

	if terrain_parent == null and get_parent() != null:
		terrain_parent = get_parent().get_node_or_null("terrain12x12") as Node3D

	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF

	for chunk in _collect_chunks():
		if chunk.mesh == null or chunk.mesh.get_surface_count() == 0:
			continue
		var xf := _chunk_relative_xform(chunk)
		var world_aabb := xf * chunk.get_aabb()
		min_x = minf(min_x, world_aabb.position.x)
		max_x = maxf(max_x, world_aabb.end.x)
		min_z = minf(min_z, world_aabb.position.z)
		max_z = maxf(max_z, world_aabb.end.z)
		# Index chunks that dip near or below water_level (+4m bank buffer for smooth shorelines & queries)
		if world_aabb.position.y > water_level + 4.0:
			continue

		var arrays := chunk.mesh.surface_get_arrays(0)
		if arrays.is_empty():
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var use_idx: bool = not indices.is_empty()
		var tri_total: int = (indices.size() if use_idx else verts.size()) / 3

		for t in tri_total:
			var i0: int = indices[t * 3] if use_idx else (t * 3)
			var i1: int = indices[t * 3 + 1] if use_idx else (t * 3 + 1)
			var i2: int = indices[t * 3 + 2] if use_idx else (t * 3 + 2)
			var a: Vector3 = xf * verts[i0]
			var b: Vector3 = xf * verts[i1]
			var c: Vector3 = xf * verts[i2]

			var tri_idx: int = _tri_verts.size() / 3
			_tri_verts.append(a)
			_tri_verts.append(b)
			_tri_verts.append(c)

			var min_cx: int = floori(minf(a.x, minf(b.x, c.x)) / CELL_SIZE)
			var max_cx: int = floori(maxf(a.x, maxf(b.x, c.x)) / CELL_SIZE)
			var min_cz: int = floori(minf(a.z, minf(b.z, c.z)) / CELL_SIZE)
			var max_cz: int = floori(maxf(a.z, maxf(b.z, c.z)) / CELL_SIZE)
			for cz in range(min_cz, max_cz + 1):
				for cx in range(min_cx, max_cx + 1):
					var key := Vector2i(cx, cz)
					var arr: Array = _cell_map.get(key, [])
					arr.append(tri_idx)
					_cell_map[key] = arr

	if min_x < max_x and min_z < max_z:
		_terrain_min_xz = Vector2(min_x, min_z)
		_terrain_max_xz = Vector2(max_x, max_z)


func get_terrain_height_at(world_x: float, world_z: float, fallback_y: float = 100.0) -> float:
	_ensure_index()
	var key := Vector2i(floori(world_x / CELL_SIZE), floori(world_z / CELL_SIZE))
	if not _cell_map.has(key):
		return fallback_y

	var tris: Array = _cell_map[key]
	var best_y: float = fallback_y
	var found: bool = false

	for tri_idx_v in tris:
		var base: int = int(tri_idx_v) * 3
		var a: Vector3 = _tri_verts[base]
		var b: Vector3 = _tri_verts[base + 1]
		var c: Vector3 = _tri_verts[base + 2]

		var v0x: float = b.x - a.x
		var v0z: float = b.z - a.z
		var v1x: float = c.x - a.x
		var v1z: float = c.z - a.z
		var den: float = v0x * v1z - v1x * v0z
		if absf(den) < 1e-6:
			continue

		var v2x: float = world_x - a.x
		var v2z: float = world_z - a.z
		var inv_den: float = 1.0 / den
		var u: float = (v2x * v1z - v1x * v2z) * inv_den
		var v: float = (v0x * v2z - v2x * v0z) * inv_den
		var w: float = 1.0 - u - v
		if u >= -0.002 and v >= -0.002 and w >= -0.002:
			var hy: float = w * a.y + u * b.y + v * c.y
			if not found or hy > best_y:
				best_y = hy
				found = true

	return best_y


func get_water_depth_at(world_pos: Vector3) -> float:
	if not _is_near_water_aabb(world_pos.x, world_pos.z):
		return 0.0
	var gy: float = get_terrain_height_at(world_pos.x, world_pos.z, water_level + 10.0)
	if gy >= water_level:
		return 0.0
	return water_level - gy


func is_water_at(world_pos: Vector3, min_depth: float = 0.05) -> bool:
	return get_water_depth_at(world_pos) >= min_depth


func get_water_centers() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for child in get_children():
		if child is MeshInstance3D and child.name.begins_with("Water_"):
			var b := (child as MeshInstance3D).get_aabb()
			out.append((child as MeshInstance3D).global_transform * b.get_center())
	return out


func _collect_existing_water_aabbs() -> void:
	_water_aabbs.clear()
	for child in get_children():
		if child is MeshInstance3D and child.name.begins_with("Water_") and (child as MeshInstance3D).mesh != null:
			var mi := child as MeshInstance3D
			var b := Transform3D(Basis(), mi.position) * mi.get_aabb()
			_water_aabbs.append(b.grow(1.5))
	_has_built_bounds = not _water_aabbs.is_empty()


func _is_near_water_aabb(wx: float, wz: float) -> bool:
	if not _has_built_bounds:
		return true
	for b in _water_aabbs:
		if wx >= b.position.x and wx <= b.end.x and wz >= b.position.z and wz <= b.end.z:
			return true
	return false


func _collect_chunks() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if terrain_parent == null and get_parent() != null:
		terrain_parent = get_parent().get_node_or_null("terrain12x12") as Node3D
	if terrain_parent != null:
		_gather_chunks(terrain_parent, out)
	return out


func _gather_chunks(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and child.name.begins_with(chunk_prefix):
			out.append(child)
		elif child is Node3D and not child is MultiMeshInstance3D:
			_gather_chunks(child, out)


func _chunk_relative_xform(chunk: Node3D) -> Transform3D:
	if is_inside_tree() and chunk.is_inside_tree():
		return global_transform.affine_inverse() * chunk.global_transform
	if terrain_parent != null:
		return terrain_parent.transform * chunk.transform
	return chunk.transform


func _clear_water_meshes() -> void:
	for child in get_children():
		if child is MeshInstance3D and child.name.begins_with("Water_"):
			child.free()


func _set_owner(node: Node) -> void:
	if Engine.is_editor_hint():
		var root := get_tree().edited_scene_root
		if root:
			node.owner = root

