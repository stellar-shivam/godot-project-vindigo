class_name VirtualJoystick

extends Control

## A simple virtual joystick for touchscreens, with useful options.
## Github: https://github.com/MarcoFazioRandom/Virtual-Joystick-Godot

# EXPORTED VARIABLE

## The color of the button when the joystick is pressed.
@export var pressed_color := Color(1.0, 0.89, 0.55, 1.0)

## If the input is inside this range, the output is zero.
@export_range(0, 200, 1) var deadzone_size : float = 10

## The max distance the tip can reach.
@export_range(0, 500, 1) var clampzone_size : float = 75

enum Joystick_mode {
	FIXED, ## The joystick doesn't move.
	DYNAMIC, ## Every time the joystick area is pressed, the joystick position is set on the touched position.
	FOLLOWING ## When the finger moves outside the joystick area, the joystick will follow it.
}

## If the joystick stays in the same position or appears on the touched position when touch is started
@export var joystick_mode := Joystick_mode.FIXED

enum Visibility_mode {
	ALWAYS, ## Always visible
	TOUCHSCREEN_ONLY, ## Visible on touch screens only
	WHEN_TOUCHED ## Visible only when touched
}

## If the joystick is always visible, or is shown only if there is a touchscreen
@export var visibility_mode := Visibility_mode.ALWAYS

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")

## If true, the joystick uses Input Actions (Project -> Project Settings -> Input Map).
## Disabled by default so 360-degree analog vector passes directly to the player without 4-way snapping.
@export var use_input_actions := false

## PUBG-style drag-up sprint: pushing upward past threshold sprints; dragging above the ring locks auto-sprint.
@export var enable_pubg_sprint := true
@export_range(40.0, 200.0, 1.0) var sprint_start_distance : float = 155.0
@export_range(100.0, 220.0, 1.0) var sprint_full_distance : float = 160.0
@export_range(140.0, 250.0, 1.0) var sprint_lock_distance : float = 175.0

@export var action_left := "ui_left"
@export var action_right := "ui_right"
@export var action_up := "ui_up"
@export var action_down := "ui_down"

# PUBLIC VARIABLES

## If the joystick is receiving inputs.
var is_pressed := false

# The 360-degree normalized joystick output (-1..1 on each axis, radial length <= 1.0).
var output := Vector2.ZERO

## True while dragging up into the sprint zone OR when auto-sprint lock is active.
var is_sprinting := false

## True when player dragged into the top PUBG sprint lock pill and released hands-free.
var is_sprint_locked := false

# PRIVATE VARIABLES

var _touch_index : int = -1
var _hovering_sprint_lock := false
var _sprint_lock_pill : PanelContainer = null
var _sprint_lock_lbl : Label = null
var _sprint_lock_sb : StyleBoxFlat = null

@onready var _base: Control = $Base
@onready var _tip: Control = $Base/Tip

@onready var _base_default_position : Vector2 = _base.position
@onready var _tip_default_position : Vector2 = _tip.position

@onready var _default_color : Color = _tip.modulate

# FUNCTIONS

func _ready() -> void:
	if ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch"):
		printerr("The Project Setting 'emulate_mouse_from_touch' should be set to False")
	if not ProjectSettings.get_setting("input_devices/pointing/emulate_touch_from_mouse"):
		printerr("The Project Setting 'emulate_touch_from_mouse' should be set to True")
	
	if not DisplayServer.is_touchscreen_available() and visibility_mode == Visibility_mode.TOUCHSCREEN_ONLY :
		hide()
	
	if visibility_mode == Visibility_mode.WHEN_TOUCHED:
		hide()

	_setup_sprint_lock_indicator()


func _setup_sprint_lock_indicator() -> void:
	if _sprint_lock_pill != null:
		return
	_sprint_lock_pill = PanelContainer.new()
	_sprint_lock_pill.name = "SprintLockBadge"
	_sprint_lock_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sprint_lock_pill.custom_minimum_size = Vector2(72.0, 24.0)
	_sprint_lock_sb = CozyThemeScript.make_pill(CozyThemeScript.BG_PILL, CozyThemeScript.BORDER_WARM, 12, 8, 3, false)
	_sprint_lock_pill.add_theme_stylebox_override("panel", _sprint_lock_sb)
	_sprint_lock_pill.visible = false
	add_child(_sprint_lock_pill)

	_sprint_lock_lbl = Label.new()
	_sprint_lock_lbl.text = "SPRINT"
	_sprint_lock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sprint_lock_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sprint_lock_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	CozyThemeScript.apply_font(_sprint_lock_lbl, true, 10, CozyThemeScript.TEXT_CREAM, true)
	_sprint_lock_pill.add_child(_sprint_lock_lbl)


func _refresh_sprint_lock_indicator() -> void:
	if _sprint_lock_pill == null or _base == null:
		return
	var show_badge := enable_pubg_sprint and ((is_pressed and (is_sprinting or _hovering_sprint_lock or output.y < -0.30)) or is_sprint_locked)
	_sprint_lock_pill.visible = show_badge
	if not show_badge:
		return
	var base_scale: Vector2 = _base.get_global_transform_with_canvas().get_scale()
	var base_center_local: Vector2 = _base.position + (_base.size * 0.5)
	_sprint_lock_pill.position = Vector2(base_center_local.x - _sprint_lock_pill.size.x * 0.5, base_center_local.y - (sprint_lock_distance / maxf(base_scale.y, 0.25)) - 14.0)
	if is_sprint_locked or _hovering_sprint_lock:
		_sprint_lock_sb.bg_color = Color(0.28, 0.22, 0.10, 0.94)
		_sprint_lock_sb.border_color = CozyThemeScript.ACCENT_HONEY
		_sprint_lock_lbl.text = "LOCKED" if is_sprint_locked else "RELEASE"
		_sprint_lock_lbl.add_theme_color_override("font_color", CozyThemeScript.ACCENT_HONEY)
	else:
		_sprint_lock_sb.bg_color = CozyThemeScript.BG_PILL
		_sprint_lock_sb.border_color = CozyThemeScript.BORDER_WARM
		_sprint_lock_lbl.text = "SPRINT"
		_sprint_lock_lbl.add_theme_color_override("font_color", CozyThemeScript.TEXT_CREAM)


func cancel_sprint_lock() -> void:
	is_sprint_locked = false
	_hovering_sprint_lock = false
	if not is_pressed:
		is_sprinting = false
		output = Vector2.ZERO
	_refresh_sprint_lock_indicator()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			# Tapping outside or touching the joystick while auto-sprint locked
			if is_sprint_locked and _sprint_lock_pill != null and _sprint_lock_pill.visible and _sprint_lock_pill.get_global_rect().grow(10.0).has_point(event.position):
				cancel_sprint_lock()
				get_viewport().set_input_as_handled()
				return
			if _is_point_inside_joystick_area(event.position) and _touch_index == -1:
				if joystick_mode == Joystick_mode.DYNAMIC or joystick_mode == Joystick_mode.FOLLOWING or (joystick_mode == Joystick_mode.FIXED and _is_point_inside_base(event.position)):
					is_sprint_locked = false
					if joystick_mode == Joystick_mode.DYNAMIC or joystick_mode == Joystick_mode.FOLLOWING:
						_move_base(event.position)
					if visibility_mode == Visibility_mode.WHEN_TOUCHED:
						show()
					_touch_index = event.index
					_tip.modulate = pressed_color
					_update_joystick(event.position)
					get_viewport().set_input_as_handled()
		elif event.index == _touch_index:
			_reset()
			if visibility_mode == Visibility_mode.WHEN_TOUCHED:
				hide()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if event.index == _touch_index:
			_update_joystick(event.position)
			get_viewport().set_input_as_handled()

func _move_base(new_position: Vector2) -> void:
	_base.global_position = new_position - _base.pivot_offset * get_global_transform_with_canvas().get_scale()

func _move_tip(new_position: Vector2) -> void:
	_tip.global_position = new_position - _tip.pivot_offset * _base.get_global_transform_with_canvas().get_scale()

func _is_point_inside_joystick_area(point: Vector2) -> bool:
	var x: bool = point.x >= global_position.x and point.x <= global_position.x + (size.x * get_global_transform_with_canvas().get_scale().x)
	var y: bool = point.y >= global_position.y and point.y <= global_position.y + (size.y * get_global_transform_with_canvas().get_scale().y)
	return x and y

func _get_base_radius() -> Vector2:
	return _base.size * _base.get_global_transform_with_canvas().get_scale() / 2

func _is_point_inside_base(point: Vector2) -> bool:
	var _base_radius = _get_base_radius()
	var center : Vector2 = _base.global_position + _base_radius
	var vector : Vector2 = point - center
	if vector.length_squared() <= _base_radius.x * _base_radius.x:
		return true
	else:
		return false

func _update_joystick(touch_position: Vector2) -> void:
	var _base_radius = _get_base_radius()
	var center : Vector2 = _base.global_position + _base_radius
	var raw_vector : Vector2 = touch_position - center
	var vector : Vector2 = raw_vector.limit_length(clampzone_size)
	
	if enable_pubg_sprint and raw_vector.y <= -sprint_lock_distance and absf(raw_vector.x) <= clampzone_size * 0.95:
		_hovering_sprint_lock = true
		var lock_tip := Vector2(clampf(raw_vector.x * 0.3, -24.0, 24.0), -sprint_lock_distance + 10.0)
		_move_tip(center + lock_tip)
		is_pressed = true
		output = Vector2(clampf(raw_vector.x / maxf(clampzone_size, 1.0), -0.35, 0.35), -1.0).normalized()
		is_sprinting = true
	else:
		_hovering_sprint_lock = false
		if joystick_mode == Joystick_mode.FOLLOWING and touch_position.distance_to(center) > clampzone_size:
			_move_base(touch_position - vector)
		
		_move_tip(center + vector)
		
		if vector.length_squared() > deadzone_size * deadzone_size:
			is_pressed = true
			var dist: float = vector.length()
			var norm_mag: float = clampf((dist - deadzone_size) / (clampzone_size - deadzone_size), 0.0, 1.0)
			# Quadratic analog response curve: fine stealth control near center, full sprint at perimeter
			var curved_mag: float = norm_mag * norm_mag * 0.70 + norm_mag * 0.30
			output = vector.normalized() * curved_mag
			# Sprint starts when raw upward drag exceeds 80px and scales up to full sprint at 135px
			var drag_up: float = -raw_vector.y
			is_sprinting = enable_pubg_sprint and (drag_up >= sprint_start_distance and absf(raw_vector.x) <= clampzone_size * 1.1)
		else:
			is_pressed = false
			is_sprinting = false
			output = Vector2.ZERO
	
	_refresh_sprint_lock_indicator()
	
	if use_input_actions:
		# Release actions
		if output.x >= 0 and Input.is_action_pressed(action_left):
			Input.action_release(action_left)
		if output.x <= 0 and Input.is_action_pressed(action_right):
			Input.action_release(action_right)
		if output.y >= 0 and Input.is_action_pressed(action_up):
			Input.action_release(action_up)
		if output.y <= 0 and Input.is_action_pressed(action_down):
			Input.action_release(action_down)
		# Press actions
		if output.x < 0:
			Input.action_press(action_left, -output.x)
		if output.x > 0:
			Input.action_press(action_right, output.x)
		if output.y < 0:
			Input.action_press(action_up, -output.y)
		if output.y > 0:
			Input.action_press(action_down, output.y)

func _reset():
	is_pressed = false
	_touch_index = -1
	if enable_pubg_sprint and _hovering_sprint_lock:
		_hovering_sprint_lock = false
		is_sprint_locked = true
		is_sprinting = true
		output = Vector2(0.0, -1.0)
		_tip.modulate = pressed_color
		_base.position = _base_default_position
		_tip.position = _tip_default_position + Vector2(0.0, -28.0)
	else:
		is_sprinting = false
		is_sprint_locked = false
		_hovering_sprint_lock = false
		output = Vector2.ZERO
		_tip.modulate = _default_color
		_base.position = _base_default_position
		_tip.position = _tip_default_position
	_refresh_sprint_lock_indicator()
	# Release actions
	if use_input_actions:
		for action in [action_left, action_right, action_down, action_up]:
			if Input.is_action_pressed(action):
				Input.action_release(action)
