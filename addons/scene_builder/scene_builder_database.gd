@tool
extends Resource
class_name SceneBuilderDatabase


## Dictionary structure: collections[collection_name][item_name] = item_data_dict
@export var collections: Dictionary = {}


## Reads the database from disk. Returns a new one if there is no file yet, or null if
## there is a file that can't be read. Never save in that case, its contents would be lost.
static func open(path: String) -> SceneBuilderDatabase:
	if not FileAccess.file_exists(path):
		return SceneBuilderDatabase.new()
	
	# CACHE_MODE_REPLACE would return the previous version of an unreadable file, and
	# doesn't reset properties that are missing from the file
	var database := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SceneBuilderDatabase
	if database == null:
		return null
	
	# The Inspector may be showing the cached instance, so keep using that one
	var cached := ResourceLoader.get_cached_ref(path) as SceneBuilderDatabase
	if cached:
		cached.collections = database.collections
		return cached
	database.take_over_path(path)
	return database


## Adds one item per scene. If a scene is already in the collection, then its
## settings are only changed when update_existing is true.
func add_scenes(collection_name: String, scene_paths: PackedStringArray, settings: Dictionary = {}, update_existing: bool = false) -> Dictionary:
	var result: Dictionary = {"added": 0, "updated": 0, "unchanged": 0, "skipped": []}
	
	for path in scene_paths:
		var problem: String = _find_scene_problem(path)
		if problem != "":
			result["skipped"].append("%s (%s)" % [path.get_file(), problem])
			continue
		
		var uid: String = ResourceUID.id_to_text(ResourceLoader.get_resource_uid(path))
		var existing_name: String = _find_item_name(collection_name, uid)
		if existing_name == "":
			# Another scene may have the same file name
			var item_name: String = path.get_file().get_basename()
			item_name = SceneBuilderToolbox.increment_name_until_unique(item_name, get_collection(collection_name).keys())
			add_item(collection_name, item_name, uid, settings)
			result["added"] += 1
		elif update_existing:
			add_item(collection_name, existing_name, uid, settings)
			result["updated"] += 1
		else:
			result["unchanged"] += 1
	
	return result


## Describes the result of add_scenes() for the user.
static func describe_result(result: Dictionary) -> String:
	var parts: PackedStringArray = ["%d added" % result["added"]]
	if result["updated"] > 0:
		parts.append("%d updated" % result["updated"])
	if result["unchanged"] > 0:
		parts.append("%d already there" % result["unchanged"])
	if not result["skipped"].is_empty():
		parts.append("%d skipped: %s" % [result["skipped"].size(), ", ".join(result["skipped"])])
	return ", ".join(parts)


func _find_item_name(collection_name: String, uid: String) -> String:
	var collection: Dictionary = get_collection(collection_name)
	for item_name: String in collection:
		if collection[item_name].get("uid", "") == uid:
			return item_name
	return ""


static func _find_scene_problem(path: String) -> String:
	if not SceneBuilderToolbox.is_scene_file(path):
		return "not a scene"
	
	var packed_scene: PackedScene = load(path) as PackedScene
	if packed_scene == null or not packed_scene.can_instantiate():
		return "could not be loaded"
	
	if ResourceLoader.get_resource_uid(path) == ResourceUID.INVALID_ID:
		return "has no UID, open and save the scene first"
	
	var instance: Node = packed_scene.instantiate()
	if instance == null:
		return "could not be loaded"
	var is_node_3d: bool = instance is Node3D
	instance.free()
	return "" if is_node_3d else "root is not a Node3D"


func add_item(collection_name: String, item_name: String, uid: String, settings: Dictionary = {}) -> void:
	if not collections.has(collection_name):
		collections[collection_name] = {}
	
	collections[collection_name][item_name] = {
		"uid": uid,
		"use_random_vertical_offset": settings.get("use_random_vertical_offset", false),
		"use_random_rotation": settings.get("use_random_rotation", false),
		"use_random_scale": settings.get("use_random_scale", false),
		"random_offset_y_min": settings.get("random_offset_y_min", 0.0),
		"random_offset_y_max": settings.get("random_offset_y_max", 0.0),
		"random_rot_x": settings.get("random_rot_x", 0.0),
		"random_rot_y": settings.get("random_rot_y", 360.0),
		"random_rot_z": settings.get("random_rot_z", 0.0),
		"random_scale_min": settings.get("random_scale_min", 0.9),
		"random_scale_max": settings.get("random_scale_max", 1.1)
	}


func remove_item(collection_name: String, item_name: String) -> bool:
	if collections.has(collection_name) and collections[collection_name].has(item_name):
		collections[collection_name].erase(item_name)
		# Remove collection if empty
		if collections[collection_name].is_empty():
			collections.erase(collection_name)
		return true
	return false


func get_collection(collection_name: String) -> Dictionary:
	return collections.get(collection_name, {})


func get_item(collection_name: String, item_name: String) -> Dictionary:
	var collection = get_collection(collection_name)
	return collection.get(item_name, {})


func has_collection(collection_name: String) -> bool:
	return collections.has(collection_name) and not collections[collection_name].is_empty()


func has_item(collection_name: String, item_name: String) -> bool:
	return collections.has(collection_name) and collections[collection_name].has(item_name)


func get_collection_names() -> Array[String]:
	var names: Array[String] = []
	for key in collections.keys():
		names.append(key)
	return names


func get_item_names(collection_name: String) -> Array[String]:
	var names: Array[String] = []
	var collection = get_collection(collection_name)
	for key in collection.keys():
		names.append(key)
	return names


func save_database(path: String) -> Error:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	return ResourceSaver.save(self, path)


## Debug helper
func print_database_stats() -> void:
	print("[SceneBuilderDatabase] Collections: ", collections.size())
	for collection_name in collections.keys():
		var item_count = collections[collection_name].size()
		print("  - ", collection_name, ": ", item_count, " items")
