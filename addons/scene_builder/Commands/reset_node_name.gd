@tool
extends EditorPlugin
## If selected nodes have a scene file path, then rename them to their name in
## FileSystem. A suffix is applied for duplicates: -n1, -n2, and so on.

func execute():
	var undo_redo: EditorUndoRedoManager = get_undo_redo()
	var current_scene: Node = EditorInterface.get_edited_scene_root()
	var selection: EditorSelection = EditorInterface.get_selection()
	
	# Nodes to rename, and the name of the root node in their own scene
	var root_names: Dictionary = {}
	for node in selection.get_selected_nodes():
		if not node.scene_file_path:
			print("[Reset Node Name] Passing over: " + node.name)
			continue
		var packed_scene: PackedScene = load(node.scene_file_path)
		if packed_scene:
			root_names[node] = str(packed_scene.get_state().get_node_name(0))
		else:
			print("[Reset Node Name] Could not load scene: " + node.scene_file_path)
	
	# The current names of the nodes that we rename are free to be used again
	var all_names: Array = SceneBuilderToolbox.get_all_node_names(current_scene)
	for node in root_names:
		all_names.erase(node.name)
	
	# Nodes that already have the right name keep it
	var nodes: Array = root_names.keys().filter(func(node): return node.name == root_names[node])
	nodes.append_array(root_names.keys().filter(func(node): return node.name != root_names[node]))
	
	var new_names: Dictionary = {}
	for node in nodes:
		var new_name: String = SceneBuilderToolbox.increment_name_until_unique(root_names[node], all_names)
		all_names.append(new_name)
		if node.name != new_name:
			new_names[node] = new_name
	
	if new_names.is_empty():
		return
	
	undo_redo.create_action("Reset node name")
	
	# Two nodes may trade names, and Godot changes a name that a sibling still has.
	# Move all of them out of the way first.
	for node in new_names:
		var temporary_name: String = "SceneBuilderRename%d" % node.get_instance_id()
		undo_redo.add_do_method(node, "set_name", temporary_name)
		undo_redo.add_undo_method(node, "set_name", temporary_name)
	for node in new_names:
		undo_redo.add_do_method(node, "set_name", new_names[node])
		undo_redo.add_undo_method(node, "set_name", node.name)
	
	undo_redo.commit_action()
