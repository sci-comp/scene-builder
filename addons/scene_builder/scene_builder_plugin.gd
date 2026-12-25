@tool
extends EditorPlugin

const ADDON_DIR: String = "res://addons/scene_builder/"

var scene_builder_dock : SceneBuilderDock
var scene_builder_commands : SceneBuilderCommands
var scene_builder_config : SceneBuilderConfig

func _enter_tree() -> void:
	# Older versions could also be installed as a submodule, with a path of
	# res://addons/scene_builder/addons/scene_builder/
	var installed_in: String = get_script().resource_path.get_base_dir() + "/"
	if installed_in != ADDON_DIR:
		printerr("[SceneBuilderPlugin] Not started. Scene Builder is installed in %s, but it must be in %s. Submodules are no longer supported: remove the submodule, copy the inner folder to that location, then enable the plugin again." % [installed_in, ADDON_DIR])
		return

	if not _load_or_create_components(ADDON_DIR):
		return

	scene_builder_dock.update_config(scene_builder_config)
	scene_builder_commands.update_config(scene_builder_config)
	
	scene_builder_commands.items_changed.connect(scene_builder_dock.refresh_collection)
	
	add_child(scene_builder_commands)
	add_child(scene_builder_dock)

func _load_or_create_components(base_path: String) -> bool:
	scene_builder_dock = load(base_path + "scene_builder_dock.gd").new()
	scene_builder_commands = load(base_path + "scene_builder_commands.gd").new()
	
	var config_path = base_path + "scene_builder_config.tres"
	var config_script = load(base_path + "scene_builder_config.gd")
	
	if ResourceLoader.exists(config_path):
		print("[SceneBuilderPlugin] Configuration file found")
		scene_builder_config = load(config_path) as SceneBuilderConfig
		if scene_builder_config == null:
			# Not saved, so that the file can still be repaired
			printerr("[SceneBuilderPlugin] Unable to read ", config_path, ", using default settings")
			scene_builder_config = config_script.new()
	else:
		scene_builder_config = config_script.new()
		var err = ResourceSaver.save(scene_builder_config, config_path, ResourceSaver.FLAG_CHANGE_PATH)
		print("[SceneBuilderPlugin] Configuration file not found, a new one has been saved to: ", config_path)
		if err != OK:
			printerr("[SceneBuilderPlugin] Failed to save new config file")
			return false
	return true

func _exit_tree():
	if scene_builder_commands:
		scene_builder_commands.queue_free()
	if scene_builder_dock:
		scene_builder_dock.queue_free()

func _handles(object):
	return object is Node3D

func _forward_3d_gui_input(camera : Camera3D, event : InputEvent) -> AfterGUIInput:
	if scene_builder_dock == null:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	return scene_builder_dock.forward_3d_gui_input(camera, event)
