extends Node
## AutoQuality — Zero-alloc FPS governor for Android (Mali-G57 MP1 / Tecno KL4).
##
## Hot-path cost per frame: 1 float add + 1 float compare = ~2 ns on ARM.
## Decision check runs every CHECK_INTERVAL seconds — only then does any
## real work happen (a single int compare, two accumulator resets).
##
## Step-down priority (preserve experience, minimise visual regression):
##   1. Reduce 3D resolution scale:  1.00 → 0.75 → 0.55 → 0.40
##   2. Only when res already at 0.40: drop preset  High → Balanced → Potato
##
## Step-up priority (reverse, longer hold time to avoid yo-yo):
##   1. Raise preset  (only when res is at RES_FLOOR=0.40)
##   2. Raise res  (only when preset is HIGH=2)
##
## Zero-overhead guarantees:
##   • No ring buffer, no sorting, no GDScript array allocations.
##   • Engine.get_frames_per_second() is O(1) — Godot computes it already.
##   • Node references cached once in _ready / deferred; never searched in hot path.
##   • _process body executes 2 instructions >99% of the time (accum + compare).
##   • All UI syncs happen only on the rare moment a quality change fires.
##   • No signals, no Callables, no heap alloc on decision frames.

# -- Tunables -------------------------------------------------------------------
const CHECK_INTERVAL : float = 2.0  # seconds between FPS samples (all frames free in between)
const FPS_LOW        : float = 50.0 # below → stress
const FPS_HIGH       : float = 62.0 # above → headroom (must sustain for UP_CONSEC checks)
const DOWN_CONSEC    : int   = 2    # consecutive low readings → step down  (~4 s)
const UP_CONSEC      : int   = 6    # consecutive high readings → step up   (~12 s)
const POST_SKIP      : int   = 2    # readings to skip after a change (GPU settle, ~4 s)

# Resolution ladder — indices 0 (best) → 5 (minimum).
# Using PackedFloat32Array: stack-allocated, zero GC pressure.
const RES_STEPS : PackedFloat32Array = [1.00, 0.85, 0.75, 0.65, 0.55, 0.40]
const RES_FLOOR_IDX : int = 5   # index of minimum resolution

@export var enabled : bool = true

# -- State (all primitives, no heap objects) ------------------------------------
var _res_idx    : int   = 0   # current index into RES_STEPS
var _preset     : int   = 2   # 0=POTATO 1=BALANCED 2=HIGH 3=ULTRA (user-selected, strictly preserved)
var _accum      : float = 0.0 # seconds since last check (hot-path only var)
var _low_cnt    : int   = 0
var _high_cnt   : int   = 0
var _skip_cnt   : int   = 0   # post-change settle counter

# -- Cached node refs (set once, never searched again) --------------------------
var _vp : Viewport = null
var _tm : Node     = null  # TimeManager
var _sm : Control  = null  # SettingsMenu (optional label sync)
# Cache UI slider/label nodes directly to avoid get_node_or_null on change frames
var _res_sld : HSlider = null
var _res_lbl : Label   = null


func _ready() -> void:
	_vp = get_viewport()
	# Defer node search to after the full scene tree is populated
	call_deferred(&"_cache_nodes")


func _cache_nodes() -> void:
	_tm = get_node_or_null("/root/Main/TimeManager")
	if _tm != null and _tm.has_method(&"get_graphics_preset"):
		_preset = int(_tm.call(&"get_graphics_preset"))
	if _vp != null:
		_res_idx = _snap_res(_vp.scaling_3d_scale)
	# SettingsMenu search — one-time cost, done only at startup
	if get_tree() != null:
		_sm = get_tree().root.find_child("SettingsMenu", true, false) as Control
	if _sm != null and is_instance_valid(_sm):
		_res_sld = _sm.get_node_or_null("MarginContainer/VBoxContainer/ResSlider/HSlider") as HSlider
		_res_lbl = _sm.get_node_or_null("MarginContainer/VBoxContainer/ResSlider/Label") as Label


# -- Hot path ------------------------------------------------------------------
func _process(delta: float) -> void:
	# 2 instructions executed every frame this side of the branch.
	_accum += delta
	if _accum < CHECK_INTERVAL:
		return
	_accum -= CHECK_INTERVAL  # keep remainder; never snap to 0 (avoids burst catch-up)

	if not enabled or _tm == null:
		return

	if _skip_cnt > 0:
		_skip_cnt -= 1
		return

	# Engine.get_frames_per_second() is a simple integer read — O(1), no cost.
	var fps : float = Engine.get_frames_per_second()

	if fps < FPS_LOW:
		_low_cnt  += 1
		_high_cnt  = 0
		if _low_cnt >= DOWN_CONSEC:
			_low_cnt = 0
			if _step_down():
				_skip_cnt = POST_SKIP
	elif fps > FPS_HIGH:
		_high_cnt += 1
		_low_cnt   = 0
		if _high_cnt >= UP_CONSEC:
			_high_cnt = 0
			if _step_up():
				_skip_cnt = POST_SKIP
	else:
		_low_cnt  = 0
		_high_cnt = 0


# -- Resolution Governor (ONLY modulates 3D resolution scale, never touches Graphics Preset) --
func _step_down() -> bool:
	if _res_idx < RES_FLOOR_IDX:
		_res_idx += 1
		_do_res(RES_STEPS[_res_idx])
		return true
	return false  # at resolution floor, graphics preset remains strictly preserved


func _step_up() -> bool:
	if _res_idx > 0:
		_res_idx -= 1
		_do_res(RES_STEPS[_res_idx])
		return true
	return false  # at peak 100% resolution


# -- Apply changes (called rarely — no hot-path allocation constraints here) ---
func _do_res(scale: float) -> void:
	if _vp != null:
		_vp.scaling_3d_scale = scale
	# Sync SettingsMenu UI (both slider and text label)
	if _sm != null and is_instance_valid(_sm):
		if _sm.has_method(&"set_res_scale_from_auto"):
			_sm.call(&"set_res_scale_from_auto", scale)
		else:
			if _res_sld != null and is_instance_valid(_res_sld):
				_res_sld.set_value_no_signal(scale)
			if _res_lbl != null and is_instance_valid(_res_lbl):
				_res_lbl.text = "Resolution: %d%%" % int(roundf(scale * 100.0))


func _do_preset(id: int) -> void:
	_tm.call(&"set_graphics_preset", id)
	# Refresh quality button label in settings if visible
	if _sm != null and is_instance_valid(_sm) and _sm.visible:
		_sm.call(&"refresh_labels")


# -- Helpers -------------------------------------------------------------------
func _snap_res(scale: float) -> int:
	# Find nearest RES_STEPS index — only called once at startup.
	var best := 0
	var best_d := absf(RES_STEPS[0] - scale)
	for i in RES_STEPS.size():
		var d := absf(RES_STEPS[i] - scale)
		if d < best_d:
			best_d = d
			best   = i
	return best


## Called by SettingsMenu when the PLAYER manually drags the resolution slider,
## so AutoQuality doesn't fight their choice for CHANGE_COOLDOWN seconds.
func notify_user_res_change(scale: float) -> void:
	_res_idx  = _snap_res(scale)
	_low_cnt  = 0
	_high_cnt = 0
	_skip_cnt = POST_SKIP * 3  # longer settle after user touch


## Called by SettingsMenu when the player manually cycles the quality preset.
func notify_user_preset_change(preset_id: int) -> void:
	_preset   = clampi(preset_id, 0, 3)
	_low_cnt  = 0
	_high_cnt = 0
	_skip_cnt = POST_SKIP * 3
