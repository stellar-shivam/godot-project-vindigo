class_name CottageWindow
extends Node3D
## Interactive hinged wooden window sash for the forest cottage.
## Supports smooth swing animation, sound effects, and 3D world prompts.

@export var is_open: bool = false
@export var open_angle_deg: float = 85.0
@export var closed_angle_deg: float = 0.0

var _is_animating: bool = false

func _ready() -> void:
	add_to_group("cottage_interactable")
	add_to_group("cottage_window")
	_sync_state(false)


func get_interaction_text() -> String:
	return "Close Window (E)" if is_open else "Open Window (E)"


func get_prompt_position() -> Vector3:
	var sash_mid := Vector3(0.0, 0.0, 0.52)
	return global_transform * sash_mid + Vector3(0.0, 0.25, 0.0)


func interact(player: Node = null) -> bool:
	if _is_animating:
		return false
	is_open = not is_open
	_sync_state(true)
	if player != null and player.has_method("_play_proc_sound"):
		player.call("_play_proc_sound", "pop")
	return true


func _sync_state(animate: bool) -> void:
	var target_rot := deg_to_rad(open_angle_deg if is_open else closed_angle_deg)
	if animate:
		_is_animating = true
		var tw := create_tween()
		tw.tween_property(self, "rotation:y", target_rot, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.chain().tween_callback(func(): _is_animating = false)
	else:
		rotation.y = target_rot
