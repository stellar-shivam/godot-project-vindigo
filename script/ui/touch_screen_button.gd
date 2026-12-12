extends TouchScreenButton

@onready var parent_button: BaseButton = get_parent() as BaseButton

func _ready() -> void:
	if parent_button:
		# Connect to the parent button's resized signal so it updates automatically
		parent_button.resized.connect(_on_parent_resized)
		# Initial sizing pass
		_update_touch_button_size()

func _on_parent_resized() -> void:
	_update_touch_button_size()

func _update_touch_button_size() -> void:
	if not parent_button:
		return
		
	# Get the size of the UI button behind it
	var btn_size = parent_button.size
	
	# Option A: If you are using a Texture for the TouchScreenButton 
	# and want to scale it to fit the button dimensions:
	if texture_normal:
		var tex_size = texture_normal.get_size()
		if tex_size.x > 0 and tex_size.y > 0:
			scale = btn_size / tex_size
			
	# Option B: Alternatively, if you are using a rectangle shape 
	# for the TouchScreenButton collider:
	if shape is RectangleShape2D:
		(shape as RectangleShape2D).size = btn_size
