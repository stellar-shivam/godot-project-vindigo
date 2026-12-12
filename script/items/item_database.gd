@tool
class_name ItemDatabase
extends Resource

## Database containing all registered ItemData resources in the game.
## Edit in the Inspector to view, reorder, or add items.

const ItemDataScript := preload("res://script/items/item_data.gd")

@export var items: Array[Resource] = []


func get_item(id: int) -> Resource:
	for it in items:
		if it != null and it.get("id") == id:
			return it
	return null


func get_item_by_name(p_name: String) -> Resource:
	for it in items:
		if it != null and str(it.get("item_name")).nocasecmp_to(p_name) == 0:
			return it
	return null


func add_or_update_item(p_item: Resource) -> void:
	if p_item == null:
		return
	var item_id: int = int(p_item.get("id"))
	for i in items.size():
		if items[i] != null and items[i].get("id") == item_id:
			items[i] = p_item
			return
	items.append(p_item)
