@tool
extends "test_case.gd"


func start_placement(settings: Dictionary = {}) -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": [POST, settings]}})
	dock.select_item("Fences", "Post")
	await get_tree().physics_frame
	await frames()


func placed(parent: Node = root) -> Array:
	return parent.get_children().filter(func(node: Node) -> bool: return node.scene_file_path == POST)


func test_place_undo_redo() -> void:
	await start_placement()
	check_near(dock.preview_instance.global_position, Vector3(3, 0, 4), "preview position")
	click()
	check_equal(names_of(placed()), ["Post"], "placed")
	check_near(placed()[0].global_position, Vector3(3, 0, 4), "position")
	check_equal(placed()[0].owner, root, "owner")
	click()
	check_equal(names_of(placed()), ["Post", "Post-n1"], "placed twice")
	undo_history().undo()
	check_equal(placed().size(), 1, "after undo")
	undo_history().redo()
	check_equal(names_of(placed()), ["Post", "Post-n1"], "after redo")
	check_equal(placed()[1].owner, root, "owner after redo")


func test_place_under_scaled_parent() -> void:
	await start_placement()
	var parent: Node3D = add_node(Node3D.new(), "Parent")
	parent.scale = Vector3(2, 2, 2)
	parent.position = Vector3(5, 0, 0)
	dock.set_parent_node(NodePath("Parent"))
	click()
	check_equal(placed(parent).size(), 1, "placed")
	var item: Node3D = placed(parent)[0]
	check_near(item.global_transform.basis.get_scale(), Vector3.ONE, "global scale")
	check_near(item.global_position, Vector3(3, 0, 4), "global position")
	undo_history().undo()
	check_equal(placed(parent).size(), 0, "after undo")


func test_surface_normal_keeps_scale() -> void:
	await start_placement({"use_random_scale": true, "random_scale_min": 2.0, "random_scale_max": 2.0})
	for orientation: String in ["x", "y", "z"]:
		dock.get("btn_surface_normal_" + orientation).button_pressed = true
		dock.btn_use_surface_normal.button_pressed = true
		await frames(30)
		check_near(dock.preview_instance.basis.get_scale(), Vector3(2, 2, 2), "scale, orientation " + orientation)
	dock.btn_surface_normal_y.button_pressed = true


func test_offset_is_applied_once() -> void:
	await start_placement()
	press_key(KEY_1, true)
	move_mouse(Vector2(200, 0))
	press_key(KEY_1, true)
	await frames()
	check_near(dock.preview_instance.global_position, Vector3(5, 0, 4), "after 2 m")
	press_key(KEY_1, true)
	move_mouse(Vector2(100, 0))
	check_near(dock.preview_instance.global_position, Vector3(6, 0, 4), "after 1 m more")
	press_key(KEY_1, true)
	await frames()
	check_near(dock.preview_instance.global_position, Vector3(6, 0, 4), "after leaving the mode")


func test_right_click_cancels_offset() -> void:
	await start_placement()
	press_key(KEY_2, true)
	move_mouse(Vector2(200, 0))
	press_mouse(MOUSE_BUTTON_RIGHT)
	await frames()
	check_near(dock.preview_instance.global_position, Vector3(3, 0, 4), "position")


func test_rotation_and_scale_modes() -> void:
	await start_placement()
	press_key(KEY_2)
	move_mouse(Vector2(100, 0)) # 1 radian
	check_near(dock.preview_instance.basis.z, Vector3(sin(1), 0, cos(1)), "rotated")
	press_mouse(MOUSE_BUTTON_LEFT)
	check(not dock.is_transform_mode_enabled(), "left click did not end the mode")
	press_key(KEY_4)
	move_mouse(Vector2(100, 0))
	check_near(dock.preview_instance.scale, Vector3(2, 2, 2), "scaled")
	press_mouse(MOUSE_BUTTON_RIGHT)
	check_near(dock.preview_instance.scale, Vector3.ONE, "scale after cancel")
	check_near(dock.preview_instance.basis.z, Vector3(sin(1), 0, cos(1)), "rotation after cancel")
	press_key(KEY_BRACKETRIGHT)
	check_near(dock.preview_instance.basis.z, Vector3(cos(1), 0, -sin(1)), "rotated by 90 degrees")
	press_key(KEY_5)
	check_near(dock.preview_instance.basis.z, Vector3(0, 0, 1), "after reset")


func test_rotation_snaps() -> void:
	await start_placement()
	dock.checkbox_snap_enabled.button_pressed = true
	press_key(KEY_2)
	move_mouse(Vector2(28, 0)) # 16 degrees
	var angle: float = deg_to_rad(15)
	check_near(dock.preview_instance.basis.z, Vector3(sin(angle), 0, cos(angle)), "rotation")


func test_keys_do_nothing_outside_placement_mode() -> void:
	for key: Key in [KEY_1, KEY_4, KEY_5, KEY_BRACKETLEFT, KEY_ESCAPE]:
		press_key(key)
	check(not dock.is_transform_mode_enabled(), "a transform mode was started")


func test_mouse_works_with_hotkeys_disabled() -> void:
	await start_placement()
	dock.config.disable_hotkeys = true
	press_key(KEY_1)
	check(not dock.is_transform_mode_enabled(), "a key was handled")
	click()
	dock.config.disable_hotkeys = false
	check_equal(placed().size(), 1, "placed")


func test_excluded_bodies_do_not_accumulate() -> void:
	await start_placement()
	await frames(50)
	check_equal(dock.preview_instance_rid_array.size(), 1, "excluded bodies")


func test_place_at_origin() -> void:
	await start_placement()
	aim_at(Vector3.ZERO)
	dock.preview_instance.global_position = Vector3(9, 9, 9)
	await frames()
	check_near(dock.preview_instance.global_position, Vector3.ZERO, "preview position")
	click()
	check_equal(placed().size(), 1, "placed")


func test_release_off_the_surface_still_places() -> void:
	await start_placement()
	press_mouse(MOUSE_BUTTON_LEFT, true)
	aim_at(Vector3(1000, 0, 0))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(placed().size(), 1, "placed")


func test_plane() -> void:
	await start_placement()
	dock.btn_enable_plane.button_pressed = true
	dock.spinbox_plane_y_pos.value = -2.5
	check_equal(dock.spinbox_plane_y_pos.value, -2.5, "height")
	dock.option_plane_mode.selected = 2 # Ignore colliders
	dock.btn_use_surface_normal.button_pressed = true
	await frames()
	check_near(dock.preview_instance.global_position, Vector3(3, -2.5, 4), "on the plane")
	dock.option_plane_mode.selected = 1 # Closest wins
	await frames()
	check_near(dock.preview_instance.global_position, Vector3(3, 0, 4), "on the floor")
	# Looking up, away from both
	camera.global_basis = Basis(Vector3.RIGHT, PI / 2)
	for mode in 3:
		dock.option_plane_mode.selected = mode
		check(dock.perform_raycast_with_exclusion([] as Array[RID]).is_empty(), "hit while looking away, mode %d" % mode)
	dock.option_plane_mode.selected = 0
	dock.spinbox_plane_y_pos.value = 0


func test_uses_the_viewport_under_the_mouse() -> void:
	await start_placement()
	var second_camera: Camera3D = EditorInterface.get_editor_viewport_3d(1).get_camera_3d()
	var event := InputEventMouseMotion.new()
	dock.forward_3d_gui_input(second_camera, event)
	check_equal(dock.viewport, second_camera.get_viewport(), "viewport")
	check_equal(dock.camera, second_camera, "camera")


func test_deleting_the_preview_ends_placement() -> void:
	await start_placement()
	dock.preview_instance.free()
	await frames()
	check(not dock.placement_mode_enabled, "still in placement mode")


func test_fence() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	var path: Path3D = add_node(Path3D.new(), "Path")
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(Vector3(0, 0, -11))
	select([path])
	dock.place_fence()
	# The post is 4 m wide
	check_equal(placed(path).size(), 3, "posts")
	undo_history().undo()
	check_equal(placed(path).size(), 0, "after undo")
	undo_history().redo()
	check_equal(placed(path).size(), 3, "after redo")


func test_fence_after_switching_scenes() -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": POST}})
	await open_scene("res://other.tscn")
	root = EditorInterface.get_edited_scene_root()
	var path: Path3D = add_node(Path3D.new(), "Path")
	path.curve = Curve3D.new()
	path.curve.add_point(Vector3.ZERO)
	path.curve.add_point(Vector3(0, 0, -11))
	select([path])
	dock.place_fence()
	check_equal(placed(path).size(), 3, "posts")
	for post: Node in placed(path):
		check_equal(post.owner, root, "owner")
	root.remove_child(path)
	path.queue_free()


func test_parent_must_be_a_node_3d() -> void:
	var node: Node = add_node(Node.new(), "Plain")
	var data: Dictionary = {"type": "nodes", "nodes": [node.get_path()]}
	check(not dock.btn_parent_node_selector._can_drop_data(Vector2.ZERO, data), "a plain Node was accepted")
	var node_3d: Node = add_node(Node3D.new(), "Good")
	data["nodes"] = [node_3d.get_path()]
	check(dock.btn_parent_node_selector._can_drop_data(Vector2.ZERO, data), "a Node3D was refused")
	dock.btn_parent_node_selector._drop_data(Vector2.ZERO, data)
	check_equal(dock.selected_parent_node, node_3d, "parent")
	dock.set_parent_node(NodePath("Plain"))
	check_equal(dock.selected_parent_node, root, "parent after a plain Node")
