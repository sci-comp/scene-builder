@tool
extends EditorPlugin
## Replaces each selected node in the Scene with an instance of the selected
## PackedScene from the FileSystem.
##
## The instantiated PackedScene inherits transform information from the node it
## replaces. Exactly one PackedScene should be selected in the FileSystem and
## at least one node should be selected in the Scene.
##
## * Children that were added to a replaced node are removed with it.
##
## * Assumes that the selected PackedScene path, and selected nodes all
##	 have a Node3D as their root, skips selected nodes otherwise.

func execute():
	var undo_redo: EditorUndoRedoManager = get_undo_redo()
	var current_scene: Node = EditorInterface.get_edited_scene_root()
	var selection: EditorSelection = EditorInterface.get_selection()
	var selected_nodes: Array[Node] = selection.get_selected_nodes()
	var selected_paths: PackedStringArray = EditorInterface.get_selected_paths()
	
	# Verify that only one FileSystem path is selected
	if selected_paths.size() != 1:
		print("[Swap Nodes] Please select exactly one PackedScene in the FileSystem.")
		return
	
	# Verify that selected Filesystem item is a PackedScene
	var selected_path = selected_paths[0]
	var resource = load(selected_path) if ResourceLoader.exists(selected_path) else null
	if not resource or not resource is PackedScene:
		print("[Swap Nodes] The selected path is not a PackedScene.")
		return
	
	# Verify selected nodes
	if selected_nodes.is_empty():
		print("[Swap Nodes] Select at least one node in the Scene.")
		return
	
	undo_redo.create_action("Swap selected nodes with a single selected node in FileSystem", UndoRedo.MERGE_DISABLE, current_scene)

	# Undo puts nodes back one at a time, which only works from the lowest index up
	selected_nodes.sort_custom(func(a, b): return a.get_index() < b.get_index())

	var all_names = SceneBuilderToolbox.get_all_node_names(current_scene)

	for node in selected_nodes:
		
		if not node is Node3D:
			print("[Swap Nodes] Skipping non-Node3D node: " + node.name)
			continue
		
		if node == current_scene:
			print("[Swap Nodes] Skipping the scene root: " + node.name)
			continue
		
		if selected_nodes.any(func(other): return other != current_scene and other.is_ancestor_of(node)):
			print("[Swap Nodes] Skipping, a parent of this node is also being swapped: " + node.name)
			continue
		
		var instance = resource.instantiate()
		if not instance is Node3D:
			print("[Swap Nodes] Skipping, instantiated scene root is not a Node3D")
			instance.free()
			continue
		
		instance.transform = node.transform
		instance.name = SceneBuilderToolbox.increment_name_until_unique(instance.name, all_names)
		all_names.append(instance.name)

		var parent = node.get_parent()
		if parent and instance and node:
			var original_index = node.get_index()

			undo_redo.add_do_method(parent, "add_child", instance)
			undo_redo.add_do_method(instance, "set_owner", current_scene)
			undo_redo.add_do_reference(instance)
			undo_redo.add_do_method(parent, "remove_child", node)

			undo_redo.add_undo_method(parent, "remove_child", instance)
			undo_redo.add_undo_method(parent, "add_child", node)
			undo_redo.add_undo_method(parent, "move_child", node, original_index)
			undo_redo.add_undo_reference(node)

			# Removing a node from the tree clears these owners, and a node without
			# an owner isn't saved
			var removed_children: int = 0
			for descendant in _get_nodes_owned_from_outside(node, node):
				undo_redo.add_undo_method(descendant, "set_owner", descendant.owner)
				removed_children += 1

			print("[Swap Nodes] Node has been swapped: " + node.name)
			if removed_children > 1:
				push_warning("[Swap Nodes] %d node(s) below %s were removed with it. Use undo to restore them." % [removed_children - 1, node.name])
		else:
			printerr("[Swap Nodes] parent not found for node: " + node.name)
	
	undo_redo.commit_action()


## Returns the node itself, and each descendant, whose owner is above the node.
func _get_nodes_owned_from_outside(node: Node, top: Node) -> Array[Node]:
	var nodes: Array[Node] = []
	if node.owner and node.owner.is_ancestor_of(top):
		nodes.append(node)
	for child in node.get_children():
		nodes.append_array(_get_nodes_owned_from_outside(child, top))
	return nodes
