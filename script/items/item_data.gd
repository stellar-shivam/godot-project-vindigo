@tool
class_name ItemData
extends Resource

## Represents a game item managed in the editor with custom thumbnail (texture/emoji), metadata, and behavior.

@export_group("Identity")
@export var id: int = 0
@export var item_name: String = ""
@export_multiline var description: String = ""

@export_group("Visuals")
## Emoji representation (e.g. 🪵, 🏑, 🪣, 🍎, 🔦, 🍖). Used on HUD hotbar and inventory when custom_texture is unset.
@export var emoji: String = ""
## Optional custom 2D texture/thumbnail. When assigned, this image is used directly instead of emoji/atlas fallback.
@export var custom_texture: Texture2D = null
## Atlas region key in CozyTheme / ui_master_atlas (e.g. "hud_stick", "hud_bucket", etc.) for pre-baked fallback.
@export var atlas_region_name: String = ""

@export_group("Inventory Rules")
@export var max_stack: int = 1
## If true, this item can be actively held and used as a tool in hands.
@export var is_tool: bool = false
## Player active_tool_slot index (0: Stick, 1: Pole, 2: Bucket, -1: Non-tool).
@export var tool_slot: int = -1
## If true, slot is retained in inventory even when quantity reaches 0.
@export var keep_slot_when_empty: bool = false

@export_group("Consumable & Values")
@export var is_consumable: bool = false
@export var food_value: float = 0.0
@export var health_value: float = 0.0

@export_group("Hints & Prompts")
@export var action_hint: String = ""
@export var popup_msg: String = ""
@export var ground_pickup_label: String = ""


func has_custom_texture() -> bool:
	return custom_texture != null


func get_display_texture() -> Texture2D:
	if custom_texture != null:
		return custom_texture
	if atlas_region_name != "":
		var CozyThemeScript = load("res://script/ui/cozy_theme.gd")
		if CozyThemeScript != null and CozyThemeScript.has_method("get_atlas_texture"):
			return CozyThemeScript.get_atlas_texture(atlas_region_name)
	return null
