@tool
extends SceneTree

const ItemDataScript := preload("res://script/items/item_data.gd")
const ItemDatabaseScript := preload("res://script/items/item_database.gd")

func _init() -> void:
	print("[ItemGen] Starting Item Data Resource generation...")

	var dir := DirAccess.open("res://")
	if not dir.dir_exists("resources"):
		dir.make_dir("resources")
	if not dir.dir_exists("resources/items"):
		dir.make_dir("resources/items")

	var item_defs: Array[Dictionary] = [
		{
			"id": 0,
			"item_name": "Stick Bundle",
			"description": "Dry woodland sticks. Essential fuel for the campfire and crafting basic tools.",
			"emoji": "🪵",
			"atlas_region_name": "hud_stick",
			"max_stack": 7,
			"is_tool": true,
			"tool_slot": 0,
			"keep_slot_when_empty": false,
			"is_consumable": false,
			"food_value": 0.0,
			"health_value": 0.0,
			"action_hint": "Sticks Bundle (Drop with Q to place on ground)",
			"popup_msg": "Equipped Sticks bundle (Use Drop to place on ground).",
			"ground_pickup_label": "Pickup Sticks (E)"
		},
		{
			"id": 1,
			"item_name": "Harvest Pole",
			"description": "Long wooden pole with a pronged tip. Used to knock sweet forest fruits down from tall tree canopies.",
			"emoji": "🏑",
			"atlas_region_name": "hud_pole",
			"max_stack": 1,
			"is_tool": true,
			"tool_slot": 1,
			"keep_slot_when_empty": false,
			"is_consumable": false,
			"food_value": 0.0,
			"health_value": 0.0,
			"action_hint": "Harvest Pole (Tap trees to dislodge fruits)",
			"popup_msg": "Equipped Harvest Pole (Click/Tap trees to dislodge fruits).",
			"ground_pickup_label": "Pickup Harvest Pole (E)"
		},
		{
			"id": 2,
			"item_name": "Water Bucket",
			"description": "Iron-bound wooden bucket. Carries fresh water from streams to quench thirst or put out campfires.",
			"emoji": "🪣",
			"atlas_region_name": "hud_bucket",
			"max_stack": 1,
			"is_tool": true,
			"tool_slot": 2,
			"keep_slot_when_empty": false,
			"is_consumable": false,
			"food_value": 0.0,
			"health_value": 0.0,
			"action_hint": "Water Bucket (Place on ground or drink)",
			"popup_msg": "Equipped Water Bucket (Place on ground or drink).",
			"ground_pickup_label": "Pickup Bucket (E)"
		},
		{
			"id": 3,
			"item_name": "Forest Fruit",
			"description": "Crisp wild berry harvested from pine canopies. Delicious and refreshing, restores +30 Food.",
			"emoji": "🍎",
			"atlas_region_name": "hud_apple",
			"max_stack": 16,
			"is_tool": false,
			"tool_slot": -1,
			"keep_slot_when_empty": false,
			"is_consumable": true,
			"food_value": 30.0,
			"health_value": 0.0,
			"action_hint": "Forest Fruit (+30 Food)",
			"popup_msg": "Ate Forest Fruit (+30 Food)",
			"ground_pickup_label": "Pickup Fruit (E)"
		},
		{
			"id": 4,
			"item_name": "Flashlight",
			"description": "Handheld brass lantern / electric torch. Pierces dark foggy nights and deep forest shadows.",
			"emoji": "🔦",
			"atlas_region_name": "hud_flashlight",
			"max_stack": 1,
			"is_tool": true,
			"tool_slot": -1,
			"keep_slot_when_empty": true,
			"is_consumable": false,
			"food_value": 0.0,
			"health_value": 0.0,
			"action_hint": "Flashlight (Toggle light with click or F)",
			"popup_msg": "Toggled Flashlight.",
			"ground_pickup_label": "Flashlight"
		},
		{
			"id": 5,
			"item_name": "Roasted Fruit",
			"description": "Sweet fruit roasted over campfire coals. Caramelized and hearty, restores +65 Food and +15 HP.",
			"emoji": "🍖",
			"atlas_region_name": "hud_cooked_fruit",
			"max_stack": 16,
			"is_tool": false,
			"tool_slot": -1,
			"keep_slot_when_empty": false,
			"is_consumable": true,
			"food_value": 65.0,
			"health_value": 15.0,
			"action_hint": "Roasted Fruit (+65 Food, +15 HP)",
			"popup_msg": "Ate Roasted Fruit (+65 Food, +15 HP)!",
			"ground_pickup_label": "Pickup Roasted Fruit (E)"
		}
	]

	var db = ItemDatabaseScript.new()

	for d in item_defs:
		var it = ItemDataScript.new()
		it.id = d["id"]
		it.item_name = d["item_name"]
		it.description = d["description"]
		it.emoji = d["emoji"]
		it.atlas_region_name = d["atlas_region_name"]
		it.max_stack = d["max_stack"]
		it.is_tool = d["is_tool"]
		it.tool_slot = d["tool_slot"]
		it.keep_slot_when_empty = d["keep_slot_when_empty"]
		it.is_consumable = d["is_consumable"]
		it.food_value = d["food_value"]
		it.health_value = d["health_value"]
		it.action_hint = d["action_hint"]
		it.popup_msg = d["popup_msg"]
		it.ground_pickup_label = d["ground_pickup_label"]

		var file_path := "res://resources/items/item_%d_%s.tres" % [it.id, it.item_name.to_lower().replace(" ", "_")]
		var err := ResourceSaver.save(it, file_path)
		if err == OK:
			print("[ItemGen] Saved: ", file_path)
		else:
			push_error("[ItemGen] Failed to save " + file_path + " code: " + str(err))
		db.items.append(it)

	var db_err := ResourceSaver.save(db, "res://resources/item_database.tres")
	if db_err == OK:
		print("[ItemGen] Saved database: res://resources/item_database.tres")
	else:
		push_error("[ItemGen] Failed to save database code: " + str(db_err))

	print("[ItemGen] Finished successfully.")
	quit(0)
