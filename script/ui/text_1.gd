extends Label

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")

var player: Node = null
var _last_sticks: int = -1
var _poll_accum: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	remove_theme_stylebox_override("normal")
	CozyThemeScript.apply_font(self, true, 15, CozyThemeScript.TEXT_CREAM, true)
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_resolve_player()


func _resolve_player() -> void:
	if player != null and is_instance_valid(player) and player.is_in_group("local_player"):
		return
	if get_tree():
		var lps := get_tree().get_nodes_in_group("local_player")
		if not lps.is_empty():
			player = lps[0]
			return
	player = get_node_or_null("/root/Main/Player")


func _process(delta: float) -> void:
	_poll_accum += delta
	if _poll_accum < 0.10:
		return
	_poll_accum = 0.0
	_resolve_player()
	if player == null or not is_instance_valid(player):
		return
	var c: int = int(player.get("collectable1"))
	if c != _last_sticks:
		_last_sticks = c
		text = "Sticks  %d / 7" % c
		if c >= 7:
			add_theme_color_override("font_color", CozyThemeScript.ACCENT_HONEY)
		else:
			add_theme_color_override("font_color", CozyThemeScript.TEXT_CREAM)
