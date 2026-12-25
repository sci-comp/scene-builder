@tool
extends "test_case.gd"
## Nothing the dock does may lose the user's items, or change their scenes.


func test_clear_items_keeps_the_database() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}, "Walls": {"Rail": RAIL}})
	dock.clear_items()
	create_items("Other", [RAIL])
	await frames(5)
	check_equal(saved_items(), {"Fences": ["Post"], "Walls": ["Rail"], "Other": ["Rail"]}, "database")


func test_clear_items_during_a_reload() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	dock.reload_all_items()
	dock.clear_items()
	await frames(10)
	check(not dock._is_reloading, "the reload did not finish")
	check_equal(grid(1).get_child_count(), 1, "items in the dock")


func test_unreadable_database_is_not_overwritten() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	var file := FileAccess.open(DATABASE, FileAccess.WRITE)
	file.store_string("<<<<<<< a merge conflict")
	file.close()
	dock.load_database_from_disk()
	dock.add_scenes_to_collection("Fences", [RAIL])
	check_equal(FileAccess.get_file_as_string(DATABASE), "<<<<<<< a merge conflict", "file")


func test_preview_is_not_saved_with_the_scene() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	dock.select_item("Fences", "Post")
	var packed := PackedScene.new()
	packed.pack(root)
	var copy: Node = packed.instantiate()
	check_equal(names_of(copy.get_children()), ["Floor"], "saved nodes")
	copy.free()


func test_item_with_missing_scene_does_not_block_the_others() -> void:
	await set_up_items(["Fences"], {"Fences": {"A": POST, "B": RAIL}})
	var database: Resource = load(DATABASE)
	database.collections["Fences"]["A"]["uid"] = "uid://cq0sbtestgone1"
	database.save_database(DATABASE)
	await dock.reload_all_items()
	check_equal(grid(1).get_child_count(), 1, "items in the dock")
	dock.select_item("Fences", "B")
	dock.select_next_item()
	check_equal(dock.selected_item_name, "B", "next item")
	check_equal(saved_items(), {"Fences": ["A", "B"]}, "database")


func test_same_collection_in_two_palettes() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}}, ["Fences"])
	dock.select_item("Fences", "Post")
	for palette in 2:
		var button: Node = grid(1, palette).get_child(0)
		check_equal(button.get_child(0).self_modulate, Color.GREEN, "highlight in palette %d" % (palette + 1))


func test_create_items() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	create_items("Fences", [POST, OTHER_POST, "res://props/panel.tscn", "res://props/notes.txt"], true)
	await frames(10)
	check_equal(saved_items(), {"Fences": ["Post", "Post-n1"]}, "database")
	var post: Dictionary = load(DATABASE).get_item("Fences", "Post")
	check_equal(post["uid"], uid_of(POST), "scene of the existing item")
	check_equal(post["use_random_scale"], true, "settings of the existing item")
	check_equal(grid(1).get_child_count(), 2, "items in the dock")


func test_create_items_from_a_folder() -> void:
	await set_up_items(["Fences"], {})
	create_items("Fences", ["res://props/"], true)
	await frames(10)
	check_equal(saved_items(), {"Fences": ["Post", "Rail"]}, "database")


func create_items(collection: String, paths: Array, random_scale: bool = false) -> void:
	var known: Array = commands.get_children()
	commands.run_command_by_name("Create scene builder items")
	var command: Node = commands.get_children().filter(func(node: Node) -> bool: return not node in known)[0]
	command.collection_line_edit.text = collection
	command.randomize_scale_checkbox.button_pressed = random_scale
	if command.has_method("_add_items"):
		command._add_items(paths)
	else:
		for path: String in paths:
			command._create_resource(path)
	command.done.emit()
