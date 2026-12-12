extends SceneTree

var _frames := 0
var _player: Node = null

func _init() -> void:
	var main_scn := load("res://scene/main.tscn") as PackedScene
	var main := main_scn.instantiate()
	self.root.add_child(main)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 3:
		_player = self.root.find_child("Player", true, false)
		_player.set("collectable1", 2)
		_player.set("active_tool_slot", 0)
		print("Frame 3: Initial sticks =", _player.get("collectable1"))
		var ok_drop = _player.call("drop_active_tool")
		print("Frame 3: Drop result =", ok_drop, "sticks =", _player.get("collectable1"))

	elif _frames == 6:
		_player.call("_step_pickup_scan", 0.2)
		var candidate = _player.get("_pickup_candidate")
		print("Frame 6: Candidate after scan =", candidate)
		var st = _player.call("get_tool_action_state")
		print("Frame 6: can_pickup in state =", st.get("can_pickup"), "label =", st.get("pickup_label"))
		var ok_pickup = _player.call("pickup_nearby_item")
		print("Frame 6: pickup_nearby_item returned =", ok_pickup)

	elif _frames == 35:
		print("Frame 35: Sticks after pickup tween =", _player.get("collectable1"))
		quit(0)
		return true

	return false
