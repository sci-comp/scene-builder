@tool
extends "test_case.gd"
## The project is new, so these see what a user sees when they first install the addon.


func test_loads_on_first_launch() -> void:
	check(dock != null, "the dock was not created")
	check(commands != null, "the commands were not created")
	check(dock != null and dock.all_collection_names.size() == 5, "the collection names were not loaded")
	check(FileAccess.file_exists(DATA + "collection_names.tres"), "collection_names.tres was not created")


func test_config_is_shared() -> void:
	check(dock.config == commands.config, "the dock and the commands have different configs")


func test_disable_hotkeys_keeps_other_settings() -> void:
	var path: String = addon + "scene_builder_config.tres"
	commands.config.root_dir = "res://Custom/"
	dock.btn_disable_hotkeys.button_pressed = true
	dock.disable_hotkeys()
	var saved: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var saved_dir: String = saved.root_dir
	commands.config.root_dir = DATA
	check_equal(saved.disable_hotkeys, true, "disable_hotkeys in the file")
	check_equal(saved_dir, "res://Custom/", "root_dir in the file")
	check_equal(commands.config.disable_hotkeys, true, "disable_hotkeys seen by the commands")
	dock.btn_disable_hotkeys.button_pressed = false
	dock.disable_hotkeys()


func test_reload_after_plugin_is_enabled_again() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	var plugin: String = addon + "plugin.cfg"
	dock.select_item("Fences", "Post")
	EditorInterface.set_plugin_enabled(plugin, false)
	await frames(5)
	check_equal(root.get_node_or_null("SceneBuilderTemp"), null, "preview after disabling the plugin")
	EditorInterface.set_plugin_enabled(plugin, true)
	await get_tree().create_timer(1.0).timeout
	dock = find_by_script(get_tree().root, addon + "scene_builder_dock.gd")
	check(dock != null, "the dock was not created again")
	check_equal(grid(1).get_child_count(), 1, "items in the dock")
