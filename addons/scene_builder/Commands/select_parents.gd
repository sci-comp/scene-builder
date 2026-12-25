@tool
extends EditorPlugin
## Used to quickly navigate the scene tree.

func execute():
	var selection: EditorSelection = EditorInterface.get_selection()
	var selected_nodes: Array[Node] = selection.get_selected_nodes()

	if selected_nodes.is_empty():
		print("[Select Parents] Selection is empty")
		return

	selection.clear()

	for node in selected_nodes:
		# Anything above the scene root belongs to the editor
		if node == EditorInterface.get_edited_scene_root():
			selection.add_node(node)
		elif node.get_parent():
			selection.add_node(node.get_parent())
