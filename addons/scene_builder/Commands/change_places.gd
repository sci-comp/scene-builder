@tool
extends EditorPlugin
## If exactly two Node3Ds are selected in Scene, then swap their positions,
## rotations, and scales.

func execute():
	var selection: EditorSelection = EditorInterface.get_selection()
	var selected_nodes: Array[Node] = selection.get_selected_nodes()

	if selected_nodes.size() != 2:
		print("[Change Places] Exactly two nodes must be selected.")
		return

	var node_a = selected_nodes[0]
	var node_b = selected_nodes[1]

	if not node_a is Node3D or not node_b is Node3D:
		return

	# Check for parent-child relationship
	if node_a.is_ancestor_of(node_b) or node_b.is_ancestor_of(node_a):
		print("[Change Places] The selected nodes cannot have a parent-child relationship.")
		return

	# Set-up undo_redo
	var undo_redo: EditorUndoRedoManager = get_undo_redo()
	undo_redo.create_action("Change places")

	var transform_a = node_a.global_transform
	var transform_b = node_b.global_transform

	undo_redo.add_do_method(node_a, "set_global_transform", transform_b)
	undo_redo.add_do_method(node_b, "set_global_transform", transform_a)
	undo_redo.add_undo_method(node_a, "set_global_transform", transform_a)
	undo_redo.add_undo_method(node_b, "set_global_transform", transform_b)

	undo_redo.commit_action()
