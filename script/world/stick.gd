extends Area3D

func _ready() -> void:
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	var collected = false
	if body.is_in_group("player"):
		
		if body.has_method("collect_stick"):
			collected = body.collect_stick()
		
		if collected:
			queue_free()
