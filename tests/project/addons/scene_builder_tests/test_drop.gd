@tool
extends "test_case.gd"
## Dragging from the FileSystem dock, and removing items.


func drop(control: Control, paths: Array, type: String = "files") -> bool:
	var data: Dictionary = {"type": type, "files": PackedStringArray(paths), "from": null}
	if not dock._can_drop_scenes(Vector2.ZERO, data):
		return false
	# What Godot calls when something is dropped on this control
	control._drop_data(Vector2.ZERO, data) if control.has_method("_drop_data") else forward_drop(control, data)
	await frames(10)
	return true


func forward_drop(control: Control, data: Dictionary) -> void:
	for palette in dock.btns_collection_tabs_by_palette.size():
		var index: int = dock.btns_collection_tabs_by_palette[palette].find(control)
		if index >= 0:
			dock._drop_scenes_on_collection_button(Vector2.ZERO, data, palette, index)
			return
	dock._drop_scenes_on_selected_collection(Vector2.ZERO, data)


func test_drop_on_open_collection() -> void:
	await set_up_items(["Fences", "Walls"], {"Fences": {"Post": [POST, {"use_random_scale": true}]}})
	check(await drop(grid(1), [POST, OTHER_POST, RAIL]), "the drop was refused")
	check_equal(saved_items(), {"Fences": ["Post", "Post-n1", "Rail"]}, "database")
	check_equal(load(DATABASE).get_item("Fences", "Post")["use_random_scale"], true, "settings of the existing item")
	check_equal(load(DATABASE).get_item("Fences", "Rail")["use_random_scale"], false, "settings of a new item")
	check_equal(grid(1).get_child_count(), 3, "items in the dock")
	dock.on_item_icon_clicked("Rail")
	check_equal(dock.selected_item_name, "Rail", "item selected by a click")


func test_drop_on_collection_button() -> void:
	await set_up_items(["Fences", "Walls"], {"Fences": {"Post": POST}}, ["Other"])
	await drop(dock.btns_collection_tabs_by_palette[0][1], [RAIL])
	await drop(dock.btns_collection_tabs_by_palette[1][0], [POST])
	check_equal(saved_items(), {"Fences": ["Post"], "Walls": ["Rail"], "Other": ["Post"]}, "database")
	check_equal(grid(2).get_child_count(), 1, "items in the dock")
	check_equal(dock.selected_collection_name, "Fences", "open collection")


func test_drop_folder() -> void:
	await set_up_items(["Fences"], {})
	await drop(grid(1), ["res://props/"], "files_and_dirs")
	# Not the subfolder, the Control scene, or the text file
	check_equal(saved_items(), {"Fences": ["Post", "Rail"]}, "database")


func test_only_scenes_are_found_in_folders() -> void:
	ResourceSaver.save(BoxMesh.new(), "res://props/mesh_test.res")
	EditorInterface.get_resource_filesystem().update_file("res://props/mesh_test.res")
	var toolbox: GDScript = load(addon + "scene_builder_toolbox.gd")
	check_equal(toolbox.find_scene_files(["res://props/"]), PackedStringArray([POST, RAIL, "res://props/panel.tscn"]), "scenes")
	remove_file("res://props/mesh_test.res")


func test_drop_after_clearing_the_items() -> void:
	await set_up_items(["Walls", "Fences"], {"Fences": {"Post": POST}})
	dock.select_collection(1)
	dock.clear_items()
	await drop(grid(2), [RAIL])
	check_equal(saved_items(), {"Fences": ["Post", "Rail"]}, "database")
	check_equal(grid(2).get_child_count(), 2, "items in the dock")


func test_drop_on_unnamed_collection() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	await drop(dock.btns_collection_tabs_by_palette[0][5], [RAIL])
	check_equal(saved_items(), {"Fences": ["Post"]}, "database")


func test_other_files_are_refused() -> void:
	check(not await drop(grid(1), ["res://props/notes.txt"]), "a text file was accepted")
	check(not dock._can_drop_scenes(Vector2.ZERO, {"type": "nodes", "nodes": []}), "a node was accepted")
	check(not dock._can_drop_scenes(Vector2.ZERO, "text"), "text was accepted")


func test_drop_during_reload() -> void:
	await set_up_items(["Fences"], {})
	dock.reload_all_items()
	dock.add_scenes_to_collection("Fences", [RAIL])
	await frames(20)
	check_equal(grid(1).get_child_count(), 1, "items in the dock")


func test_remove_item() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST, "Rail": RAIL}})
	dock.select_item("Fences", "Post")
	dock.confirm_remove_item("Fences", "Post")
	await frames()
	check_equal(saved_items(), {"Fences": ["Post", "Rail"]}, "database before confirming")
	var dialog: ConfirmationDialog = dock.base_control.get_child(-1)
	dialog.get_ok_button().pressed.emit()
	await frames(10)
	check_equal(saved_items(), {"Fences": ["Rail"]}, "database")
	check_equal(grid(1).get_child_count(), 1, "items in the dock")
	check(not dock.placement_mode_enabled, "still placing the removed item")
	check(FileAccess.file_exists(POST), "the scene file was deleted")
	check(not is_instance_valid(dialog), "the dialog was not freed")
