extends CanvasLayer
## Cozy woodland Mobile Performance & Debug Monitor.
## Tracks FPS, Triangles, Draw Calls, VRAM, and Shadow passes with configurable budgets.

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")

const BUDGET_TRIANGLES: int = 15000
const BUDGET_DRAW_CALLS: int = 50
const BUDGET_VRAM_MB: float = 150.0
const BUDGET_SHADOW_PASSES: int = 1

var panel: PanelContainer
var label_fps: Label
var label_stats: Label
var update_timer: float = 0.0
const UPDATE_INTERVAL: float = 0.25

var show_detailed_stats: bool = true
var _last_tier: int = -1

const RING_CAP: int = 120
var _samples := PackedFloat32Array()
var _sorted_tmp := PackedFloat32Array()
var _sample_head: int = 0
var _sample_count: int = 0
var _win_max_ms: float = 0.0
var _last_frame_ms: float = 16.6
var _cpu_process_ms: float = 0.0
var _physics_process_ms: float = 0.0


func _ready() -> void:
	layer = 128
	_samples.resize(RING_CAP)

	var ui_root := Control.new()
	ui_root.name = "FpsRoot"
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(ui_root)

	panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	ui_root.add_child(panel)

	# Anchor strictly to Top-Right edge beside the Settings gear, growing leftward cleanly
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_END
	panel.offset_left = -74.0
	panel.offset_top = 14.0
	panel.offset_right = -74.0
	panel.offset_bottom = 14.0

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)

	label_fps = Label.new()
	label_fps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label_fps.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	CozyThemeScript.apply_font(label_fps, true, 13, CozyThemeScript.ACCENT_PINE, false)
	label_fps.text = "-- FPS"
	vbox.add_child(label_fps)

	label_stats = Label.new()
	label_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	CozyThemeScript.apply_font(label_stats, true, 11, CozyThemeScript.TEXT_CREAM, false)
	label_stats.text = "Loading metrics..."
	vbox.add_child(label_stats)
	
	toggleStatsDisplay()


func toggleStatsDisplay() -> void:
	show_detailed_stats = not show_detailed_stats
	label_stats.visible = show_detailed_stats
	panel.size = Vector2.ZERO
	panel.offset_right = -74.0


func _unhandled_input(event: InputEvent) -> void:
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1):
		toggleStatsDisplay()


func _process(delta: float) -> void:
	# delta is the full frame interval: it includes V-Sync / FPS-cap waiting.
	# Keep it for delivered FPS and 1% low, but do NOT call it CPU/GPU render time.
	var frame_interval_ms := clampf(delta * 1000.0, 0.1, 1000.0)
	_last_frame_ms = frame_interval_ms
	_win_max_ms = maxf(_win_max_ms, frame_interval_ms)
	_samples[_sample_head] = frame_interval_ms

	# Godot's engine CPU processing-time monitor (seconds -> milliseconds).
	# This is CPU-side engine work, not GPU execution time and not CPU utilisation %.
	_cpu_process_ms = float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
	_physics_process_ms = float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	_sample_head = (_sample_head + 1) % RING_CAP
	if _sample_count < RING_CAP:
		_sample_count += 1

	update_timer += delta
	if update_timer < UPDATE_INTERVAL:
		return
	update_timer = 0.0

	var fps: int = int(Engine.get_frames_per_second())
	var n := _sample_count
	var low1_fps := fps
	if n > 0:
		if _sorted_tmp.size() != n:
			_sorted_tmp.resize(n)
		for i in n:
			_sorted_tmp[i] = _samples[i]
		_sorted_tmp.sort()
		var p99_idx := clampi(int(ceilf(float(n) * 0.99)) - 1, 0, n - 1)
		var p99_ms := maxf(_sorted_tmp[p99_idx], 0.1)
		low1_fps = int(roundf(1000.0 / p99_ms))

	var tier_fps := mini(fps, low1_fps + 10)
	var tier: int = 0 if tier_fps >= 55 else (1 if tier_fps >= 35 else 2)
	if tier != _last_tier:
		_last_tier = tier
		if tier == 0:
			label_fps.add_theme_color_override("font_color", CozyThemeScript.ACCENT_PINE)
		elif tier == 1:
			label_fps.add_theme_color_override("font_color", CozyThemeScript.ACCENT_HONEY)
		else:
			label_fps.add_theme_color_override("font_color", Color(0.98, 0.42, 0.36, 1.0))

	label_fps.text = "%d FPS" % fps
	_win_max_ms = 0.0

	if not show_detailed_stats:
		return

	var vp := get_viewport()
	var cam_triangles: int = 0
	var shadow_triangles: int = 0
	var shadow_draws: int = 0
	if vp:
		cam_triangles = vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		shadow_triangles = vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		shadow_draws = vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)

	var total_triangles: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	if cam_triangles == 0 and total_triangles > 0 and shadow_triangles == 0:
		cam_triangles = total_triangles

	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var vram_bytes: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	var vram_mb: float = vram_bytes / (1024.0 * 1024.0)

	var tri_status := "[OK]" if total_triangles <= BUDGET_TRIANGLES else "[OVER]"
	var dc_status := "[OK]" if draw_calls <= BUDGET_DRAW_CALLS else "[OVER]"
	var vram_status := "[OK]" if vram_mb <= BUDGET_VRAM_MB else "[OVER]"
	var shadow_status := "[OK]" if shadow_draws <= BUDGET_SHADOW_PASSES else "[INFO]"

	label_stats.text = (
		"Cam Tris: %s | Shadow: %s\n" % [_fmt_num(cam_triangles), _fmt_num(shadow_triangles)]
		+ "Total: %s / %s %s\n" % [_fmt_num(total_triangles), _fmt_num(BUDGET_TRIANGLES), tri_status]
		+ "Draws: %d / %d %s | Shadows: %d %s\n" % [draw_calls, BUDGET_DRAW_CALLS, dc_status, shadow_draws, shadow_status]
		+ "VRAM: %.1f / %.0f MB %s\n" % [vram_mb, BUDGET_VRAM_MB, vram_status]
		+ "CPU process: %.2fms | Physics: %.2fms\n" % [_cpu_process_ms, _physics_process_ms]
		+ "GPU time: N/A (needs device profiler) | GPU usage: N/A"
	)


func _fmt_num(n: int) -> String:
	if n < 0:
		return "-" + _fmt_num(-n)
	if n < 1000:
		return str(n)
	var parts := PackedStringArray()
	while n >= 1000:
		parts.append("%03d" % (n % 1000))
		n /= 1000
	parts.append(str(n))
	parts.reverse()
	return ",".join(parts)
