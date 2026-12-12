extends Control
class_name InventoryUI

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")
const ItemManagerScript := preload("res://script/items/item_manager.gd")

const TOTAL_SLOTS := 25
const GRID_COLS := 5

var _player: Node = null
var _hotbar: Node = null

var _panel: PanelContainer = null
var _grid: GridContainer = null
var _desc_lbl: Label = null
var _slot_buttons: Array[InventorySlot] = []
var _slot_icons: Array[TextureRect] = []
var _slot_badges: Array[Label] = []
var _slot_nums: Array[Label] = []
var _active_slot_idx: int = 0

# Stores item IDs (0: Stick, 1: Pole, 2: Bucket, 3: Fruit, 4: Flashlight, 5: Roasted, -1: Empty)
var slot_items: Array[int] = []

class InventorySlot extends Button:
	var slot_idx: int = 0
	var ui_ref: Control = null

	func _get_drag_data(_at_position: Vector2) -> Variant:
		var icon: TextureRect = get_node("Icon")
		var emoji: Label = get_node("EmojiIcon")
		
		if ui_ref.slot_items[slot_idx] == -1: 
			return null
			
		var preview_container := Control.new()
		
		# Generate preview based on which layer is active
		if emoji.visible and emoji.text != "":
			var preview_lbl := Label.new()
			preview_lbl.text = emoji.text
			preview_lbl.add_theme_font_size_override("font_size", 22)
			preview_lbl.position = Vector2(-15, -15)
			preview_container.add_child(preview_lbl)
		elif icon.texture != null:
			var preview_tex := TextureRect.new()
			preview_tex.texture = icon.texture
			preview_tex.self_modulate = icon.self_modulate
			preview_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			preview_tex.custom_minimum_size = Vector2(40, 40)
			preview_tex.position = -preview_tex.custom_minimum_size / 2.0
			preview_container.add_child(preview_tex)
		else:
			return null # Nothing to drag
		
		set_drag_preview(preview_container)
		
		# Hide graphics while dragging
		if has_node("Icon"): get_node("Icon").visible = false
		if has_node("EmojiIcon"): get_node("EmojiIcon").visible = false
		if has_node("Badge"): get_node("Badge").visible = false
			
		return slot_idx

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return typeof(data) == TYPE_INT

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		ui_ref.swap_slots(data, slot_idx)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END:
			# Only force the UI refresh, the refresh function will handle turning visibilities back on safely
			if ui_ref != null and ui_ref.has_method("refresh_inventory"):
				ui_ref.refresh_inventory()


func _ready() -> void:
	name = "InventoryUI"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	
	# Initialize all slots as completely empty (-1)
	for i in TOTAL_SLOTS:
		slot_items.append(-1)
			
	_build_ui()
	call_deferred("_find_references")


func _find_references() -> void:
	if _player == null and get_tree() != null:
		var players := get_tree().get_nodes_in_group("local_player")
		if not players.is_empty():
			_player = players[0]
		else:
			_player = get_tree().root.find_child("Player", true, false)
	if _hotbar == null and get_tree() != null:
		_hotbar = get_tree().root.find_child("Hotbar", true, false)


func toggle_inventory() -> void:
	if visible:
		close_inventory()
	else:
		open_inventory()


func open_inventory() -> void:
	_find_references()
	refresh_inventory()
	
	# Force the root control and background dimmer to cover the whole screen
	size = get_viewport_rect().size
	
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	
	if _panel != null:
		_panel.set_anchors_preset(Control.PRESET_CENTER)
		_panel.offset_left = -160.0
		_panel.offset_right = 160.0
		_panel.offset_top = -185.0
		_panel.offset_bottom = 185.0
		_panel.pivot_offset = Vector2(160.0, 185.0)
		_panel.scale = Vector2(0.85, 0.85)
		var tw := create_tween()
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func close_inventory() -> void:
	visible = false
	if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func swap_slots(from_idx: int, to_idx: int) -> void:
	var temp := slot_items[from_idx]
	slot_items[from_idx] = slot_items[to_idx]
	slot_items[to_idx] = temp
	refresh_inventory()
	
	# Send the updated array to the hotbar so it can mirror the layout
	if _hotbar != null and _hotbar.has_method("sync_inventory_slots"):
		_hotbar.call("sync_inventory_slots", slot_items)


func _build_ui() -> void:
	var dimmer := ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.04, 0.03, 0.03, 0.55)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	dimmer.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			close_inventory()
	)
	add_child(dimmer)

	# Main Floating Modal Panel
	_panel = PanelContainer.new()
	_panel.name = "InventoryPanel"
	_panel.custom_minimum_size = Vector2(320, 380) # <--- ADD THIS LINE
	add_child(_panel)
	
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.offset_left = -160.0
	_panel.offset_right = 160.0
	_panel.offset_top = -185.0
	_panel.offset_bottom = 185.0
	_panel.add_theme_stylebox_override("panel", CozyThemeScript.make_pill(Color(0.12, 0.10, 0.09, 0.96), CozyThemeScript.BORDER_WARM, 14, 18, 16, true))

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_panel.add_child(vb)

	var hb_head := HBoxContainer.new()
	hb_head.alignment = BoxContainer.ALIGNMENT_BEGIN
	vb.add_child(hb_head)

	var title_lbl := Label.new()
	title_lbl.text = "🎒 BACKPACK"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CozyThemeScript.apply_font(title_lbl, true, 13, CozyThemeScript.ACCENT_HONEY, true)
	hb_head.add_child(title_lbl)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.custom_minimum_size = Vector2(28, 28)
	close_btn.focus_mode = Control.FOCUS_NONE
	CozyThemeScript.apply_button(close_btn, Color(0.20, 0.14, 0.12, 0.88), CozyThemeScript.BORDER_WARM, 12, 4, 4, 4)
	close_btn.pressed.connect(close_inventory)
	hb_head.add_child(close_btn)

	_grid = GridContainer.new()
	_grid.columns = GRID_COLS
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(_grid)

	for i in TOTAL_SLOTS:
		var btn := InventorySlot.new()
		btn.slot_idx = i
		btn.ui_ref = self
		btn.custom_minimum_size = Vector2(48, 48)
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		var sb_norm := StyleBoxFlat.new()
		sb_norm.bg_color = Color(0.18, 0.15, 0.13, 0.88)
		sb_norm.border_color = CozyThemeScript.BORDER_WARM
		sb_norm.set_border_width_all(1)
		sb_norm.set_corner_radius_all(8)
		btn.add_theme_stylebox_override("normal", sb_norm)

		var sb_hover := StyleBoxFlat.new()
		sb_hover.bg_color = Color(0.26, 0.22, 0.18, 0.95)
		sb_hover.border_color = CozyThemeScript.ACCENT_HONEY
		sb_hover.set_border_width_all(2)
		sb_hover.set_corner_radius_all(8)
		btn.add_theme_stylebox_override("hover", sb_hover)
		btn.add_theme_stylebox_override("pressed", sb_hover)

		var tr := TextureRect.new()
		tr.name = "Icon"
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.set_anchors_preset(Control.PRESET_CENTER)
		tr.offset_left = -14.0
		tr.offset_top = -14.0
		tr.offset_right = 14.0
		tr.offset_bottom = 14.0
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		btn.add_child(tr)
		_slot_icons.append(tr)

		# --- NEW: Hybrid Emoji Label ---
		var emoji_lbl := Label.new()
		emoji_lbl.name = "EmojiIcon"
		emoji_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		emoji_lbl.set_anchors_preset(Control.PRESET_CENTER)
		# Center the text exactly in the middle of the slot
		emoji_lbl.offset_left = -20.0
		emoji_lbl.offset_top = -20.0
		emoji_lbl.offset_right = 20.0
		emoji_lbl.offset_bottom = 20.0
		emoji_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		emoji_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		emoji_lbl.add_theme_font_size_override("font_size", 22)
		emoji_lbl.visible = false
		btn.add_child(emoji_lbl)

		var num_lbl := Label.new()
		num_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		num_lbl.set_anchors_preset(Control.PRESET_TOP_LEFT)
		num_lbl.offset_left = 4.0
		num_lbl.offset_top = 2.0
		num_lbl.offset_right = 20.0
		num_lbl.offset_bottom = 16.0
		CozyThemeScript.apply_font(num_lbl, true, 9, CozyThemeScript.TEXT_MUTED, false)
		if i < 4:
			num_lbl.text = str(i + 1)
			num_lbl.add_theme_color_override("font_color", CozyThemeScript.ACCENT_HONEY)
		btn.add_child(num_lbl)
		_slot_nums.append(num_lbl)

		var badge := Label.new()
		badge.name = "Badge"
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		badge.offset_left = -30.0
		badge.offset_top = -16.0
		badge.offset_right = -4.0
		badge.offset_bottom = -2.0
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		CozyThemeScript.apply_font(badge, true, 9, CozyThemeScript.TEXT_CREAM, true)
		btn.add_child(badge)
		_slot_badges.append(badge)

		var slot_idx := i
		btn.pressed.connect(func(): _on_slot_clicked(slot_idx))
		_grid.add_child(btn)
		_slot_buttons.append(btn)

	_desc_lbl = Label.new()
	_desc_lbl.custom_minimum_size = Vector2(0, 36)
	_desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	CozyThemeScript.apply_font(_desc_lbl, false, 11, CozyThemeScript.TEXT_CREAM, false)
	_desc_lbl.text = "Select an item to equip to Hotbar or use."
	vb.add_child(_desc_lbl)


func refresh_inventory() -> void:
	_find_references()

	# 1. Define ownership rules dynamically from ItemManager
	var item_owned := {}
	var all_items := ItemManagerScript.get_all_items()
	for it in all_items:
		if it != null:
			var i_id: int = int(it.get("id"))
			item_owned[i_id] = ItemManagerScript.is_item_owned(_player, i_id)

	var layout_changed := false

	# 2. Free up slots for items we no longer have
	for i in TOTAL_SLOTS:
		var item_id := slot_items[i]
		if item_id != -1 and item_owned.has(item_id) and not item_owned[item_id]:
			slot_items[i] = -1
			layout_changed = true

	# 3. Assign free slots to new items we just picked up
	for item_id in item_owned.keys():
		if item_owned[item_id] and not slot_items.has(item_id):
			var free_idx := slot_items.find(-1)
			if free_idx != -1:
				slot_items[free_idx] = item_id
				layout_changed = true

	# 4. Sync new array to Hotbar if items shifted
	if layout_changed and _hotbar != null and _hotbar.has_method("sync_inventory_slots"):
		_hotbar.call("sync_inventory_slots", slot_items)

	# 5. Draw the actual UI strictly from the array & ItemManager
	for i in TOTAL_SLOTS:
		var item_id := slot_items[i]
		var icon_node := _slot_icons[i]
		var emoji_node: Label = _slot_buttons[i].get_node("EmojiIcon")
		
		# Reset both layers
		icon_node.texture = null
		icon_node.visible = false
		emoji_node.text = ""
		emoji_node.visible = false
		_slot_badges[i].text = ""

		if item_id == -1:
			continue

		var item_data: Resource = ItemManagerScript.get_item(item_id)
		if item_data == null:
			continue

		_slot_badges[i].text = ItemManagerScript.get_badge_text(_player, item_id)

		var custom_tex: Texture2D = item_data.get("custom_texture") as Texture2D
		var emoji_str: String = str(item_data.get("emoji"))
		var atlas_key: String = str(item_data.get("atlas_region_name"))

		if custom_tex != null:
			icon_node.texture = custom_tex
			icon_node.visible = true
		elif emoji_str != "":
			emoji_node.text = emoji_str
			emoji_node.visible = true
		elif atlas_key != "":
			var atlas_tex = CozyThemeScript.get_atlas_texture(atlas_key)
			if atlas_tex != null:
				icon_node.texture = atlas_tex
				icon_node.visible = true


func _on_slot_clicked(idx: int) -> void:
	_find_references()
	var item_id := slot_items[idx]
	if item_id == -1:
		_desc_lbl.text = "Empty backpack slot."
		return

	var item_data: Resource = ItemManagerScript.get_item(item_id)
	if item_data == null:
		_desc_lbl.text = "Unknown item."
		return

	var is_tool: bool = bool(item_data.get("is_tool"))
	var is_consumable: bool = bool(item_data.get("is_consumable"))
	var tool_slot_idx: int = int(item_data.get("tool_slot"))

	if is_tool and tool_slot_idx >= 0:
		_select_hotbar(idx)
		var desc: String = str(item_data.get("popup_msg"))
		if desc == "": desc = str(item_data.get("action_hint"))
		if desc == "": desc = str(item_data.get("description"))
		_desc_lbl.text = desc
	elif is_consumable:
		_select_hotbar(idx)
		var res: Dictionary = ItemManagerScript.use_item(_player, item_id)
		_desc_lbl.text = res.get("message", str(item_data.get("popup_msg")))
	elif item_id == 4: # Flashlight
		var res: Dictionary = ItemManagerScript.use_item(_player, item_id)
		_desc_lbl.text = res.get("message", "Toggled Flashlight")
	else:
		_desc_lbl.text = str(item_data.get("description"))

	refresh_inventory()


func _select_hotbar(slot_id: int) -> void:
	if _hotbar != null and _hotbar.has_method("select_slot"):
		_hotbar.call("select_slot", slot_id)
	elif _player != null and _player.has_method("set_active_tool_slot"):
		_player.call("set_active_tool_slot", slot_id)
