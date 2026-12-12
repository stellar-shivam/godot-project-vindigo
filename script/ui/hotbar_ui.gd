extends Control
class_name HotbarUI

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")
const ItemManagerScript := preload("res://script/items/item_manager.gd")

var active_slot: int = 0
var equipped_tool_slot: int = 0
var fruit_count: int = 0
var _player: Node = null

# Tracks the item IDs currently located in the first 4 slots of the inventory
var hotbar_items: Array[int] = [-1, -1, -1, -1]

var _slot_buttons: Dictionary = {}
var _slot_badges: Dictionary = {}
var _slot_icons: Dictionary = {}
var _slot_emojis: Dictionary = {}
var _slot_styles_normal: Dictionary = {}
var _slot_styles_active: Dictionary = {}

var _btn_backpack: Button = null
var _backpack_emoji: Label = null
var _inventory_ui: Node = null
var _hbox: HBoxContainer = null
var _emoji_hbox: HBoxContainer = null
var _text_hbox: HBoxContainer = null

var _popup_lbl: Label = null
var _popup_timer: float = 0.0

var _action_row: HBoxContainer = null
var _btn_place: Button = null
var _btn_drop: Button = null
var _btn_eat: Button = null
var _btn_pickup: Button = null
var _btn_fill: Button = null
var _btn_drink: Button = null
var _btn_use_pole: Button = null
var _btn_fish: Button = null
var _action_poll_accum: float = 0.0
var _last_state_sig: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_setup_ui()
	call_deferred("_setup_inventory")
	call_deferred("_find_player")


func _setup_inventory() -> void:
	var root := get_tree().root if get_tree() else null
	if root != null:
		_inventory_ui = root.find_child("InventoryUI", true, false)
	if _inventory_ui == null:
		var inv_script := load("res://script/ui/inventory_ui.gd")
		if inv_script != null:
			_inventory_ui = inv_script.new()
			
			# NUCLEAR FIX: Wrap in a CanvasLayer to escape all container layout rules
			var canvas := CanvasLayer.new()
			canvas.name = "InventoryCanvas"
			canvas.layer = 100 # Draw over absolutely everything
			canvas.add_child(_inventory_ui)
			
			if root != null:
				root.add_child(canvas)


func _setup_ui() -> void:
	custom_minimum_size = Vector2(266, 46)
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -133.0
	offset_right = 133.0
	offset_top = -124.0
	offset_bottom = -78.0

	_action_row = HBoxContainer.new()
	_action_row.name = "ActionRow"
	_action_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_action_row.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_action_row.offset_left = -90.0
	_action_row.offset_right = 90.0
	_action_row.offset_top = -42.0
	_action_row.offset_bottom = -6.0
	_action_row.add_theme_constant_override("separation", 8)
	add_child(_action_row)

	_btn_place = _create_action_btn(_action_row, "Place", Color(0.16, 0.27, 0.14, 0.90), Color(0.56, 0.92, 0.56, 0.85))
	_btn_place.pressed.connect(func():
		_find_player()
		if _player != null and _player.has_method("place_held_bucket"):
			_player.call("place_held_bucket")
			_poll_action_state(true)
	)

	_btn_fill = _create_action_btn(_action_row, "Fill", Color(0.10, 0.22, 0.30, 0.90), CozyThemeScript.ACCENT_WATER)
	_btn_fill.pressed.connect(func():
		_find_player()
		if _player != null and _player.has_method("fill_bucket_action"):
			_player.call("fill_bucket_action")
			_poll_action_state(true)
	)

	_btn_drink = _create_action_btn(_action_row, "Drink Bucket", Color(0.10, 0.22, 0.30, 0.90), CozyThemeScript.ACCENT_WATER)
	_btn_drink.pressed.connect(func():
		_find_player()
		if _player != null and _player.has_method("drink_bucket_action"):
			_player.call("drink_bucket_action")
			_poll_action_state(true)
	)

	_btn_use_pole = _create_action_btn(_action_row, "Harvest", Color(0.24, 0.20, 0.10, 0.90), CozyThemeScript.ACCENT_HONEY)
	_btn_use_pole.pressed.connect(func():
		_find_player()
		if _player != null and _player.has_method("use_harvest_pole"):
			_player.call("use_harvest_pole")
	)

	_btn_fish = _create_action_btn(_action_row, "Cast Line 🎣", Color(0.12, 0.24, 0.35, 0.92), Color(0.40, 0.75, 0.95))
	_btn_fish.pressed.connect(func():
		_find_player()
		if _player != null:
			if bool(_player.get("is_fishing")):
				_player.call("reel_in_fish")
			else:
				_player.call("start_fishing")
			_poll_action_state(true)
	)

	_btn_pickup = _create_action_btn(_action_row, "Pickup (E)", Color(0.22, 0.20, 0.12, 0.90), CozyThemeScript.ACCENT_HONEY)
	_btn_pickup.pressed.connect(func():
		_find_player()
		if _player != null and _player.has_method("pickup_nearby_item"):
			_player.call("pickup_nearby_item")
			_poll_action_state(true)
	)

	_btn_eat = _create_action_btn(_action_row, "Eat [E]", Color(0.24, 0.16, 0.10, 0.92), CozyThemeScript.ACCENT_FOOD)
	_btn_eat.pressed.connect(func():
		_find_player()
		if _player != null and _player.has_method("eat_held_food"):
			_player.call("eat_held_food")
			_poll_action_state(true)
	)

	_btn_drop = _create_action_btn(_action_row, "Drop (Q)", Color(0.18, 0.14, 0.11, 0.88), CozyThemeScript.BORDER_WARM)
	_btn_drop.pressed.connect(func():
		_find_player()
		if _player != null and _player.has_method("drop_active_tool"):
			_player.call("drop_active_tool")
			_poll_action_state(true)
	)

	_popup_lbl = Label.new()
	_popup_lbl.name = "ToolPopupLabel"
	_popup_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_popup_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_popup_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_popup_lbl.offset_left = -80.0
	_popup_lbl.offset_right = 80.0
	_popup_lbl.offset_top = -96.0
	_popup_lbl.offset_bottom = -74.0
	CozyThemeScript.apply_font(_popup_lbl, true, 12, Color(0.98, 0.94, 0.80), true)
	_popup_lbl.visible = false
	add_child(_popup_lbl)

	var hbox := HBoxContainer.new()
	hbox.name = "HBox"
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 6)
	add_child(hbox)
	_hbox = hbox

	var icon_hbox := HBoxContainer.new()
	icon_hbox.name = "IconHBox"
	icon_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	icon_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_hbox.add_theme_constant_override("separation", 6)
	add_child(icon_hbox)

	var emoji_hbox := HBoxContainer.new()
	emoji_hbox.name = "EmojiHBox"
	emoji_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emoji_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	emoji_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	emoji_hbox.add_theme_constant_override("separation", 6)
	add_child(emoji_hbox)
	_emoji_hbox = emoji_hbox

	var text_hbox := HBoxContainer.new()
	text_hbox.name = "TextHBox"
	text_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	text_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	text_hbox.add_theme_constant_override("separation", 6)
	_text_hbox = text_hbox
	
	var text_overlay := get_tree().root.find_child("TextOverlay", true, false) as Control if (get_tree() and get_tree().root) else null
	if text_overlay != null:
		text_overlay.add_child(text_hbox)
	else:
		add_child(text_hbox)

	# Build 4 blank positional hotbar buttons dynamically
	for i in 4:
		_create_slot_btn(hbox, icon_hbox, emoji_hbox, text_hbox, i, str(i + 1))
		
	_btn_backpack = _create_backpack_btn(hbox, icon_hbox, emoji_hbox, text_hbox)
	_poll_action_state(true)


func _create_action_btn(parent: Control, label_text: String, bg_col: Color, border_col: Color) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.custom_minimum_size = Vector2(66, 32)
	CozyThemeScript.apply_button(btn, bg_col, border_col, 11, 10, 10, 4)
	btn.visible = false
	parent.add_child(btn)
	return btn


func _make_slot_style(is_active: bool) -> StyleBox:
	# Use atlas-backed StyleBoxTexture with direct master atlas and region_rect so all 5 slots share ONE texture → 1 draw call.
	var sbt := StyleBoxTexture.new()
	sbt.texture = CozyThemeScript.get_master_atlas()
	if CozyThemeScript.ATLAS_REGIONS.has("hotbar_slot"):
		sbt.region_rect = CozyThemeScript.ATLAS_REGIONS["hotbar_slot"]
	# 9-slice margins (all equal for a square icon cell)
	sbt.set_texture_margin_all(16.0)
	sbt.modulate_color = Color.WHITE
	return sbt


func _create_slot_btn(btn_parent: Control, icon_parent: Control, emoji_parent: Control, text_parent: Control, slot_idx: int, num_text: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(46, 46)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb_norm := _make_slot_style(false)
	var sb_act := _make_slot_style(true)
	_slot_styles_normal[slot_idx] = sb_norm
	_slot_styles_active[slot_idx] = sb_act
	btn.add_theme_stylebox_override("normal", sb_norm)
	btn.add_theme_stylebox_override("hover", sb_act)
	btn.add_theme_stylebox_override("pressed", sb_act)
	btn.pressed.connect(func(): _on_slot_pressed(slot_idx))
	btn_parent.add_child(btn)
	_slot_buttons[slot_idx] = btn

	# Parallel icon cell inside icon_parent
	var icon_cell := Control.new()
	icon_cell.custom_minimum_size = Vector2(46, 46)
	icon_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var tr := TextureRect.new()
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_anchors_preset(Control.PRESET_CENTER)
	tr.offset_left = -14.0
	tr.offset_top = -14.0
	tr.offset_right = 14.0
	tr.offset_bottom = 14.0
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.visible = false
	icon_cell.add_child(tr)
	_slot_icons[slot_idx] = tr
	icon_parent.add_child(icon_cell)

	# Parallel emoji cell inside emoji_parent (batched with TextServer font cache)
	var emoji_cell := Control.new()
	emoji_cell.custom_minimum_size = Vector2(46, 46)
	emoji_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var emoji_lbl := Label.new()
	emoji_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emoji_lbl.set_anchors_preset(Control.PRESET_CENTER)
	emoji_lbl.offset_left = -20.0
	emoji_lbl.offset_top = -20.0
	emoji_lbl.offset_right = 20.0
	emoji_lbl.offset_bottom = 20.0
	emoji_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	emoji_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	emoji_lbl.add_theme_font_size_override("font_size", 20)
	emoji_lbl.visible = false
	emoji_cell.add_child(emoji_lbl)
	_slot_emojis[slot_idx] = emoji_lbl
	emoji_parent.add_child(emoji_cell)

	# Separate cell inside text_parent for zero draw-call interruption
	var cell := Control.new()
	cell.custom_minimum_size = Vector2(46, 46)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var num_lbl := Label.new()
	num_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	num_lbl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	num_lbl.offset_left = 4.0
	num_lbl.offset_top = 2.0
	num_lbl.offset_right = 16.0
	num_lbl.offset_bottom = 14.0
	num_lbl.text = num_text
	CozyThemeScript.apply_font(num_lbl, true, 9, CozyThemeScript.ACCENT_HONEY, false)
	cell.add_child(num_lbl)

	var badge := Label.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	badge.offset_left = -28.0
	badge.offset_top = -14.0
	badge.offset_right = -4.0
	badge.offset_bottom = -2.0
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	CozyThemeScript.apply_font(badge, true, 9, CozyThemeScript.TEXT_CREAM, false)
	cell.add_child(badge)
	_slot_badges[slot_idx] = badge

	text_parent.add_child(cell)
	return btn


func _create_backpack_btn(btn_parent: Control, icon_parent: Control, emoji_parent: Control, text_parent: Control) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(46, 46)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := _make_slot_style(false)
	btn.add_theme_stylebox_override("normal", sb)
	btn.pressed.connect(func():
		if _inventory_ui != null and _inventory_ui.has_method("toggle_inventory"):
			_inventory_ui.call("toggle_inventory")
	)
	btn_parent.add_child(btn)

	var icon_cell := Control.new()
	icon_cell.custom_minimum_size = Vector2(46, 46)
	icon_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var tr := TextureRect.new()
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_anchors_preset(Control.PRESET_CENTER)
	tr.offset_left = -14.0
	tr.offset_top = -14.0
	tr.offset_right = 14.0
	tr.offset_bottom = 14.0
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.visible = false
	icon_cell.add_child(tr)
	icon_parent.add_child(icon_cell)

	var emoji_cell := Control.new()
	emoji_cell.custom_minimum_size = Vector2(46, 46)
	emoji_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var emoji_lbl := Label.new()
	emoji_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emoji_lbl.set_anchors_preset(Control.PRESET_CENTER)
	emoji_lbl.offset_left = -20.0
	emoji_lbl.offset_top = -20.0
	emoji_lbl.offset_right = 20.0
	emoji_lbl.offset_bottom = 20.0
	emoji_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	emoji_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	emoji_lbl.add_theme_font_size_override("font_size", 20)
	emoji_lbl.text = "🎒"
	emoji_lbl.visible = true
	emoji_cell.add_child(emoji_lbl)
	_backpack_emoji = emoji_lbl
	emoji_parent.add_child(emoji_cell)

	var cell := Control.new()
	cell.custom_minimum_size = Vector2(46, 46)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_parent.add_child(cell)
	return btn


# THIS is the missing function called by InventoryUI on drag/drop
func sync_inventory_slots(slot_items: Array) -> void:
	hotbar_items.clear()
	for i in 4:
		if i < slot_items.size():
			hotbar_items.append(slot_items[i])
		else:
			hotbar_items.append(-1)
	_poll_action_state(true)


func _find_player() -> void:
	if _player != null and is_instance_valid(_player) and _player.is_in_group("local_player"):
		return
	if get_tree() != null:
		var local_players := get_tree().get_nodes_in_group("local_player")
		if not local_players.is_empty():
			_player = local_players[0]
		if _player == null:
			_player = get_tree().root.find_child("Player", true, false)
	_sync_to_player()
	_poll_action_state(true)


func refresh_fruit_count(count: int) -> void:
	fruit_count = count
	_poll_action_state(true)


func select_slot(pos_idx: int) -> void:
	if pos_idx >= 0 and pos_idx < 4:
		_on_slot_pressed(pos_idx)
	elif pos_idx == 4:
		if _inventory_ui != null and _inventory_ui.has_method("toggle_inventory"):
			_inventory_ui.call("toggle_inventory")


func _on_slot_pressed(pos_idx: int) -> void:
	_find_player()
	var item_id = hotbar_items[pos_idx]
	if item_id == -1:
		return

	var item_data: Resource = ItemManagerScript.get_item(item_id)
	if item_data == null:
		active_slot = equipped_tool_slot
		_update_slot_highlights()
		_sync_to_player()
		_poll_action_state(true)
		return

	var is_tool: bool = bool(item_data.get("is_tool"))
	var is_consumable: bool = bool(item_data.get("is_consumable"))
	var tool_slot_idx: int = int(item_data.get("tool_slot"))

	if is_tool and tool_slot_idx >= 0:
		equipped_tool_slot = tool_slot_idx
		active_slot = equipped_tool_slot
		var hint_msg: String = ""
		if tool_slot_idx == 0:
			hint_msg = "Sticks Bundle"
		elif tool_slot_idx == 1:
			hint_msg = "Harvest Pole is on the ground (Pickup with E)" if (_player != null and not bool(_player.get("has_pole"))) else "Harvest Pole (Click/Tap trees for fruit)"
		elif tool_slot_idx == 2:
			hint_msg = "Bucket is placed in world (Pickup with E)" if (_player != null and not bool(_player.get("has_bucket"))) else "Water Bucket (Use Place button or Click ground)"
		else:
			hint_msg = str(item_data.get("popup_msg"))
			if hint_msg == "":
				hint_msg = str(item_data.get("action_hint"))
		_show_tool_popup(hint_msg)
	elif is_consumable:
		active_slot = item_id
		equipped_tool_slot = item_id
		var hint_msg: String = str(item_data.get("popup_msg"))
		if hint_msg.is_empty():
			hint_msg = str(item_data.get("item_name")) + " (Eat with E / Drop with Q)"
		_show_tool_popup(hint_msg)
	elif item_id == 4: # Flashlight
		var res: Dictionary = ItemManagerScript.use_item(_player, item_id)
		var msg: String = res.get("message", "Toggled Flashlight")
		_show_tool_popup(msg)
		active_slot = equipped_tool_slot
	else:
		active_slot = equipped_tool_slot

	_update_slot_highlights()
	_sync_to_player()
	_poll_action_state(true)


func _show_tool_popup(msg: String) -> void:
	if _popup_lbl == null:
		return
	_popup_lbl.text = msg
	_popup_lbl.visible = true
	_popup_timer = 2.2


func _process(delta: float) -> void:
	if _text_hbox != null and _hbox != null and _text_hbox.get_parent() != self and _hbox.is_inside_tree():
		_text_hbox.global_position = _hbox.global_position
		_text_hbox.size = _hbox.size
		_text_hbox.visible = is_visible_in_tree()

	if _popup_timer > 0.0:
		_popup_timer -= delta
		if _popup_timer <= 0.0 and _popup_lbl != null:
			_popup_lbl.visible = false

	_action_poll_accum += delta
	if _action_poll_accum >= 0.08:
		_action_poll_accum = 0.0
		_poll_action_state(false)


func _poll_action_state(force: bool) -> void:
	if _player == null or not is_instance_valid(_player):
		if _action_row != null:
			for c in _action_row.get_children():
				(c as Control).visible = false
		_update_slot_visuals()
		return
	if not _player.has_method("get_tool_action_state"):
		_update_slot_visuals()
		return
	var st_v: Variant = _player.call("get_tool_action_state")
	if not (st_v is Dictionary):
		_update_slot_visuals()
		return
	var st: Dictionary = st_v
	
	var s_cnt: int = int(_player.get("collectable1")) if _player != null else 0
	var c_cnt: int = int(_player.get("cooked_fruit_count")) if _player != null and "cooked_fruit_count" in _player else 0
	var flash_on: bool = bool(_player.call("is_flashlight_on")) if _player != null and _player.has_method("is_flashlight_on") else false

	var has_pole_v := bool(st.get("has_pole", true))
	var has_bucket_v := bool(st.get("has_bucket", true))
	var b_fill := int(round(float(st.get("bucket_fill", 0.0))))
	var can_place := bool(st.get("can_place", false))
	var can_drop := bool(st.get("can_drop", false))
	var can_pickup := bool(st.get("can_pickup", false))
	var pickup_lbl := str(st.get("pickup_label", "Pickup (E)"))
	var can_fill := bool(st.get("can_fill_bucket", false))
	var can_drink := bool(st.get("can_drink_bucket", false))
	var can_use_pole := bool(st.get("can_use_pole", false))
	var can_fish := bool(st.get("can_fish", false))
	var can_eat := bool(st.get("can_eat", false))
	var is_fishing_v := bool(st.get("is_fishing", false))
	var fish_bite_v := bool(st.get("fish_bite", false))
	var internal_active: int = int(st.get("active_slot", 0))

	var sig := "%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%s|%s" % [
		internal_active, 1 if has_pole_v else 0, 1 if has_bucket_v else 0, b_fill,
		1 if can_place else 0, 1 if can_drop else 0, 1 if can_eat else 0, 1 if can_pickup else 0,
		1 if can_fill else 0, 1 if can_drink else 0, 1 if can_use_pole else 0,
		1 if can_fish else 0, 1 if is_fishing_v else 0, 1 if fish_bite_v else 0,
		pickup_lbl, str(hotbar_items)
	]
	
	if not force and sig == _last_state_sig:
		return
	_last_state_sig = sig

	# --- NEW: Tell inventory to check for picked up / dropped items ---
	if _inventory_ui != null and _inventory_ui.has_method("refresh_inventory"):
		_inventory_ui.call("refresh_inventory")

	if _btn_fish != null:
		_btn_fish.visible = (can_fish or is_fishing_v)
		if is_fishing_v:
			if fish_bite_v:
				_btn_fish.text = "REEL IN! 🐟"
			else:
				_btn_fish.text = "Waiting... 🎣"
		else:
			_btn_fish.text = "Cast Line 🎣"
	if _btn_eat != null: _btn_eat.visible = can_eat
	if _btn_drop != null: _btn_drop.visible = can_drop
	if _btn_place != null: _btn_place.visible = can_place
	# World-space interactions project in 3D world space over the object, keeping hotbar uncluttered
	if _btn_use_pole != null: _btn_use_pole.visible = false
	if _btn_fill != null: _btn_fill.visible = false
	if _btn_drink != null: _btn_drink.visible = false
	if _btn_pickup != null: _btn_pickup.visible = false

	_update_slot_visuals()


func _update_slot_visuals() -> void:
	for i in 4:
		var item_id = hotbar_items[i]
		var btn: Button = _slot_buttons.get(i)
		if not btn: continue
		
		var icon_node: TextureRect = _slot_icons.get(i)
		var emoji_node: Label = _slot_emojis.get(i)
		var badge_node: Label = _slot_badges.get(i)
		
		icon_node.texture = null
		icon_node.visible = false
		if emoji_node != null:
			emoji_node.text = ""
			emoji_node.visible = false
		badge_node.text = ""

		if item_id == -1:
			continue

		var item_data: Resource = ItemManagerScript.get_item(item_id)
		if item_data == null:
			continue

		if _player != null and is_instance_valid(_player):
			badge_node.text = ItemManagerScript.get_badge_text(_player, item_id)

		var custom_tex: Texture2D = item_data.get("custom_texture") as Texture2D
		var emoji_str: String = str(item_data.get("emoji"))
		var atlas_key: String = str(item_data.get("atlas_region_name"))

		if custom_tex != null:
			icon_node.texture = custom_tex
			icon_node.visible = true
		elif emoji_str != "" and emoji_node != null:
			emoji_node.text = emoji_str
			emoji_node.visible = true
		elif atlas_key != "":
			var atlas_tex = CozyThemeScript.get_atlas_texture(atlas_key)
			if atlas_tex != null:
				icon_node.texture = atlas_tex
				icon_node.visible = true

	_update_slot_highlights()


func _update_slot_highlights() -> void:
	for i in 4:
		var btn: Button = _slot_buttons.get(i)
		if btn == null: continue
		var item_id = hotbar_items[i]
		var is_sel: bool = (item_id == active_slot and item_id != -1 and active_slot != -1)
		btn.add_theme_stylebox_override("normal", _slot_styles_active[i] if is_sel else _slot_styles_normal[i])
		btn.modulate = Color.WHITE


func _sync_to_player() -> void:
	if _player != null and is_instance_valid(_player) and _player.has_method("set_active_tool_slot"):
		_player.call("set_active_tool_slot", active_slot)


func is_point_over_hotbar(pos: Vector2) -> bool:
	if not visible:
		return false
	if get_global_rect().has_point(pos):
		return true
	if _action_row != null and _action_row.visible:
		for child in _action_row.get_children():
			var b := child as Button
			if b != null and b.visible and b.get_global_rect().has_point(pos):
				return true
	return false
