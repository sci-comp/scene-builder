@tool
extends "test_case.gd"
## Needs a screen, see SCREEN in run_tests.sh.


func set_dock_width(width: int) -> void:
	# Newer Godot versions have another control between the dock and its tabs
	var tab: Control = dock.scene_builder_dock
	while not tab.get_parent() is TabContainer:
		tab = tab.get_parent()
	tab.get_parent().current_tab = tab.get_index()
	dock.scene_builder_dock.custom_minimum_size.x = width
	await frames(10)


func test_layout_follows_the_dock_width() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST, "Rail": RAIL}})
	var control: Control = dock.scene_builder_dock
	await set_dock_width(352)
	check_equal(grid(1).columns, 4, "columns at the default width")
	# Undone by hand when a user drags the splitter back
	await set_dock_width(700)
	check(control.size.x >= 700, "the dock is not wide")
	check(grid(1).columns >= 7, "columns at 700 px: %d" % grid(1).columns)
	var settings: Control = control.get_node("Settings")
	check(control.get_node("Settings/Tab").size.x > settings.size.x - 80, "the settings do not fill the dock")
	save_screenshot("wide")
	await set_dock_width(352)
	check(control.get_combined_minimum_size().x < 400, "the dock can't be made narrow again")
	save_screenshot("default")


func test_thumbnails() -> void:
	dock.clear_items()
	await set_up_items(["Fences"], {"Fences": {"Post": POST, "Rail": RAIL}})
	var images: Array = grid(1).get_children().map(func(button: Node) -> Image: return button.texture_normal.get_image())
	check_equal(images.size(), 2, "thumbnails")
	for image: Image in images:
		check(image.get_pixel(40, 40) != image.get_pixel(1, 1), "a thumbnail is empty")
	check(images[0].get_data() != images[1].get_data(), "both thumbnails are the same")
	
	# A changed scene is rendered again when the items are reloaded
	var original: String = FileAccess.get_file_as_string(POST)
	await get_tree().create_timer(1.1).timeout # File times are in seconds
	var changed: Node = load(POST).instantiate()
	changed.get_node("Mesh").scale = Vector3(1, 5, 1)
	var packed := PackedScene.new()
	packed.pack(changed)
	packed.take_over_path(POST)
	ResourceSaver.save(packed, POST)
	changed.free()
	await dock.reload_all_items()
	var image: Image = grid(1).get_child(0).texture_normal.get_image()
	check(image.get_data() != images[0].get_data(), "the thumbnail still shows the old scene")
	var file := FileAccess.open(POST, FileAccess.WRITE)
	file.store_string(original)


func save_screenshot(screenshot_name: String) -> void:
	get_tree().root.get_texture().get_image().save_png("user://%s.png" % screenshot_name)
	print("Saved ", ProjectSettings.globalize_path("user://%s.png" % screenshot_name))


func test_drag_with_the_mouse() -> void:
	await set_up_items(["Fences", "Walls"], {"Fences": {"Post": POST}})
	await set_dock_width(352)
	await drag_files_to([RAIL], dock.btns_collection_tabs[1])
	check_equal(saved_items(), {"Fences": ["Post"], "Walls": ["Rail"]}, "dropped on a collection button")
	await drag_files_to([OTHER_POST], grid(1).get_child(0))
	check_equal(saved_items(), {"Fences": ["Post", "Post-n1"], "Walls": ["Rail"]}, "dropped on an item")
	await drag_files_to([RAIL], grid(1).get_parent())
	check_equal(saved_items(), {"Fences": ["Post", "Post-n1", "Rail"], "Walls": ["Rail"]}, "dropped on empty space")


func drag_files_to(paths: Array, target: Control) -> void:
	var window: Window = target.get_window()
	var position: Vector2 = target.get_global_rect().get_center()
	# What the FileSystem dock starts a drag with
	EditorInterface.get_file_system_dock().force_drag({"type": "files", "files": PackedStringArray(paths)}, null)
	for x in [-5, 0]:
		# Godot also looks at where the real pointer is
		Input.warp_mouse(position + Vector2(x, 0))
		var motion := InputEventMouseMotion.new()
		motion.position = position + Vector2(x, 0)
		motion.global_position = motion.position
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		window.push_input(motion)
		await frames()
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = position
	release.global_position = position
	window.push_input(release)
	await frames(15)


func test_tile_with_the_mouse() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	EditorInterface.set_main_screen_editor("3D")
	dock.viewport = EditorInterface.get_editor_viewport_3d()
	dock.camera = dock.viewport.get_camera_3d()
	dock.select_item("Fences", "Post")
	await frames(10)
	
	var container: Control = dock.viewport.get_parent()
	var center: Vector2 = container.get_global_rect().get_center()
	await send_mouse(center)
	await send_mouse(center, MOUSE_BUTTON_LEFT, true)
	check(dock.is_tiling, "shift + click did not start tiling")
	for i in 5:
		await send_mouse(center + Vector2(40, -40) * (i + 1), MOUSE_BUTTON_NONE, false, MOUSE_BUTTON_MASK_LEFT, true)
	var count: int = dock.tiles.size()
	check(count > 3, "tiles: %d" % count)
	await get_tree().create_timer(0.5).timeout
	save_screenshot("tiling")
	await send_mouse(center + Vector2(200, -200), MOUSE_BUTTON_LEFT, false, 0, true)
	check_equal(placed().size(), count, "placed")
	check(not dock.is_tiling, "still tiling after the button was released")


func send_mouse(position: Vector2, button: MouseButton = MOUSE_BUTTON_NONE, pressed: bool = false, mask: int = 0, ctrl: bool = false) -> void:
	Input.warp_mouse(position)
	await frames(3)
	var event: InputEventMouse
	if button == MOUSE_BUTTON_NONE:
		event = InputEventMouseMotion.new()
	else:
		event = InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else mask
	event.shift_pressed = true
	event.ctrl_pressed = ctrl
	event.position = position
	event.global_position = position
	Input.parse_input_event(event)
	await frames(3)
