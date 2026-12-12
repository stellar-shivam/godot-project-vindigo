class_name CottageDoor
extends Node3D
## Interactive hinged wooden door for the forest cottage.
## Supports smooth swing animation, sound effects, collision toggling, and 3D world prompts.

@export var is_open: bool = false
@export var open_angle_deg: float = -88.0
@export var closed_angle_deg: float = 0.0

var _is_animating: bool = false
var _col_shape: CollisionShape3D = null

func _ready() -> void:
	add_to_group("cottage_interactable")
	add_to_group("cottage_door")
	_col_shape = get_node_or_null("StaticBody3D/CollisionShape3D") as CollisionShape3D
	_sync_state(false)


func get_interaction_text() -> String:
	return "Close Door (E)" if is_open else "Open Door (E)"


func get_prompt_position() -> Vector3:
	# Position prompt right above the door latch/handle
	var handle_local := Vector3(0.88, -0.05, 0.0)
	return global_transform * handle_local + Vector3(0.0, 0.25, 0.0)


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
	if _col_shape != null:
		# Disable collision when door is open so the doorway is fully passable
		_col_shape.disabled = is_open

	if animate:
		_is_animating = true
		var tw := create_tween()
		tw.tween_property(self, "rotation:y", target_rot, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.chain().tween_callback(func(): _is_animating = false)
	else:
		rotation.y = target_rot
