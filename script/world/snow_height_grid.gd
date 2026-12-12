@tool
class_name SnowHeightGrid
extends Resource
## Compact 2D baked terrain height & surface-normal-Y grid for O(1) runtime
## queries by ClipmapSnow and baking tools (zero runtime physics raycasts).

@export var bounds_min: Vector2 = Vector2(-160.0, -160.0)
@export var bounds_size: Vector2 = Vector2(384.0, 384.0)
@export var grid_w: int = 385
@export var grid_h: int = 385
@export var heights: PackedFloat32Array = PackedFloat32Array()
@export var normals_y: PackedFloat32Array = PackedFloat32Array()


func sample_height(wx: float, wz: float) -> float:
	if heights.is_empty() or grid_w < 2 or grid_h < 2:
		return 0.0
	var fx: float = clampf((wx - bounds_min.x) / maxf(bounds_size.x, 1.0) * float(grid_w - 1), 0.0, float(grid_w - 1))
	var fz: float = clampf((wz - bounds_min.y) / maxf(bounds_size.y, 1.0) * float(grid_h - 1), 0.0, float(grid_h - 1))
	var x0: int = clampi(floori(fx), 0, grid_w - 2)
	var z0: int = clampi(floori(fz), 0, grid_h - 2)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var i00: int = z0 * grid_w + x0
	var i10: int = i00 + 1
	var i01: int = i00 + grid_w
	var i11: int = i01 + 1
	var h0: float = lerpf(heights[i00], heights[i10], tx)
	var h1: float = lerpf(heights[i01], heights[i11], tx)
	return lerpf(h0, h1, tz)


func sample_ny(wx: float, wz: float) -> float:
	if normals_y.is_empty() or grid_w < 2 or grid_h < 2:
		return 1.0
	var fx: float = clampf((wx - bounds_min.x) / maxf(bounds_size.x, 1.0) * float(grid_w - 1), 0.0, float(grid_w - 1))
	var fz: float = clampf((wz - bounds_min.y) / maxf(bounds_size.y, 1.0) * float(grid_h - 1), 0.0, float(grid_h - 1))
	var x0: int = clampi(floori(fx), 0, grid_w - 2)
	var z0: int = clampi(floori(fz), 0, grid_h - 2)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var i00: int = z0 * grid_w + x0
	var i10: int = i00 + 1
	var i01: int = i00 + grid_w
	var i11: int = i01 + 1
	var n0: float = lerpf(normals_y[i00], normals_y[i10], tx)
	var n1: float = lerpf(normals_y[i01], normals_y[i11], tx)
	return lerpf(n0, n1, tz)
