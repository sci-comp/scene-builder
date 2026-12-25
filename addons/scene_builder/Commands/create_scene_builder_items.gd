@tool
extends EditorPlugin

var path_root = "res://Data/scene_builder/"
var popup_instance: PopupPanel

# Nodes
var create_items: VBoxContainer
var collection_line_edit: LineEdit
var randomize_vertical_offset_checkbox: CheckButton
var randomize_rotation_checkbox: CheckButton
var randomize_scale_checkbox: CheckButton
var vertical_offset_spin_box_min: SpinBox
var vertical_offset_spin_box_max: SpinBox
var rotx_slider: HSlider
var roty_slider: HSlider
var rotz_slider: HSlider
var scale_spin_box_min: SpinBox
var scale_spin_box_max: SpinBox
var ok_button: Button

signal done
signal items_changed(collection_name: String)


func execute(root_dir: String):
	if !root_dir.is_empty():
		path_root = root_dir
	
	print("[Create Scene Builder Items] Requesting user input...")

	var create_items_scene_path = SceneBuilderToolbox.find_resource_with_dynamic_path("scene_builder_create_items.tscn")
	if create_items_scene_path == "":
		printerr("[Create Scene Builder Items] Could not find scene_builder_create_items.tscn")
		done.emit()
		return
	
	popup_instance = PopupPanel.new()
	add_child(popup_instance)
	# Also when dismissed by clicking elsewhere
	popup_instance.popup_hide.connect(done.emit)
	
	var create_items_scene := load(create_items_scene_path)
	create_items = create_items_scene.instantiate()
	popup_instance.add_child(create_items)
	popup_instance.call_deferred("popup_centered", Vector2(500, 300))

	collection_line_edit = create_items.get_node("Collection/LineEdit")
	randomize_vertical_offset_checkbox = create_items.get_node("Boolean/VerticalOffset")
	randomize_rotation_checkbox = create_items.get_node("Boolean/Rotation")
	randomize_scale_checkbox = create_items.get_node("Boolean/Scale")
	vertical_offset_spin_box_min = create_items.get_node("VerticalOffset/min")
	vertical_offset_spin_box_max = create_items.get_node("VerticalOffset/max")
	rotx_slider = create_items.get_node("Rotation/x")
	roty_slider = create_items.get_node("Rotation/y")
	rotz_slider = create_items.get_node("Rotation/z")
	scale_spin_box_min = create_items.get_node("Scale/min")
	scale_spin_box_max = create_items.get_node("Scale/max")
	ok_button = create_items.get_node("Okay")
	
	ok_button.pressed.connect(_on_ok_pressed)


func _on_ok_pressed():
	_add_items(EditorInterface.get_selected_paths())
	popup_instance.hide()


func _add_items(paths: PackedStringArray):
	var collection_name = collection_line_edit.text if not collection_line_edit.text.is_empty() else "Unnamed"
	
	var settings = {
		"use_random_vertical_offset": randomize_vertical_offset_checkbox.button_pressed,
		"use_random_rotation": randomize_rotation_checkbox.button_pressed,
		"use_random_scale": randomize_scale_checkbox.button_pressed,
		"random_offset_y_min": vertical_offset_spin_box_min.value,
		"random_offset_y_max": vertical_offset_spin_box_max.value,
		"random_rot_x": rotx_slider.value,
		"random_rot_y": roty_slider.value,
		"random_rot_z": rotz_slider.value,
		"random_scale_min": scale_spin_box_min.value,
		"random_scale_max": scale_spin_box_max.value
	}
	
	var database_path = path_root + "scene_builder_database.tres"
	var database = SceneBuilderDatabase.open(database_path)
	if database == null:
		printerr("[Create Scene Builder Items] Nothing was added, the database can't be read: ", database_path)
		return
	
	var result = database.add_scenes(collection_name, paths, settings, true)
	print("[Create Scene Builder Items] ", collection_name, ": ", SceneBuilderDatabase.describe_result(result))
	
	if result["added"] == 0 and result["updated"] == 0:
		return
	
	var err = database.save_database(database_path)
	if err != OK:
		printerr("[Create Scene Builder Items] Failed to save the database: ", error_string(err))
		return
	
	items_changed.emit(collection_name)
