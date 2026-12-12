@tool
class_name HarvestPole
extends Node3D
## Fruit harvesting stick item with touchscreen swipe targeting.
## Dislodges high tree fruits and directly fulfills player hunger.

@export var reach_distance: float = 4.2
@export var swing_speed: float = 12.0

var _target_angles := Vector2.ZERO
var _current_angles := Vector2.ZERO
var _player: Node = null

func _ready() -> void:
	_player = get_parent()

func handle_screen_drag(drag_relative: Vector2) -> void:
	# Convert screen touch drag to stick pitch & yaw orientation
	_target_angles.x = clampf(_target_angles.x - drag_relative.y * 0.008, -0.65, 0.85)
	_target_angles.y = clampf(_target_angles.y - drag_relative.x * 0.008, -1.2, 1.2)

func _process(delta: float) -> void:
	_current_angles = _current_angles.lerp(_target_angles, 1.0 - exp(-swing_speed * delta))
	rotation.x = _current_angles.x
	rotation.y = _current_angles.y

func harvest_attempt() -> bool:
	var from_pos := global_position
	var forward := -global_transform.basis.z
	var fruits_mmi := get_tree().root.find_child("TreeFruits", true, false)
	if fruits_mmi != null and fruits_mmi.has_method("try_dislodge_along_ray"):
		var hits: int = int(fruits_mmi.call("try_dislodge_along_ray", from_pos, forward, reach_distance + 1.5))
		if hits > 0:
			return true
	return false

func _harvest_success(fruit_node: Node) -> void:
	if fruit_node != null and is_instance_valid(fruit_node):
		if fruit_node.has_method("hit_dislodge"):
			fruit_node.call("hit_dislodge")
		else:
			fruit_node.queue_free()
			if _player != null and _player.has_method("collect_fruit"):
				_player.call("collect_fruit")
