@tool
extends EditorPlugin

func execute():
	
	var editor_selection : EditorSelection = EditorInterface.get_selection()
	var selected_nodes : Array = editor_selection.get_selected_nodes()
	var selected_paths : PackedStringArray = EditorInterface.get_selected_paths()

	var current_scene : Node = EditorInterface.get_edited_scene_root()
	if current_scene == null or selected_paths.is_empty():
		print("Something is null or empty, returning early")
		return

	var audio_extensions = ["wav", "ogg", "mp3"]

	if selected_nodes.size() == 1:
		var node = selected_nodes[0]

		if selected_paths.size() > 0:
			print("Creating " + str(selected_paths.size()) + " audio sources for: " + node.name)

			var undo_redo: EditorUndoRedoManager = get_undo_redo()
			undo_redo.create_action("Create audio stream players", UndoRedo.MERGE_DISABLE, current_scene)

			for path in selected_paths:
				if path.get_extension().to_lower() in audio_extensions:
					var audio_player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()

					audio_player.name = path.get_file().get_basename()
					audio_player.stream = load(path)

					undo_redo.add_do_method(node, "add_child", audio_player, true)
					undo_redo.add_do_method(audio_player, "set_owner", current_scene)
					undo_redo.add_do_reference(audio_player)
					undo_redo.add_undo_method(node, "remove_child", audio_player)

					print("Assigned: " + path.get_file())

				else:
					print("Selected path is not an audio file: " + str(path))

			undo_redo.commit_action()
		else:
			print("Select a sound group in the scene.")
	else:
		print("Only one node in the scene should be selected.")
