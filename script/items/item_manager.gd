@tool
extends Node

## Global Autoload & Static Item Resource Manager.
## Provides runtime lookup, badge formatting, consumption logic, and editor-managed ItemData resources.

const ItemDataScript := preload("res://script/items/item_data.gd")
const ItemDatabaseScript := preload("res://script/items/item_database.gd")

const DATABASE_PATH := "res://resources/item_database.tres"
const ITEMS_DIR := "res://resources/items/"

static var _instance: ItemManager = null
static var _cached_db: Resource = null
static var _items_by_id: Dictionary = {}

@export var database: Resource = null


func _init() -> void:
	_instance = self
	_load_database()


func _ready() -> void:
	_instance = self
	if database == null:
		_load_database()
	_rebuild_cache()


static func get_instance() -> ItemManager:
	return _instance


static func get_database() -> Resource:
	if _instance != null and _instance.database != null:
		return _instance.database
	if _cached_db == null:
		_load_database_static()
	return _cached_db


static func _load_database_static() -> void:
	if ResourceLoader.exists(DATABASE_PATH):
		_cached_db = load(DATABASE_PATH)
	if _cached_db == null:
		_cached_db = ItemDatabaseScript.new()
		var dir := DirAccess.open(ITEMS_DIR)
		if dir != null:
			dir.list_dir_begin()
			var fn := dir.get_next()
			while fn != "":
				if not dir.current_is_dir() and fn.ends_with(".tres"):
					var res := load(ITEMS_DIR + fn)
					if res != null and _cached_db.has_method("add_or_update_item"):
						_cached_db.call("add_or_update_item", res)
				fn = dir.get_next()
	_rebuild_cache_static()


func _load_database() -> void:
	if database != null:
		_rebuild_cache()
		return
	if ResourceLoader.exists(DATABASE_PATH):
		database = load(DATABASE_PATH)
	if database == null:
		database = ItemDatabaseScript.new()
		var dir := DirAccess.open(ITEMS_DIR)
		if dir != null:
			dir.list_dir_begin()
			var fn := dir.get_next()
			while fn != "":
				if not dir.current_is_dir() and fn.ends_with(".tres"):
					var res := load(ITEMS_DIR + fn)
					if res != null and database.has_method("add_or_update_item"):
						database.call("add_or_update_item", res)
				fn = dir.get_next()
	_cached_db = database
	_rebuild_cache()


static func _rebuild_cache_static() -> void:
	_items_by_id.clear()
	if _cached_db != null and "items" in _cached_db:
		for it in _cached_db.get("items"):
			if it != null:
				_items_by_id[int(it.get("id"))] = it


func _rebuild_cache() -> void:
	_items_by_id.clear()
	var db := database if database != null else _cached_db
	if db != null and "items" in db:
		for it in db.get("items"):
			if it != null:
				_items_by_id[int(it.get("id"))] = it


static func get_item(id: int) -> Resource:
	if _items_by_id.has(id):
		return _items_by_id[id]
	var db := get_database()
	if db != null and db.has_method("get_item"):
		var it = db.call("get_item", id)
		if it != null:
			_items_by_id[id] = it
			return it
	return null


static func get_item_by_name(p_name: String) -> Resource:
	var db := get_database()
	if db != null and db.has_method("get_item_by_name"):
		return db.call("get_item_by_name", p_name)
	return null


static func get_all_items() -> Array:
	var db := get_database()
	if db != null and "items" in db:
		return db.get("items")
	return []


static func is_item_owned(player: Node, item_id: int) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	match item_id:
		0: # Stick
			var s := int(player.get("collectable1")) if "collectable1" in player else 0
			var item_data := get_item(0)
			if item_data != null and bool(item_data.get("keep_slot_when_empty")):
				return true
			return s > 0
		1: # Pole
			return bool(player.get("has_pole")) if "has_pole" in player else false
		2: # Bucket
			return bool(player.get("has_bucket")) if "has_bucket" in player else false
		3: # Fruit
			var f := int(player.get("fruit_count")) if "fruit_count" in player else 0
			return f > 0
		4: # Flashlight
			return true
		5: # Cooked Fruit
			var c := int(player.get("cooked_fruit_count")) if "cooked_fruit_count" in player else 0
			return c > 0
		6: # Fishing Rod
			return bool(player.get("has_fishing_rod")) if "has_fishing_rod" in player else true
		7: # Raw Fish
			var rf := int(player.get("raw_fish_count")) if "raw_fish_count" in player else 0
			return rf > 0
		8: # Cooked Fish
			var cf := int(player.get("cooked_fish_count")) if "cooked_fish_count" in player else 0
			return cf > 0
		_:
			return false


static func get_badge_text(player: Node, item_id: int) -> String:
	if player == null or not is_instance_valid(player):
		return ""
	match item_id:
		0:
			var s_cnt: int = int(player.get("collectable1")) if "collectable1" in player else 0
			return "%d/7" % s_cnt
		1:
			var has_pole: bool = bool(player.get("has_pole")) if "has_pole" in player else false
			return "1" if has_pole else "0"
		2:
			var has_b: bool = bool(player.get("has_bucket")) if "has_bucket" in player else false
			if not has_b:
				return "OUT"
			var b_fill: int = int(round(float(player.get("bucket_fill")))) if "bucket_fill" in player else 0
			return "%d%%" % b_fill
		3:
			var f_cnt: int = int(player.get("fruit_count")) if "fruit_count" in player else 0
			return "%d" % f_cnt
		4:
			var flash_on: bool = bool(player.call("is_flashlight_on")) if player.has_method("is_flashlight_on") else false
			return "ON" if flash_on else "OFF"
		5:
			var c_cnt: int = int(player.get("cooked_fruit_count")) if "cooked_fruit_count" in player else 0
			return "%d" % c_cnt
		6:
			var has_rod: bool = bool(player.get("has_fishing_rod")) if "has_fishing_rod" in player else true
			return "1" if has_rod else "0"
		7:
			var rf_cnt: int = int(player.get("raw_fish_count")) if "raw_fish_count" in player else 0
			return "%d" % rf_cnt
		8:
			var cf_cnt: int = int(player.get("cooked_fish_count")) if "cooked_fish_count" in player else 0
			return "%d" % cf_cnt
		_:
			return ""


static func use_item(player: Node, item_id: int) -> Dictionary:
	var item_data := get_item(item_id)
	var res := { "success": false, "message": "", "consumed": false }
	if player == null or not is_instance_valid(player):
		res.message = "No player active."
		return res
	if item_data == null:
		res.message = "Unknown item."
		return res

	var item_name: String = str(item_data.get("item_name"))
	var food_val: float = float(item_data.get("food_value"))
	var health_val: float = float(item_data.get("health_value"))

	match item_id:
		3: # Fruit
			if player.has_method("eat_fruit"):
				var ate: bool = bool(player.call("eat_fruit"))
				res.success = ate
				res.consumed = ate
				res.message = ("Ate %s (+%d Food)" % [item_name, int(food_val)]) if ate else "No fruits in pouch"
		4: # Flashlight
			if player.has_method("toggleFlashlight"):
				player.call("toggleFlashlight")
				var on: bool = bool(player.call("is_flashlight_on")) if player.has_method("is_flashlight_on") else false
				res.success = true
				res.message = "Flashlight %s." % ("ON" if on else "OFF")
		5: # Cooked Fruit
			if player.has_method("eat_cooked_fruit"):
				var ate: bool = bool(player.call("eat_cooked_fruit"))
				res.success = ate
				res.consumed = ate
				res.message = ("Ate %s (+%d Food, +%d HP)!" % [item_name, int(food_val), int(health_val)]) if ate else "No roasted fruits in pouch"
		7: # Raw Fish
			if player.has_method("eat_raw_fish"):
				var ate: bool = bool(player.call("eat_raw_fish"))
				res.success = ate
				res.consumed = ate
				res.message = ("Ate %s (+%d Food, +%d HP)" % [item_name, int(food_val), int(health_val)]) if ate else "No raw fish in pouch"
		8: # Cooked Fish
			if player.has_method("eat_cooked_fish"):
				var ate: bool = bool(player.call("eat_cooked_fish"))
				res.success = ate
				res.consumed = ate
				res.message = ("Ate %s (+%d Food, +%d HP)!" % [item_name, int(food_val), int(health_val)]) if ate else "No cooked fish in pouch"
		0, 1, 2, 6: # Tool slots (0: Stick, 1: Pole, 2: Bucket, 6: Fishing Rod)
			if player.has_method("set_active_tool_slot"):
				var tool_slot_idx: int = int(item_data.get("tool_slot"))
				var slot: int = tool_slot_idx if tool_slot_idx >= 0 else item_id
				player.call("set_active_tool_slot", slot)
				res.success = true
				var p_msg := str(item_data.get("popup_msg"))
				var a_hint := str(item_data.get("action_hint"))
				res.message = p_msg if p_msg != "" else a_hint
		_:
			res.message = str(item_data.get("description"))
	return res
