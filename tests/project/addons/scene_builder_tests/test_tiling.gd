@tool
extends "test_case.gd"
## The post is 4 m along x, and 1 m along the others.


func start_drag(target: Vector3, ctrl: bool = false) -> void:
	press_mouse(MOUSE_BUTTON_LEFT, true, true, ctrl)
	aim_at(target)
	await frames()


func positions() -> Array:
	return placed().map(func(node: Node3D) -> Vector3: return node.global_position.snappedf(0.01))


func previews() -> int:
	return root.get_node("SceneBuilderTemp").get_child_count()


func test_tile_line() -> void:
	await start_placement()
	await start_drag(Vector3(15.5, 0, 5))
	check_equal(previews(), 4, "previews")
	check_equal(placed().size(), 0, "placed before the button is released")
	press_mouse(MOUSE_BUTTON_LEFT, false, true)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(7, 0, 4), Vector3(11, 0, 4), Vector3(15, 0, 4)], "positions")
	check_equal(names_of(placed()), ["Post", "Post-n1", "Post-n2", "Post-n3"], "names")
	check_equal(placed()[3].owner, root, "owner")
	check_equal(previews(), 1, "previews after placing")
	undo_history().undo()
	check_equal(placed().size(), 0, "after one undo")
	undo_history().redo()
	check_equal(placed().size(), 4, "after redo")


func test_tile_backwards_and_shrink() -> void:
	await start_placement()
	await start_drag(Vector3(3, 0, -6))
	check_equal(previews(), 11, "previews")
	aim_at(Vector3(3, 0, 2))
	await frames()
	check_equal(previews(), 3, "previews after going back")
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(3, 0, 3), Vector3(3, 0, 2)], "positions")


func test_tile_area() -> void:
	await start_placement()
	await start_drag(Vector3(11, 0, 6), true)
	press_mouse(MOUSE_BUTTON_LEFT, false, true, true)
	check_equal(placed().size(), 9, "placed")
	check(positions().has(Vector3(11, 0, 6)), "no item in the corner")


func test_tile_without_dragging_places_one() -> void:
	await start_placement()
	await start_drag(Vector3(3, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false, true)
	check_equal(positions(), [Vector3(3, 0, 4)], "positions")


func test_tile_cancel() -> void:
	await start_placement()
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_RIGHT)
	check_equal(previews(), 1, "previews after right click")
	press_mouse(MOUSE_BUTTON_LEFT, false)
	aim_at(Vector3(3, 0, 4))
	await start_drag(Vector3(15, 0, 4))
	press_key(KEY_ESCAPE)
	check_equal(previews(), 1, "previews after escape")
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(placed().size(), 0, "placed")
	check(dock.placement_mode_enabled, "placement mode ended")


func test_tile_rotated_item() -> void:
	await start_placement()
	press_key(KEY_BRACKETRIGHT)
	await start_drag(Vector3(3, 0, 12))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(3, 0, 8), Vector3(3, 0, 12)], "positions")
	check_near(placed()[2].basis.x, placed()[0].basis.x, "rotation")


func test_tile_gap_and_snap() -> void:
	await start_placement()
	dock.spinbox_tile_gap.value = 0.5
	await start_drag(Vector3(7.5, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(7.5, 0, 4)], "with a gap")
	undo_history().undo()
	dock.spinbox_tile_gap.value = 0.02
	dock.checkbox_snap_enabled.button_pressed = true
	aim_at(Vector3(3.2, 0, 4.1))
	await frames()
	await start_drag(Vector3(11, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(7, 0, 4), Vector3(11, 0, 4)], "rounded to the grid")
	undo_history().undo()
	# 4.4 m would overlap in a grid of 4 m
	dock.spinbox_tile_gap.value = 0.4
	aim_at(Vector3(3, 0, 4))
	await frames()
	await start_drag(Vector3(8, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(8, 0, 4)], "rounded up")
	dock.spinbox_tile_gap.value = 0


func test_tile_follows_the_ground() -> void:
	var slope: Node3D = add_box("Slope", Vector3(40, 1, 20), Vector3(0, 5, 0))
	slope.rotation.z = deg_to_rad(20)
	await start_placement()
	await start_drag(Vector3(11, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check(placed().size() >= 3, "placed: %d" % placed().size())
	for node: Node3D in placed():
		var expected: float = 5 + 0.5 / cos(deg_to_rad(20)) + tan(deg_to_rad(20)) * node.position.x
		check(absf(node.position.y - expected) < 0.01, "height at x = %s is %s, not %s" % [node.position.x, node.position.y, expected])


func heights() -> Array:
	return placed().map(func(node: Node3D) -> float: return snappedf(node.global_position.y, 0.01))


func test_tile_below_a_ceiling() -> void:
	add_box("Ceiling", Vector3(100, 0.2, 100), Vector3(0, 3, 0))
	await start_placement()
	camera.global_position.y = 2.5
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(heights(), [0.0, 0.0, 0.0, 0.0], "heights")


func test_tile_over_a_crate() -> void:
	# Solid down to the floor, so the item can't be below it
	add_box("Crate", Vector3(2, 1.5, 2), Vector3(11, 0.75, 4))
	await start_placement()
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(heights(), [0.0, 0.0, 1.5, 0.0], "heights")


func test_tile_along_a_bridge() -> void:
	# 20 cm thick, 25 degrees steep, and nothing but air below
	var bridge: Node3D = add_box("Bridge", Vector3(40, 0.2, 4), Vector3(0, 3, 4))
	bridge.rotation.z = deg_to_rad(25)
	await start_placement()
	await start_drag(Vector3(11, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(placed().size(), 3, "placed")
	for node: Node3D in placed():
		var expected: float = 3 + 0.1 / cos(deg_to_rad(25)) + tan(deg_to_rad(25)) * node.position.x
		check(absf(node.position.y - expected) < 0.01, "height at x = %s is %s, not %s" % [node.position.x, node.position.y, expected])


func test_tile_from_the_floor_onto_a_ramp() -> void:
	# Its lower end touches the floor at x = 5. The post is 1 m tall, and has no room below.
	var ramp: Node3D = add_box("Ramp", Vector3(20, 0.2, 4), Vector3.ZERO)
	ramp.rotation.z = deg_to_rad(10)
	ramp.position = Vector3(5, -0.1, 4) + ramp.basis.x * 10
	await start_placement()
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(heights()[0], 0.0, "first")
	for node: Node3D in placed().slice(1):
		check(node.position.y > 0.3, "below the ramp at x = %s: %s" % [node.position.x, node.position.y])


func test_tile_over_hills() -> void:
	# A ridge along z, 45 degrees on both sides, with the floor inside of it
	var map := HeightMapShape3D.new()
	map.map_width = 21
	map.map_depth = 21
	var data: PackedFloat32Array = []
	for z in 21:
		for x in 21:
			data.append(7.0 - absf(x - 10))
	map.map_data = data
	add_body("Hills", map, Vector3(9, 0, 4))
	await start_placement()
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(heights(), [1.0, 5.0, 5.0, 1.0], "heights")


func test_tile_random_items() -> void:
	await start_placement({"use_random_rotation": true})
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(7, 0, 4), Vector3(11, 0, 4), Vector3(15, 0, 4)], "positions")
	check(placed()[0].rotation.y != placed()[1].rotation.y, "the same rotation twice")


func test_tile_random_scale_leaves_room_for_the_largest() -> void:
	await start_placement({"use_random_scale": true, "random_scale_min": 0.5, "random_scale_max": 1.5})
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(9, 0, 4), Vector3(15, 0, 4)], "positions")


func test_tile_with_surface_normal() -> void:
	await start_placement()
	dock.btn_use_surface_normal.button_pressed = true
	await frames()
	await start_drag(Vector3(11, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(7, 0, 4), Vector3(11, 0, 4)], "positions")


func test_tiles_have_the_same_orientation() -> void:
	await start_placement()
	dock.btn_use_surface_normal.button_pressed = true
	for axis: String in ["x", "y", "z"]:
		dock.get("btn_surface_normal_" + axis).button_pressed = true
		aim_at(Vector3(3, 0, 4))
		await frames()
		await start_drag(Vector3(15, 0, 4))
		press_mouse(MOUSE_BUTTON_LEFT, false)
		check(placed().size() > 2, "placed: %d, axis %s" % [placed().size(), axis])
		for node: Node3D in placed():
			check(node.basis.is_equal_approx(placed()[0].basis), "rotation, axis " + axis)
		undo_history().undo()
	dock.btn_surface_normal_y.button_pressed = true


func test_tile_cancel_with_hotkeys_disabled() -> void:
	await start_placement()
	dock.config.disable_hotkeys = true
	await start_drag(Vector3(15, 0, 4))
	press_key(KEY_ESCAPE)
	dock.config.disable_hotkeys = false
	check(not dock.is_tiling, "still tiling")
	check(dock.placement_mode_enabled, "placement mode ended")


func test_tile_limit() -> void:
	await start_placement()
	await start_drag(Vector3(100000, 0, 100000), true)
	check_equal(previews(), dock.MAX_TILES, "previews")
	check(dock.tiles.has(Vector2i(15, -15)), "not a square")
	# 2 rows of 200 posts, the short side is kept
	aim_at(Vector3(3 + 4 * 199, 0, 5))
	await frames()
	check(dock.tiles.has(Vector2i(127, -1)), "not 128 x 2")
	check_equal(previews(), dock.MAX_TILES, "previews in 2 rows")
	press_key(KEY_ESCAPE)


func test_tile_size() -> void:
	var toolbox: GDScript = load(addon + "scene_builder_toolbox.gd")
	var path: String = "res://props/size_test.tscn"
	
	var flat := MeshInstance3D.new()
	flat.mesh = PlaneMesh.new() # 2 x 2 m, without any volume
	var light := OmniLight3D.new()
	light.omni_range = 30
	var hidden := MeshInstance3D.new()
	hidden.mesh = BoxMesh.new()
	hidden.scale = Vector3(10, 10, 10)
	hidden.visible = false
	save_scene(path, [flat, light, hidden])
	check_near(toolbox.get_scene_dimensions(uid_of(path)), Vector3(2, 0, 2), "size without the light and the hidden mesh")
	
	var box := CSGBox3D.new()
	box.size = Vector3(4, 2, 0.5)
	save_scene(path, [box])
	check_near(toolbox.get_scene_dimensions(uid_of(path)), Vector3(4, 2, 0.5), "size of a CSG shape")
	remove_file(path)


func test_tile_csg_with_a_hole() -> void:
	var path: String = "res://props/csg_test.tscn"
	var box := CSGBox3D.new()
	box.size = Vector3(3, 2, 1)
	box.use_collision = true
	var hole := CSGBox3D.new()
	hole.size = Vector3(1, 1, 9)
	hole.operation = CSGShape3D.OPERATION_SUBTRACTION
	box.add_child(hole)
	save_scene(path, [box])
	await start_placement({}, path)
	await start_drag(Vector3(9, 0, 6), true)
	press_mouse(MOUSE_BUTTON_LEFT, false, true, true)
	check_equal(placed(root, path).size(), 9, "placed")
	for item: Node3D in placed(root, path):
		check(absf(item.position.y) < 0.01, "height: %s" % item.position)
	remove_file(path)
