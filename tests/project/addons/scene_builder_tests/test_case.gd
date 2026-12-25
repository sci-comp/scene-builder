@tool
extends Node
## Helpers shared by all tests.

const DATA: String = "res://Data/scene_builder/"
const DATABASE: String = DATA + "scene_builder_database.tres"
const POST: String = "res://props/Post.tscn"
const OTHER_POST: String = "res://props/more/Post.tscn"
const RAIL: String = "res://props/Rail.tscn"

var failures: Array[String] = []
var addon: String
var dock: Node
var commands: Node
var root: Node3D
var viewport: SubViewport
var camera: Camera3D


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func check_equal(actual: Variant, expected: Variant, message: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [message, expected, actual])


func check_near(actual: Vector3, expected: Vector3, message: String) -> void:
	if actual.distance_to(expected) > 0.01:
		failures.append("%s: expected %s, got %s" % [message, expected, actual])


func frames(count: int = 3) -> void:
	for i in count:
		await get_tree().process_frame


## Opens an unchanged copy of the main scene, looking straight down at the floor.
func before_each() -> void:
	addon = "res://addons/scene_builder/"
	dock = find_by_script(get_tree().root, addon + "scene_builder_dock.gd")
	commands = find_by_script(get_tree().root, addon + "scene_builder_commands.gd")
	if dock == null:
		return
	dock._is_reloading = false
	dock.end_placement_mode()
	
	await open_scene("res://main.tscn")
	root = EditorInterface.get_edited_scene_root()
	for child in root.get_children():
		if child.name != "Floor":
			root.remove_child(child)
			child.queue_free()
	undo_history().clear_history()
	
	EditorInterface.get_selection().clear()
	dock.scene_root = null
	dock.update_world_3d()
	_replace_viewport()
	aim_at(Vector3(3, 0, 4))
	dock.btn_enable_plane.button_pressed = false
	dock.btn_use_surface_normal.button_pressed = false
	dock.checkbox_snap_enabled.button_pressed = false


## The mouse is outside of the editor's own viewport when there is no screen.
func _replace_viewport() -> void:
	if viewport == null:
		viewport = SubViewport.new()
		viewport.size = Vector2i(4096, 4096)
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		camera = Camera3D.new()
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		viewport.add_child(camera)
		add_child(viewport)
	viewport.world_3d = root.get_world_3d()
	camera.current = true
	dock.viewport = viewport
	dock.camera = camera


## Looks down from 10 m above the target, with the target under the mouse.
func aim_at(target: Vector3) -> void:
	camera.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), target + Vector3(0, 10, 0))
	var origin: Vector3 = camera.project_ray_origin(viewport.get_mouse_position())
	camera.global_position += Vector3(target.x - origin.x, 0, target.z - origin.z)


func open_scene(path: String) -> void:
	EditorInterface.open_scene_from_path(path)
	await frames(5)


func find_by_script(node: Node, path: String) -> Node:
	for child in node.get_children():
		if child.get_script() and child.get_script().resource_path == path:
			return child
		var result: Node = find_by_script(child, path)
		if result:
			return result
	return null


func undo_history() -> UndoRedo:
	var manager: EditorUndoRedoManager = EditorInterface.get_editor_undo_redo()
	return manager.get_history_undo_redo(manager.get_object_history_id(root))


func uid_of(path: String) -> String:
	return ResourceUID.id_to_text(ResourceLoader.get_resource_uid(path))


## Writes the first palette's collection names, and a database: {collection: {item: path or [path, settings]}}
func set_up_items(names: Array, items: Dictionary, p2_names: Array = []) -> void:
	var collection_names: Resource = load(DATA + "collection_names.tres")
	for i in 24:
		collection_names.set("name_%02d" % (i + 1), names[i] if i < names.size() else "")
		collection_names.set("p2_name_%02d" % (i + 1), p2_names[i] if i < p2_names.size() else "")
	
	ResourceSaver.save(collection_names)
	
	var database: Resource = load(addon + "scene_builder_database.gd").new()
	for collection: String in items:
		for item: String in items[collection]:
			var value: Variant = items[collection][item]
			var path: String = value if value is String else value[0]
			database.add_item(collection, item, uid_of(path), {} if value is String else value[1])
			# Without a screen, thumbnails can't be rendered
			if DisplayServer.get_name() == "headless":
				dock.thumbnail_generator.thumbnail_cache[path] = ImageTexture.new()
	database.save_database(DATABASE)
	await dock.reload_all_items()
	await frames()


## Reads the database from disk, as {collection: [item names]}
func saved_items() -> Dictionary:
	var result: Dictionary = {}
	var saved: Resource = ResourceLoader.load(DATABASE, "", ResourceLoader.CACHE_MODE_IGNORE)
	for collection: String in saved.collections:
		result[collection] = saved.collections[collection].keys()
	return result


func grid(collection_number: int, palette: int = 0) -> GridContainer:
	return dock.tab_containers[palette].get_node("%d/Grid" % collection_number)


func add_node(node: Node, node_name: String, parent: Node = root) -> Node:
	node.name = node_name
	parent.add_child(node)
	node.owner = root
	return node


func add_scene(path: String, node_name: String, parent: Node = root) -> Node:
	return add_node(load(path).instantiate(), node_name, parent)


func select(nodes: Array) -> void:
	EditorInterface.get_selection().clear()
	for node: Node in nodes:
		EditorInterface.get_selection().add_node(node)


func names_of(nodes: Array) -> Array:
	return nodes.map(func(node: Node) -> String: return str(node.name))


func press_key(key: Key, shift: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	event.shift_pressed = shift
	dock.forward_3d_gui_input(dock.camera, event)


func move_mouse(relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = relative
	dock.forward_3d_gui_input(dock.camera, event)


func press_mouse(button: MouseButton, pressed: bool = true, shift: bool = false, ctrl: bool = false) -> int:
	var event := InputEventMouseButton.new()
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.button_index = button
	event.pressed = pressed
	return dock.forward_3d_gui_input(dock.camera, event)


func click() -> void:
	press_mouse(MOUSE_BUTTON_LEFT, true)
	press_mouse(MOUSE_BUTTON_LEFT, false)


func start_placement(settings: Dictionary = {}, path: String = POST) -> void:
	await set_up_items(["Fences"], {"Fences": {"Post": [path, settings]}})
	dock.select_item("Fences", "Post")
	await get_tree().physics_frame
	await frames()


func add_box(box_name: String, size: Vector3, position: Vector3) -> Node3D:
	var shape := BoxShape3D.new()
	shape.size = size
	return add_body(box_name, shape, position)


func add_body(body_name: String, shape: Shape3D, position: Vector3) -> Node3D:
	var body: Node3D = add_node(StaticBody3D.new(), body_name)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.position = position
	return body


func placed(parent: Node = root, path: String = POST) -> Array:
	return parent.get_children().filter(func(node: Node) -> bool: return node.scene_file_path == path)


## Saves the children of a new node as a scene that has a UID.
func save_scene(path: String, children: Array[Node]) -> void:
	var scene := Node3D.new()
	scene.name = path.get_file().get_basename()
	for child in children:
		scene.add_child(child)
		child.owner = scene
		for grandchild in child.get_children():
			grandchild.owner = scene
	var packed := PackedScene.new()
	packed.pack(scene)
	ResourceSaver.save(packed, path)
	scene.free()
	EditorInterface.get_resource_filesystem().update_file(path)


func remove_file(path: String) -> void:
	DirAccess.remove_absolute(path)
	EditorInterface.get_resource_filesystem().update_file(path)
