@tool
class_name BucketItem
extends Node3D
## Placeable, harvestable single-instance bucket with baked palette UVs,
## fill-level water disc visual, and PhysicsServer3D static collision (zero node bloat).
## States: 0 = Empty, 1 = Rainwater, 2 = Freshwater (Lake)

enum BucketState { EMPTY = 0, RAINWATER = 1, LAKEWATER = 2 }

const COLLECTABLE_MAT_PATH := "res://shaders/mat_collectable.tres"

# Exact swatch center UVs inside res://texture/models_color-pallete-real.png (256x128)
const UV_WOOD_STAVE := Vector2(100.0 / 256.0, 36.0 / 128.0) # Warm oak stave (#885f38)
const UV_WOOD_RIM := Vector2(116.0 / 256.0, 36.0 / 128.0)   # Honey wood rim (#d69d5b)
const UV_WOOD_DARK := Vector2(84.0 / 256.0, 100.0 / 128.0)   # Deep cedar interior (#73593d)
const UV_IRON_HOOP := Vector2(148.0 / 256.0, 36.0 / 128.0)  # Brushed iron hoop (#656363)

@export var state: BucketState = BucketState.EMPTY:
	set(val):
		state = val
		_update_water_visual()

@export_range(0.0, 100.0, 1.0) var fill_amount: float = 0.0:
	set(val):
		fill_amount = clampf(val, 0.0, 100.0)
		_update_water_visual()

@export var is_placed: bool = true:
	set(val):
		is_placed = val
		if not Engine.is_editor_hint() and is_inside_tree():
			if is_placed:
				_create_physics_body()
			else:
				clear_physics_body()

var net_id: String = ""
var _weather_manager: Node = null
var _water_surface: Node = null
var _accum: float = 0.0
var _body_mesh_inst: MeshInstance3D = null
var _water_mesh_inst: MeshInstance3D = null
var _water_mat: StandardMaterial3D = null
var _phys_body: RID = RID()
var _phys_shape: RID = RID()

static var _cached_world_bucket_mesh: ArrayMesh = null
static var _cached_world_water_mesh: ArrayMesh = null
static var _cached_hand_bucket_mesh: ArrayMesh = null
static var _cached_hand_water_mesh: ArrayMesh = null


func _ready() -> void:
	_ensure_visuals()
	_update_water_visual()
	if Engine.is_editor_hint():
		return
	add_to_group("placed_bucket")
	add_to_group("world_pickup")
	_weather_manager = get_tree().root.find_child("WeatherManager", true, false)
	_water_surface = get_tree().root.find_child("WaterSurface", true, false)
	if is_placed:
		_create_physics_body()


func _exit_tree() -> void:
	clear_physics_body()


func _ensure_visuals() -> void:
	_body_mesh_inst = get_node_or_null("MeshInstance3D") as MeshInstance3D
	if _body_mesh_inst == null:
		_body_mesh_inst = MeshInstance3D.new()
		_body_mesh_inst.name = "MeshInstance3D"
		add_child(_body_mesh_inst)
	_body_mesh_inst.mesh = get_world_bucket_mesh()
	if _body_mesh_inst.material_override == null:
		_body_mesh_inst.material_override = load(COLLECTABLE_MAT_PATH) as Material
	_body_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body_mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	_water_mesh_inst = get_node_or_null("WaterDisc") as MeshInstance3D
	if _water_mesh_inst == null:
		_water_mesh_inst = MeshInstance3D.new()
		_water_mesh_inst.name = "WaterDisc"
		add_child(_water_mesh_inst)
	_water_mesh_inst.mesh = get_world_water_mesh()
	if _water_mat == null:
		_water_mat = create_water_material()
	_water_mesh_inst.material_override = _water_mat
	_water_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_water_mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func _update_water_visual() -> void:
	if _water_mesh_inst == null:
		return
	var frac := clampf(fill_amount / 100.0, 0.0, 1.0)
	if state == BucketState.EMPTY or frac <= 0.01:
		_water_mesh_inst.visible = false
		return
	_water_mesh_inst.visible = true
	# Bucket inner floor = -0.27m, max fill just below rim = +0.27m; tapered wall radius 0.25..0.37m
	_water_mesh_inst.position = Vector3(0.0, lerpf(-0.22, 0.27, frac), 0.0)
	var r_scale := lerpf(0.73, 1.0, frac)
	_water_mesh_inst.scale = Vector3(r_scale, 1.0, r_scale)
	if _water_mat != null:
		_water_mat.albedo_color = Color(0.24, 0.68, 0.92, 0.88) if state == BucketState.LAKEWATER else Color(0.46, 0.74, 0.92, 0.84)


func _create_physics_body() -> void:
	clear_physics_body()
	var w3d := get_world_3d()
	if w3d == null or not w3d.space.is_valid():
		return
	_phys_shape = PhysicsServer3D.cylinder_shape_create()
	PhysicsServer3D.shape_set_data(_phys_shape, {"height": 0.72, "radius": 0.44})
	_phys_body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(_phys_body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(_phys_body, 1)
	PhysicsServer3D.body_set_collision_mask(_phys_body, 0)
	PhysicsServer3D.body_add_shape(_phys_body, _phys_shape, Transform3D.IDENTITY)
	PhysicsServer3D.body_set_state(_phys_body, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	PhysicsServer3D.body_set_space(_phys_body, w3d.space)


func sync_physics_transform() -> void:
	if _phys_body.is_valid():
		PhysicsServer3D.body_set_state(_phys_body, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)


func clear_physics_body() -> void:
	if _phys_body.is_valid():
		PhysicsServer3D.free_rid(_phys_body)
		_phys_body = RID()
	if _phys_shape.is_valid():
		PhysicsServer3D.free_rid(_phys_shape)
		_phys_shape = RID()


func get_physics_body_rid() -> RID:
	return _phys_body


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not is_placed:
		return

	_accum += delta
	if _accum < 0.65:
		return
	_accum = 0.0

	if fill_amount >= 100.0:
		return

	# Auto-fill if resting directly in shallow lake water / shoreline
	if _water_surface != null and _water_surface.has_method("get_water_depth_at"):
		var depth: float = float(_water_surface.call("get_water_depth_at", global_position))
		if depth >= 0.04:
			fill_from_lake()
			return

	# Rainwater harvesting: if outside and raining
	if _weather_manager != null:
		var rain: float = float(_weather_manager.get("rain_intensity")) if "rain_intensity" in _weather_manager else 0.0
		if rain > 0.15:
			var added := rain * 3.0
			fill_amount = clampf(fill_amount + added, 0.0, 100.0)
			if state == BucketState.EMPTY:
				state = BucketState.RAINWATER
			_update_water_visual()


func fill_from_lake() -> void:
	state = BucketState.LAKEWATER
	fill_amount = 100.0
	_update_water_visual()


func drink(player_node: Node) -> float:
	if fill_amount <= 5.0:
		return 0.0
	var drank: float = minf(fill_amount, 40.0)
	fill_amount = maxf(0.0, fill_amount - drank)
	if fill_amount <= 0.5:
		fill_amount = 0.0
		state = BucketState.EMPTY
	_update_water_visual()
	if player_node != null and player_node.has_method("add_water"):
		player_node.call("add_water", drank)
	return drank


func place_down_at(from_pos: Vector3, ray_dir: Vector3, exclude_rids: Array = []) -> bool:
	var w3d := get_world_3d()
	if w3d == null:
		return false
	var space := w3d.direct_space_state
	if space == null:
		return false
	var ex: Array = exclude_rids.duplicate()
	if _phys_body.is_valid() and not ex.has(_phys_body):
		ex.append(_phys_body)
	var query := PhysicsRayQueryParameters3D.create(from_pos, from_pos + ray_dir.normalized() * 6.0)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	query.collision_mask = 1
	if not ex.is_empty():
		query.exclude = ex
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit.get("position")
		var hit_norm: Vector3 = hit.get("normal", Vector3.UP)
		if hit_norm.y < 0.45:
			return false
		global_position = hit_pos + Vector3(0.0, 0.36, 0.0)
		var up_dir := hit_norm.lerp(Vector3.UP, 0.70).normalized()
		if up_dir.length_squared() > 0.01:
			global_basis = Basis(Quaternion(Vector3.UP, up_dir))
		is_placed = true
		visible = true
		_create_physics_body()
		_update_water_visual()
		return true
	return false


@rpc("any_peer", "call_local")
func sync_bucket_state(new_state: int, new_fill: float, new_pos: Vector3, placed: bool) -> void:
	state = new_state as BucketState
	fill_amount = new_fill
	global_position = new_pos
	is_placed = placed
	sync_physics_transform()
	_update_water_visual()


# ---------------------------------------------------------------------------
# Procedural Baked-UV Low-Poly Hollow Bucket & Water Disc Meshes
# ---------------------------------------------------------------------------
static func get_world_bucket_mesh() -> ArrayMesh:
	if _cached_world_bucket_mesh == null:
		_cached_world_bucket_mesh = create_bucket_mesh(1.0)
	return _cached_world_bucket_mesh


static func get_world_water_mesh() -> ArrayMesh:
	if _cached_world_water_mesh == null:
		_cached_world_water_mesh = create_water_disc_mesh(0.355)
	return _cached_world_water_mesh


static func get_hand_bucket_mesh() -> ArrayMesh:
	if _cached_hand_bucket_mesh == null:
		_cached_hand_bucket_mesh = create_bucket_mesh(0.34)
	return _cached_hand_bucket_mesh


static func get_hand_water_mesh() -> ArrayMesh:
	if _cached_hand_water_mesh == null:
		_cached_hand_water_mesh = create_water_disc_mesh(0.12)
	return _cached_hand_water_mesh


static func create_water_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.24, 0.68, 0.92, 0.88)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.20
	m.metallic = 0.05
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


static func create_bucket_mesh(s: float = 1.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 12
	var half_h: float = 0.36 * s
	var wall_t: float = 0.042 * s
	var bot_r: float = 0.31 * s
	var top_r: float = 0.42 * s
	var floor_y: float = -half_h + 0.055 * s
	var in_bot_r: float = bot_r - wall_t
	var in_top_r: float = top_r - wall_t

	# Outer wall vertical bands: bottom wood, lower iron hoop, mid wood, upper iron hoop, top rim collar
	var bands: Array = [
		[-half_h, -half_h + 0.11 * s, bot_r, lerpf(bot_r, top_r, 0.15), UV_WOOD_STAVE],
		[-half_h + 0.11 * s, -half_h + 0.175 * s, lerpf(bot_r, top_r, 0.15) + 0.008 * s, lerpf(bot_r, top_r, 0.24) + 0.008 * s, UV_IRON_HOOP],
		[-half_h + 0.175 * s, half_h - 0.175 * s, lerpf(bot_r, top_r, 0.24), lerpf(bot_r, top_r, 0.76), UV_WOOD_STAVE],
		[half_h - 0.175 * s, half_h - 0.105 * s, lerpf(bot_r, top_r, 0.76) + 0.008 * s, lerpf(bot_r, top_r, 0.855) + 0.008 * s, UV_IRON_HOOP],
		[half_h - 0.105 * s, half_h, lerpf(bot_r, top_r, 0.855), top_r, UV_WOOD_STAVE],
	]

	for band in bands:
		var y0: float = float(band[0])
		var y1: float = float(band[1])
		var r0: float = float(band[2])
		var r1: float = float(band[3])
		var uv_band: Vector2 = band[4] as Vector2
		_add_frustum_ring(st, segs, y0, y1, r0, r1, uv_band, false)

	# Inner hollow cavity wall (inward winding) + recessed bottom floor
	_add_frustum_ring(st, segs, floor_y, half_h, in_bot_r, in_top_r, UV_WOOD_DARK, true)
	_add_disc(st, segs, floor_y, in_bot_r, true, UV_WOOD_DARK)

	# Outer bottom underside disc
	_add_disc(st, segs, -half_h, bot_r, false, UV_WOOD_DARK)

	# Top flat wooden rim lip bridging inner top wall -> outer top wall (CW front-face facing +Y)
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var o0 := Vector3(c0 * top_r, half_h, s0 * top_r)
		var o1 := Vector3(c1 * top_r, half_h, s1 * top_r)
		var i0 := Vector3(c0 * in_top_r, half_h, s0 * in_top_r)
		var i1 := Vector3(c1 * in_top_r, half_h, s1 * in_top_r)
		for p in [o0, o1, i1, o0, i1, i0]:
			st.set_normal(Vector3.UP)
			st.set_uv(UV_WOOD_RIM)
			st.add_vertex(p)

	st.index()
	return st.commit()


static func create_water_disc_mesh(radius: float = 0.355) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_disc(st, 12, 0.0, radius, true, Vector2(0.5, 0.5))
	st.index()
	return st.commit()


static func _add_frustum_ring(st: SurfaceTool, segs: int, y0: float, y1: float, r0: float, r1: float, uv: Vector2, inward: bool) -> void:
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var ny := 0.14 if not inward else -0.14
		var n0 := Vector3(c0, ny, s0).normalized()
		var n1 := Vector3(c1, ny, s1).normalized()
		if inward:
			n0 = -n0
			n1 = -n1
		var p00 := Vector3(c0 * r0, y0, s0 * r0)
		var p10 := Vector3(c1 * r0, y0, s1 * r0)
		var p11 := Vector3(c1 * r1, y1, s1 * r1)
		var p01 := Vector3(c0 * r1, y1, s0 * r1)
		# Godot 4 front faces use CW winding: outer wall [p00, p10, p11, p00, p11, p01]
		var verts := [p00, p10, p11, p00, p11, p01] if not inward else [p00, p11, p10, p00, p01, p11]
		var norms := [n0, n1, n1, n0, n1, n0] if not inward else [n0, n1, n1, n0, n0, n1]
		for k in 6:
			st.set_normal(norms[k])
			st.set_uv(uv)
			st.add_vertex(verts[k])


static func _add_disc(st: SurfaceTool, segs: int, y: float, r: float, facing_up: bool, uv: Vector2) -> void:
	var n := Vector3.UP if facing_up else Vector3.DOWN
	var center := Vector3(0.0, y, 0.0)
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var p0 := Vector3(cos(a0) * r, y, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, y, sin(a1) * r)
		var tri := [center, p0, p1] if facing_up else [center, p1, p0]
		for v in tri:
			st.set_normal(n)
			st.set_uv(uv)
			st.add_vertex(v)
