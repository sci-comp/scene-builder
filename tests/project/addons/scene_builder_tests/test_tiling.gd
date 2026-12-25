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


func test_tile_random_items() -> void:
	await start_placement({"use_random_rotation": true})
	await start_drag(Vector3(15, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(7, 0, 4), Vector3(11, 0, 4), Vector3(15, 0, 4)], "positions")
	check(placed()[0].rotation.y != placed()[1].rotation.y, "the same rotation twice")


func test_tile_with_surface_normal() -> void:
	await start_placement()
	dock.btn_use_surface_normal.button_pressed = true
	await frames()
	await start_drag(Vector3(11, 0, 4))
	press_mouse(MOUSE_BUTTON_LEFT, false)
	check_equal(positions(), [Vector3(3, 0, 4), Vector3(7, 0, 4), Vector3(11, 0, 4)], "positions")


func test_tile_limit() -> void:
	await start_placement()
	await start_drag(Vector3(100000, 0, 100000), true)
	check(previews() <= dock.MAX_TILES, "previews: %d" % previews())
	press_key(KEY_ESCAPE)


func test_tile_size_ignores_lights() -> void:
	var scene: Node3D = add_node(Node3D.new(), "Lamp")
	var mesh: MeshInstance3D = add_node(MeshInstance3D.new(), "Mesh", scene)
	mesh.mesh = PlaneMesh.new() # 2 x 2 m, without any volume
	add_node(OmniLight3D.new(), "Light", scene).omni_range = 30
	for child in scene.get_children():
		child.owner = scene
	var packed := PackedScene.new()
	packed.pack(scene)
	ResourceSaver.save(packed, "res://props/lamp_test.tscn")
	var toolbox: GDScript = load(addon + "scene_builder_toolbox.gd")
	var id: int = ResourceUID.create_id()
	ResourceUID.add_id(id, "res://props/lamp_test.tscn")
	check_near(toolbox.get_scene_dimensions(ResourceUID.id_to_text(id)), Vector3(2, 0, 2), "size")
	ResourceUID.remove_id(id)
	DirAccess.remove_absolute("res://props/lamp_test.tscn")
